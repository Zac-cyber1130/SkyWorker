import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../data/local_database.dart';
import '../models/calendar_event.dart';
import '../models/flight_code.dart';
import '../models/ocr_roster_entry.dart';
import '../services/ocr_service.dart';
import '../services/roster_parser.dart';
import '../state/roster_controller.dart';
import '../widgets/flight_code_editor_sheet.dart';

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
  bool _isSampleMode = false;
  bool _isRecognizing = false;
  bool _isSaving = false;
  List<OcrRosterEntry> _entries = [];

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
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();

      setState(() {
        _selectedImagePath = picked.path;
        _selectedImageBytes = bytes;
        _isSampleMode = false;
        _isRecognizing = true;
      });

      final result = await _ocrService.recognizeImage(picked.path);
      final parsed = result.rawText.trim().isEmpty
          ? <OcrRosterEntry>[]
          : RosterParser.parse(
              rawText: result.rawText,
              codeLookup: widget.controller.flightCodeMap,
              expandRoundTrips: true,
            );

      if (!mounted) return;
      setState(() {
        _entries = parsed;
        _isRecognizing = false;
      });

      if (result.errorMessage != null && result.errorMessage!.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.errorMessage!)),
        );
      } else if (parsed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('未能從圖片辨識出日期與航班代碼，請確認截圖清晰度或手動點擊「載入範例測試」'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRecognizing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('選擇或辨識截圖失敗：$e')),
      );
    }
  }

  void _loadSampleRoster() {
    final sampleText = _ocrService.buildSampleRosterText();
    final parsed = RosterParser.parse(
      rawText: sampleText,
      codeLookup: widget.controller.flightCodeMap,
      expandRoundTrips: true,
    );
    setState(() {
      _selectedImagePath = null;
      _selectedImageBytes = null;
      _isSampleMode = true;
      _entries = parsed;
    });
  }

  Future<void> _openPasteRosterTextDialog() async {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final textController = TextEditingController(
      text: '$m/10 JX800\n$m/15 JX032\n$m/16 JX032\n$m/17 JX032\n$m/18 OFF',
    );
    final rawText = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('貼上班表文字解析'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '每行輸入「日期 代碼」（例如 12/15 JX032），系統將自動合併多日班並展開去回程與外站。',
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: textController,
                  maxLines: 7,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: '12/10 JX800\n12/15 JX032\n12/16 JX032\n12/17 JX032',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(textController.text),
              child: const Text('解析並展開'),
            ),
          ],
        );
      },
    );
    textController.dispose();

    if (rawText == null || rawText.trim().isEmpty || !mounted) return;
    final parsed = RosterParser.parse(
      rawText: rawText,
      codeLookup: widget.controller.flightCodeMap,
      expandRoundTrips: true,
    );
    setState(() {
      _selectedImagePath = null;
      _selectedImageBytes = null;
      _isSampleMode = true;
      _entries = parsed;
    });
    if (parsed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未能解析出日期與航班代碼，請確認格式如「12/10 JX800」')),
      );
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
                          code.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
          title: const Text('已儲存至本機資料庫'),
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
    final selectedMatchedCount =
        _entries.where((e) => e.selected && e.isMatched).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('班表匯入與辨識'),
        actions: [
          if (_entries.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                setState(() {
                  _entries = [];
                  _selectedImagePath = null;
                  _isSampleMode = false;
                });
              },
              icon: const Icon(Icons.clear_all, size: 18),
              label: const Text('清除'),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildUploadHeader(theme),
          _buildBottomActionBar(theme, selectedMatchedCount),
          if (_isRecognizing)
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在辨識班表日期與代碼...'),
                  ],
                ),
              ),
            )
          else if (_entries.isEmpty)
            Expanded(child: _buildEmptyState(theme))
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: _entries.length,
                itemBuilder: (context, index) {
                  return _buildEntryCard(theme, index, _entries[index]);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildUploadHeader(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 68,
              height: 68,
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
              child: _selectedImageBytes != null
                  ? Image.memory(
                      _selectedImageBytes!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                    )
                  : Icon(
                      _isSampleMode
                          ? Icons.fact_check_outlined
                          : Icons.image_outlined,
                      size: 30,
                      color: theme.colorScheme.primary,
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selectedImagePath != null
                      ? '已選取班表截圖'
                      : _isSampleMode
                          ? '範例／文字班表解析模式'
                          : '尚未選取班表截圖',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: _isRecognizing ? null : _pickScreenshot,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('選擇班表截圖'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isRecognizing ? null : _loadSampleRoster,
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('載入範例測試'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          _isRecognizing ? null : _openPasteRosterTextDialog,
                      icon: const Icon(Icons.edit_note, size: 16),
                      label: const Text('貼上文字測試'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.document_scanner_outlined,
              size: 56,
              color: theme.colorScheme.primary.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 14),
            Text(
              '上傳每月飛行班表截圖',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '系統會自動辨識「日期」與「航班/勤務代碼」，並比對本機代碼資料庫帶出完整航線與起降時間。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryCard(
    ThemeData theme,
    int index,
    OcrRosterEntry entry,
  ) {
    final matched = entry.matchedCode;
    final isLayover = entry.rawCode.toUpperCase() == 'LAYOVER';
    final isOff = matched?.isAllDay == true && !isLayover;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: entry.isMatched
              ? theme.colorScheme.outlineVariant.withValues(alpha: 0.65)
              : Colors.amber.shade600,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: entry.selected,
              onChanged: entry.isMatched
                  ? (val) {
                      setState(() {
                        _entries[index] = entry.copyWith(selected: val ?? false);
                      });
                    }
                  : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      InkWell(
                        onTap: () => _editEntryDate(index),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                entry.displayDate,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.edit_calendar,
                                size: 13,
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: !entry.isMatched
                              ? Colors.amber.shade100
                              : isLayover
                                  ? theme.colorScheme.tertiaryContainer
                                  : isOff
                                      ? Colors.green.shade100
                                      : theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          entry.rawCode,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: !entry.isMatched
                                ? Colors.amber.shade900
                                : isLayover
                                    ? theme.colorScheme.onTertiaryContainer
                                    : isOff
                                        ? Colors.green.shade900
                                        : theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '更改代碼',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.swap_horiz, size: 20),
                        onPressed: () => _pickManualCode(index),
                      ),
                    ],
                  ),
                  if (entry.legTag.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        entry.legTag,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  if (matched != null) ...[
                    Text(
                      matched.title,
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
                              const Icon(Icons.flight, size: 14),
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
                            const Icon(Icons.schedule, size: 14),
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
                        Text(
                          '未定義代碼（資料庫查無此項目）',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.amber.shade900,
                            fontWeight: FontWeight.w600,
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
                          child: const Text('手動選擇代碼'),
                        ),
                        OutlinedButton(
                          onPressed: () => _createCodeForUndefined(index),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('新增至資料庫'),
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

  Widget _buildBottomActionBar(ThemeData theme, int selectedMatchedCount) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  selectedMatchedCount > 0
                      ? '已勾選 $selectedMatchedCount 筆可存入行程'
                      : '尚未勾選可存入行程',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: (_isSaving || selectedMatchedCount == 0)
                    ? null
                    : _saveToCalendar,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.event_available),
                label: const Text('存入內建行事曆'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
