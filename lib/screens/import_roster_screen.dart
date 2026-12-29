import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../data/local_database.dart';
import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/ocr_roster_entry.dart';
import '../services/ocr_service.dart';
import '../services/roster_parser.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../utils/display_text.dart';
import '../widgets/flight_code_editor_sheet.dart';
import '../widgets/sky/sky_widgets.dart';

class ImportRosterScreen extends StatefulWidget {
  final RosterController controller;
  final VoidCallback? onImportCompleted;

  const ImportRosterScreen({
    super.key,
    required this.controller,
    this.onImportCompleted,
  });

  @override
  State<ImportRosterScreen> createState() => _ImportRosterScreenState();
}

class _ImportRosterScreenState extends State<ImportRosterScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  final OcrService _ocrService = OcrService();

  String? _selectedImagePath;
  Uint8List? _selectedImageBytes;
  OcrEngineMode _engineMode = OcrEngineMode.hybrid;
  OcrRecognitionResult? _lastResult;
  bool _isRecognizing = false;
  bool _isAiRefining = false;
  bool _isSaving = false;
  int _recognitionToken = 0;
  List<OcrRosterEntry> _entries = [];

  bool get _hasGeminiKey => widget.controller.geminiApiKey.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onDatabaseChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onDatabaseChanged);
    super.dispose();
  }

  void _onDatabaseChanged() {
    if (_entries.isEmpty || !mounted) return;
    setState(() {
      _entries = RosterParser.rematch(
        _entries,
        widget.controller.flightCodeMap,
      );
    });
  }

  Future<void> _pickScreenshot() async {
    try {
      if (kIsWeb) {
        // Drop Flutter focus synchronously (without awaiting, so iOS Safari
        // preserves the user-gesture activation needed for the file picker).
        FocusManager.instance.primaryFocus?.unfocus();
      }
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final token = ++_recognitionToken;

      setState(() {
        _selectedImagePath = picked.path;
        _selectedImageBytes = bytes;
        _lastResult = null;
        _isRecognizing = true;
        _isAiRefining = false;
      });

      await _runRecognitionForCurrentImage(token: token);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecognizing = false;
        _isAiRefining = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('選擇或辨識截圖失敗：$e')),
      );
    }
  }

  Future<void> _runRecognitionForCurrentImage({required int token}) async {
    final path = _selectedImagePath;
    final bytes = _selectedImageBytes;
    if (path == null || bytes == null) return;

    final codeLookup = widget.controller.flightCodeMap;
    final apiKey = widget.controller.geminiApiKey.trim();

    // Direct Gemini Vision mode (or Hybrid on Web where ML Kit is unavailable)
    final useDirectVision = _engineMode == OcrEngineMode.geminiVision ||
        (kIsWeb && _engineMode == OcrEngineMode.hybrid && apiKey.isNotEmpty);

    if (useDirectVision) {
      if (apiKey.isEmpty) {
        if (!mounted || token != _recognitionToken) return;
        setState(() => _isRecognizing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('尚未設定 Gemini API Key，請先至「設定 → 連接 AI」填入金鑰，或切換為「純離線」。'),
          ),
        );
        return;
      }

      final aiResult = await _ocrService.recognizeWithGeminiVision(
        imagePath: path,
        imageBytes: bytes,
        apiKey: apiKey,
        codeLookup: codeLookup,
      );
      if (!mounted || token != _recognitionToken) return;

      final parsed = aiResult.hasText
          ? RosterParser.parse(
              rawText: aiResult.rawText,
              codeLookup: codeLookup,
              expandRoundTrips: true,
            )
          : <OcrRosterEntry>[];

      setState(() {
        _entries = parsed;
        _lastResult = aiResult;
        _isRecognizing = false;
      });

      if (aiResult.errorMessage != null && aiResult.errorMessage!.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(aiResult.errorMessage!)),
        );
      } else if (parsed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('未能從圖片辨識出日期與航班代碼，請確認班表截圖是否完整清晰後重新選取。'),
          ),
        );
      }
      return;
    }

    // Fast Offline Pass 1 + Selective Pass 2 Crop OCR (< 1s)
    final offlineResult = await _ocrService.recognizeOffline(
      path,
      imageBytes: bytes,
      codeLookup: codeLookup,
    );
    if (!mounted || token != _recognitionToken) return;

    final parsedOffline = offlineResult.hasText
        ? RosterParser.parse(
            rawText: offlineResult.rawText,
            codeLookup: codeLookup,
            expandRoundTrips: true,
          )
        : <OcrRosterEntry>[];

    setState(() {
      _entries = parsedOffline;
      _lastResult = offlineResult;
      _isRecognizing = false;
    });

    final hasUnmatched = parsedOffline.any((e) => !e.isMatched);
    final shouldAutoRefineWithAi = _engineMode == OcrEngineMode.hybrid &&
        apiKey.isNotEmpty &&
        (parsedOffline.isEmpty ||
            hasUnmatched ||
            offlineResult.uncertainCount > 0);

    if (shouldAutoRefineWithAi) {
      await _runGeminiVisionRefinement(token: token, isAuto: true);
      return;
    }

    if (offlineResult.errorMessage != null &&
        offlineResult.errorMessage!.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(offlineResult.errorMessage!)),
      );
    } else if (parsedOffline.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('未能從圖片辨識出日期與航班代碼，請確認班表截圖是否完整清晰後重新選取。'),
        ),
      );
    }
  }

  /// Runs fast Gemini Vision verification without blocking already-displayed
  /// offline results, then seamlessly upgrades the entry list upon completion.
  Future<void> _runGeminiVisionRefinement({
    int? token,
    bool isAuto = false,
  }) async {
    final path = _selectedImagePath;
    final bytes = _selectedImageBytes;
    final apiKey = widget.controller.geminiApiKey.trim();
    if (path == null || bytes == null) return;

    if (apiKey.isEmpty) {
      if (!isAuto && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('請先至「設定 → 連接 AI (API KEY)」填入 Gemini API Key 以啟用 AI 視覺校對。'),
          ),
        );
      }
      return;
    }

    final activeToken = token ?? ++_recognitionToken;
    setState(() => _isAiRefining = true);

    try {
      final aiResult = await _ocrService.recognizeWithGeminiVision(
        imagePath: path,
        imageBytes: bytes,
        apiKey: apiKey,
        codeLookup: widget.controller.flightCodeMap,
      );
      if (!mounted || activeToken != _recognitionToken) return;

      if (aiResult.hasText) {
        final parsedAi = RosterParser.parse(
          rawText: aiResult.rawText,
          codeLookup: widget.controller.flightCodeMap,
          expandRoundTrips: true,
        );
        if (parsedAi.isNotEmpty) {
          setState(() {
            _entries = parsedAi;
            _lastResult = aiResult;
            _isAiRefining = false;
          });
          return;
        }
      }

      setState(() => _isAiRefining = false);
      if (!isAuto &&
          aiResult.errorMessage != null &&
          aiResult.errorMessage!.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(aiResult.errorMessage!)),
        );
      }
    } catch (e) {
      if (!mounted || activeToken != _recognitionToken) return;
      setState(() => _isAiRefining = false);
      if (!isAuto) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('AI 視覺校對失敗：$e')),
        );
      }
    }
  }

  Future<void> _editEntryDate(int index) async {
    final entry = _entries[index];
    final picked = await showDatePicker(
      context: context,
      initialDate: entry.date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null) return;
    setState(() {
      _entries[index] = entry.copyWith(date: picked);
    });
  }

  Future<void> _pickManualCode(int index) async {
    final codes = widget.controller.flightCodes;
    final selected = await showDialog<FlightCode>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('為 ${_entries[index].displayDate} 選擇代碼'),
          content: SizedBox(
            width: double.maxFinite,
            child: codes.isEmpty
                ? const Text('目前代碼資料庫為空，請先新增代碼。')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: codes.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final code = codes[i];
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 16,
                          child: Icon(
                            code.isAllDay
                                ? Icons.beach_access
                                : Icons.flight_takeoff,
                            size: 16,
                          ),
                        ),
                        title: Text(
                          code.normalizedCode,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          compactRosterTitle(
                            title: code.title,
                            code: code.normalizedCode,
                            airline: code.airline,
                          ),
                        ),
                        onTap: () => Navigator.of(context).pop(code),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );

    if (selected == null) return;
    setState(() {
      _entries[index] = _entries[index].copyWith(
        rawCode: selected.normalizedCode,
        matchedCode: selected,
        selected: true,
      );
    });
  }

  Future<void> _createCodeForUndefined(int index) async {
    final entry = _entries[index];
    final created = await showModalBottomSheet<FlightCode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FlightCodeEditorSheet(prefilledCodeName: entry.rawCode),
    );

    if (created == null) return;
    await widget.controller.saveFlightCode(created);
    if (!mounted) return;
    setState(() {
      _entries[index] = entry.copyWith(
        rawCode: created.normalizedCode,
        matchedCode: created,
        selected: true,
      );
    });
  }

  Future<void> _saveToCalendar() async {
    final selectedEntries = _entries.where((e) => e.selected).toList();
    if (selectedEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('請至少勾選一筆辨識項目')),
      );
      return;
    }

    final validEntries = selectedEntries.where((e) => e.isMatched).toList();
    if (validEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('勾選的項目皆為未定義代碼，請先手動對應或略過')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final conflicts = await widget.controller.findConflictingDates(
        validEntries.map((e) => e.date),
      );

      ImportConflictMode mode = ImportConflictMode.append;
      if (conflicts.isNotEmpty && mounted) {
        final chosen = await showDialog<ImportConflictMode>(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: const Text('偵測到既有行程'),
              content: Text(
                '有 ${conflicts.length} 個日期在內建行事曆中已有舊資料，請問要如何處理？',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(ImportConflictMode.append),
                  child: const Text('保留並新增'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(ImportConflictMode.overwrite),
                  child: const Text('覆蓋舊資料'),
                ),
              ],
            );
          },
        );

        if (chosen == null) {
          setState(() => _isSaving = false);
          return;
        }
        mode = chosen;
      }

      final events = validEntries
          .map(
            (e) => CalendarEvent.fromFlightCode(
              date: e.date,
              flightCode: e.matchedCode!,
              pairingId: e.pairingId,
              pairingStartDate: e.pairingStartDate,
              pairingEndDate: e.pairingEndDate,
            ),
          )
          .toList();

      final savedCount = await widget.controller.importEvents(
        events,
        conflictMode: mode,
        autoSync: false,
      );

      if (!mounted) return;
      setState(() => _isSaving = false);

      final shouldUpload = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('已存入本機'),
          content: Text(
            '已成功將 $savedCount 筆班表行程存入本機行事曆。\n\n是否要將最新班表（文字資料）上傳至雲端共享給親友？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: const Text('上傳'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      if (shouldUpload != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已存入 $savedCount 筆行程至本機資料庫（未上傳雲端）'),
            action: widget.onImportCompleted != null
                ? SnackBarAction(
                    label: '查看月曆',
                    onPressed: widget.onImportCompleted!,
                  )
                : null,
          ),
        );
        return;
      }

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('正在上傳班表並與雲端比對驗證...')),
            ],
          ),
        ),
      );

      final publishResult =
          await widget.controller.publishAndVerifyMyRoster();

      if (!mounted) return;
      Navigator.of(context).pop();

      if (publishResult.success && publishResult.verified) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.cloud_done_outlined, size: 36),
            title: const Text('雲端上傳成功'),
            content: Text(publishResult.message),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onImportCompleted?.call();
                },
                child: const Text('查看月曆'),
              ),
            ],
          ),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.cloud_off_outlined, size: 36),
            title: const Text('雲端上傳未完成'),
            content: Text(
              '${publishResult.message}\n\n本機已保留剛存入的 $savedCount 筆行程，確認網路通暢後可隨時至「設定 → 共享行事曆」手動補發佈。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('知道了'),
              ),
              if (widget.onImportCompleted != null)
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onImportCompleted!.call();
                  },
                  child: const Text('查看本機月曆'),
                ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    final selectedMatchedCount =
        _entries.where((e) => e.selected && e.isMatched).length;

    return Scaffold(
      backgroundColor: sky.canvasBg,
      appBar: AppBar(
        title: const Text('班表匯入與辨識'),
        actions: [
          if (_entries.isNotEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: sky.accentBrand,
              ),
              onPressed: () {
                setState(() {
                  _recognitionToken++;
                  _entries = [];
                  _selectedImagePath = null;
                  _selectedImageBytes = null;
                  _lastResult = null;
                  _isRecognizing = false;
                  _isAiRefining = false;
                });
              },
              icon: const Icon(Icons.clear_all_rounded, size: 18),
              label: const Text('清除'),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildUploadHeader(theme, sky),
          if (_isAiRefining) _buildAiRefiningBanner(theme, sky),
          if (_isRecognizing)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SkyMascotSticker.random(seed: 61, size: 84),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: sky.accentBrand,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _engineMode == OcrEngineMode.geminiVision
                          ? '正在使用 Gemini AI 視覺極速辨識班表...'
                          : '正在極速辨識班表日期與代碼...',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: sky.mutedText,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (_entries.isEmpty)
            Expanded(child: _buildEmptyState(theme, sky))
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: _entries.length,
                itemBuilder: (context, index) {
                  return _buildEntryCard(theme, sky, index, _entries[index]);
                },
              ),
            ),
          _buildBottomActionBar(theme, sky, selectedMatchedCount),
        ],
      ),
    );
  }

  Widget _buildAiRefiningBanner(ThemeData theme, SkyThemeExtension sky) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: sky.accentSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: sky.accentBrand,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'AI 校對中...',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatEngineStatus(OcrRecognitionResult result) {
    final secs = result.elapsedMs > 0
        ? '（${(result.elapsedMs / 1000).toStringAsFixed(1)} 秒）'
        : '';
    if (result.usedGeminiVision) {
      return '✨ AI 視覺辨識完成$secs';
    }
    if (result.usedSecondPassCrop) {
      return '⚡ 離線雙重辨識完成$secs';
    }
    return '⚡ 離線辨識完成$secs';
  }

  Widget _buildUploadHeader(ThemeData theme, SkyThemeExtension sky) {
    final canAiRefine = _selectedImageBytes != null &&
        !_isRecognizing &&
        !_isAiRefining &&
        _hasGeminiKey;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<OcrEngineMode>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              segments: const [
                ButtonSegment(
                  value: OcrEngineMode.hybrid,
                  label: Text('極速混合'),
                ),
                ButtonSegment(
                  value: OcrEngineMode.offlineOnly,
                  label: Text('純離線'),
                ),
                ButtonSegment(
                  value: OcrEngineMode.geminiVision,
                  label: Text('AI 視覺'),
                ),
              ],
              selected: {_engineMode},
              onSelectionChanged: (_isRecognizing || _isAiRefining)
                  ? null
                  : (selected) {
                      final next = selected.first;
                      if (next == OcrEngineMode.geminiVision &&
                          !_hasGeminiKey) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              '請先至「設定 → 連接 AI」設定 Gemini API Key 才能使用 AI 視覺模式。',
                            ),
                          ),
                        );
                        return;
                      }
                      setState(() => _engineMode = next);
                      if (_selectedImageBytes != null) {
                        final token = ++_recognitionToken;
                        setState(() {
                          _isRecognizing = true;
                          _isAiRefining = false;
                        });
                        _runRecognitionForCurrentImage(token: token);
                      }
                    },
            ),
          ),
          const SizedBox(height: 10),
          SkyDashedCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_selectedImageBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 62,
                          height: 62,
                          child: Image.memory(
                            _selectedImageBytes!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.broken_image),
                          ),
                        ),
                      )
                    else
                      SkyMascotSticker.random(seed: 37, size: 66),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedImagePath != null
                                ? '已選取截圖'
                                : '選擇班表截圖',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              FilledButton.icon(
                                onPressed:
                                    _isRecognizing ? null : _pickScreenshot,
                                icon: Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                  color: sky.accentSoft,
                                ),
                                label: const Text('選擇截圖'),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  shape: const StadiumBorder(),
                                ),
                              ),
                              if (canAiRefine &&
                                  !(_lastResult?.usedGeminiVision ?? false))
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _runGeminiVisionRefinement(isAuto: false),
                                  icon: Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 15,
                                    color: sky.accentBrand,
                                  ),
                                  label: const Text('AI 校對'),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_lastResult != null && _lastResult!.hasText) ...[
                  const SizedBox(height: 8),
                  SkyStatusPill(
                    label: _formatEngineStatus(_lastResult!),
                    backgroundColor: sky.accentSoft,
                    foregroundColor: sky.accentBrand,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, SkyThemeExtension sky) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: SkySurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          color: sky.surfaceTint,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SkyMascotSticker.random(seed: 53, size: 84),
              const SizedBox(height: 12),
              Text(
                '上傳班表截圖',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '自動辨識日期與航班／勤務代碼，並比對本機代碼庫帶出航線與起降時間。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: sky.mutedText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEntryCard(
    ThemeData theme,
    SkyThemeExtension sky,
    int index,
    OcrRosterEntry entry,
  ) {
    final matched = entry.matchedCode;
    final isLayover = entry.rawCode.toUpperCase() == 'LAYOVER';
    final isOff = matched?.isAllDay == true && !isLayover;

    final Color codeBg;
    final Color codeFg;
    if (!entry.isMatched) {
      codeBg = Colors.amber.shade100;
      codeFg = Colors.amber.shade900;
    } else if (isLayover) {
      codeBg = sky.layoverBg;
      codeFg = sky.layoverFg;
    } else if (isOff) {
      codeBg = sky.dayOffBg;
      codeFg = sky.dayOffFg;
    } else {
      codeBg = sky.accentSoft;
      codeFg = sky.accentBrand;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Container(
        decoration: BoxDecoration(
          color: sky.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: entry.isMatched ? sky.borderSubtle : Colors.amber.shade600,
            width: entry.isMatched ? 1 : 1.3,
          ),
          boxShadow: sky.cardShadow,
        ),
        padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: entry.selected,
              activeColor: theme.colorScheme.primary,
              onChanged: entry.isMatched
                  ? (val) {
                      setState(() {
                        _entries[index] =
                            entry.copyWith(selected: val ?? false);
                      });
                    }
                  : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            InkWell(
                              onTap: () => _editEntryDate(index),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: sky.surfaceTint,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: sky.borderSubtle),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      entry.displayDate,
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.edit_calendar_rounded,
                                      size: 13,
                                      color: sky.accentBrand,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SkyStatusPill(
                              label: entry.rawCode == 'UNKNOWN'
                                  ? '未辨識'
                                  : entry.rawCode,
                              backgroundColor: codeBg,
                              foregroundColor: codeFg,
                              icon: isOff
                                  ? Icons.nightlight_round
                                  : isLayover
                                      ? Icons.luggage_rounded
                                      : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '更改代碼',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.swap_horiz_rounded,
                          size: 20,
                          color: sky.mutedText,
                        ),
                        onPressed: () => _pickManualCode(index),
                      ),
                    ],
                  ),
                  if (entry.legTag.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SkyStatusPill(
                      label: entry.legTag,
                      backgroundColor: sky.surfaceTint,
                      foregroundColor: sky.accentBrand,
                    ),
                  ],
                  const SizedBox(height: 6),
                  if (matched != null) ...[
                    Text(
                      compactRosterTitle(
                        title: matched.title,
                        code: matched.normalizedCode,
                        airline: matched.airline,
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (matched.routeSummary.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.flight_rounded,
                                size: 14,
                                color: sky.accentBrand,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                matched.routeSummary,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 14,
                              color: sky.accentBrand,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              matched.timeRangeLabel,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: Colors.amber.shade800,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            entry.rawCode == 'UNKNOWN'
                                ? '無法辨識'
                                : '查無此代碼',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.amber.shade900,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          onPressed: () => _pickManualCode(index),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('手動選碼'),
                        ),
                        OutlinedButton(
                          onPressed: () => _createCodeForUndefined(index),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('新增代碼'),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() => _entries.removeAt(index));
                          },
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('略過'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(
    ThemeData theme,
    SkyThemeExtension sky,
    int selectedMatchedCount,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: sky.surfaceCard,
        border: Border(
          top: BorderSide(color: sky.borderSubtle),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  selectedMatchedCount > 0
                      ? '已選 $selectedMatchedCount 筆'
                      : '尚未勾選',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: (_isSaving || selectedMatchedCount == 0)
                    ? null
                    : _saveToCalendar,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        Icons.event_available_rounded,
                        size: 18,
                        color: sky.accentSoft,
                      ),
                label: const Text('存入行事曆'),
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
