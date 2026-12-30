import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../models/calendar_event.dart';
import '../services/ai_analysis_service.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../utils/display_text.dart';
import '../widgets/event_editor_sheet.dart';
import '../widgets/sky/sky_widgets.dart';

class CalendarScreen extends StatefulWidget {
  final RosterController controller;
  final VoidCallback? onOpenSettings;

  const CalendarScreen({
    super.key,
    required this.controller,
    this.onOpenSettings,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _weekLabels = ['日', '一', '二', '三', '四', '五', '六'];

  late DateTime _focusedMonth;
  late DateTime _selectedDate;
  bool _isRefreshingDayData = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  Future<void> _refreshSelectedDayData() async {
    if (_isRefreshingDayData) return;
    setState(() => _isRefreshingDayData = true);
    try {
      final result =
          await widget.controller.refreshMonthEventsFromRemote(_focusedMonth);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新資料失敗：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isRefreshingDayData = false);
      }
    }
  }

  void _changeMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
        1,
      );
      _selectedDate = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    });
  }

  void _goToToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month, 1);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  Future<void> _openEventEditor({CalendarEvent? event}) async {
    final result = await showModalBottomSheet<CalendarEvent>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EventEditorSheet(
        date: _selectedDate,
        initialEvent: event,
        availableCodes: widget.controller.flightCodes,
      ),
    );
    if (result == null) return;
    await widget.controller.saveCalendarEvent(result);
  }

  Future<void> _confirmDeleteEvent(CalendarEvent event) async {
    if (event.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除行程'),
        content: Text('確定要刪除「${event.title}」嗎？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteCalendarEvent(event.id!);
    }
  }

  Future<void> _openAiAnalysis({bool forceReanalyze = false}) async {
    final cached = widget.controller.cachedAiAnalysis(
      _focusedMonth.year,
      _focusedMonth.month,
    );
    if (!forceReanalyze && cached != null && cached.usedGemini) {
      await _showAiResultDialog(cached);
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            SkyMascotSticker.random(seed: 23, size: 48),
            const SizedBox(width: 14),
            const Expanded(child: Text('正在分析當月飛行狀況與時數...')),
          ],
        ),
      ),
    );

    try {
      final result = await widget.controller.analyzeMonth(
        _focusedMonth.year,
        _focusedMonth.month,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await _showAiResultDialog(result);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI 分析失敗：$e')),
      );
    }
  }

  Future<void> _showAiResultDialog(AiAnalysisResult result) async {
    final reanalyzeRequested = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${_focusedMonth.month}月 ${result.usedGemini ? 'AI 分析' : '班表統計'}',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (result.usedGemini) ...[
                Text(
                  result.formattedAnalyzedDate.isNotEmpty
                      ? '分析日期：${result.formattedAnalyzedDate}'
                      : '分析日期：先前紀錄',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(label: Text('飛行 ${result.stats.flightDays} 天')),
                  Chip(label: Text('外站 ${result.stats.layoverDays} 天')),
                  Chip(label: Text('休假 ${result.stats.offDays} 天')),
                  Chip(label: Text('飛時 ${result.stats.formattedFlightHours}')),
                ],
              ),
              const SizedBox(height: 12),
              Text(result.summaryText),
            ],
          ),
        ),
        actions: [
          if (!widget.controller.isFamilyMode &&
              !widget.controller.isViewingSharedRoster)
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重新分析'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('關閉'),
          ),
        ],
      ),
    );
    if (reanalyzeRequested == true && mounted) {
      await _openAiAnalysis(forceReanalyze: true);
    }
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _manualSyncSubscriptions() async {
    final summary = await widget.controller.refreshSubscriptions();
    if (!mounted) return;
    if (summary.totalCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('目前尚未訂閱任何親友班表')),
      );
      return;
    }
    if (summary.allSucceeded) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已手動同步雲端班表（成功更新 ${summary.syncedCount} 位親友）'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '同步部分失敗（成功 ${summary.syncedCount}/${summary.totalCount}），請確認網路通暢後再試',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final dayEvents = widget.controller.detailEventsForDate(_selectedDate);
        final monthTotal = widget.controller.countEventsInMonth(
          _focusedMonth.year,
          _focusedMonth.month,
        );
        final isShared = widget.controller.isViewingSharedRoster;
        final isFamily = widget.controller.isFamilyMode;

        return Scaffold(
          backgroundColor: sky.canvasBg,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.flight_takeoff_rounded,
                  size: 20,
                  color: sky.accentBrand,
                ),
                const SizedBox(width: 8),
                const Text('飛行行事曆'),
              ],
            ),
            actions: [
              if (widget.controller.subscriptions.isNotEmpty)
                IconButton(
                  tooltip: '手動同步雲端資料',
                  onPressed: widget.controller.isSyncingSubscriptions
                      ? null
                      : _manualSyncSubscriptions,
                  icon: widget.controller.isSyncingSubscriptions
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: sky.accentBrand,
                          ),
                        )
                      : Icon(
                          Icons.cloud_sync_outlined,
                          color: sky.accentBrand,
                        ),
                ),
              if (!isFamily && !isShared)
                IconButton(
                  tooltip: 'AI 當月班表分析',
                  onPressed: _openAiAnalysis,
                  icon: Icon(
                    Icons.auto_awesome_rounded,
                    color: sky.accentBrand,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: OutlinedButton(
                  onPressed: _goToToday,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: sky.surfaceCard,
                    foregroundColor: sky.accentBrand,
                    side: BorderSide(color: sky.borderSubtle),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text(
                    '今天',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          floatingActionButton: (isShared || isFamily)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openEventEditor(),
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 3,
                  shape: const StadiumBorder(),
                  icon: Icon(Icons.add_rounded, color: sky.accentSoft),
                  label: const Text(
                    '新增行程',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
          body: CustomScrollView(
            slivers: [
              if (widget.controller.subscriptions.isNotEmpty)
                SliverToBoxAdapter(child: _buildOwnerSwitcher(theme, sky))
              else if (isFamily)
                SliverToBoxAdapter(child: _buildFamilyEmptyBanner(theme, sky)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  child: SkySurfaceCard(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                    child: Column(
                      children: [
                        _buildMonthHeader(theme, sky, monthTotal),
                        const SizedBox(height: 4),
                        _buildWeekdayRow(theme, sky),
                        const SizedBox(height: 4),
                        _buildCalendarGrid(theme, sky, today),
                      ],
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _buildSelectedDayHeader(
                  theme,
                  sky,
                  dayEvents,
                  readOnly: isShared || isFamily,
                ),
              ),
              if (dayEvents.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    child: _buildNoEventsPlaceholder(theme, sky),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 92),
                  sliver: SliverList.builder(
                    itemCount: dayEvents.length,
                    itemBuilder: (context, index) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: _buildEventCard(
                          theme,
                          sky,
                          dayEvents[index],
                          readOnly: isShared || isFamily,
                          showMascotStub: true,
                          mascotSeed: _selectedDate.day +
                              _selectedDate.month * 31 +
                              index,
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFamilyEmptyBanner(ThemeData theme, SkyThemeExtension sky) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      child: SkySurfaceCard(
        padding: const EdgeInsets.all(14),
        color: sky.surfaceTint,
        child: Row(
          children: [
            SkyMascotSticker.random(seed: 7, size: 52),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '尚未訂閱雲端班表',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '至「設定 → 共享行事曆」輸入組員邀請碼（SKY-XXXXXX），開啟 App 即自動同步。',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (widget.onOpenSettings != null) ...[
              const SizedBox(width: 8),
              FilledButton(
                onPressed: widget.onOpenSettings,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('前往設定'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOwnerSwitcher(ThemeData theme, SkyThemeExtension sky) {
    final activeCode = widget.controller.activeSubscriptionCode;
    final isSyncing = widget.controller.isSyncingSubscriptions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      child: Row(
        children: [
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
                scrollbars: false,
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.controller.isFamilyMode) ...[
                      _buildOwnerChip(
                        theme: theme,
                        sky: sky,
                        label: '我的班表',
                        selected: activeCode == null,
                        onTap: () => widget.controller.selectCalendarOwner(null),
                      ),
                      const SizedBox(width: 8),
                    ],
                    for (final sub in widget.controller.subscriptions) ...[
                      _buildOwnerChip(
                        theme: theme,
                        sky: sky,
                        label: sub.ownerName,
                        selected: activeCode == sub.inviteCode,
                        onTap: () => widget.controller
                            .selectCalendarOwner(sub.inviteCode),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            onPressed: isSyncing ? null : _manualSyncSubscriptions,
            icon: isSyncing
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: sky.accentBrand,
                    ),
                  )
                : Icon(Icons.sync_rounded, size: 16, color: sky.accentBrand),
            label: const Text('手動同步'),
            style: OutlinedButton.styleFrom(
              backgroundColor: sky.surfaceCard,
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerChip({
    required ThemeData theme,
    required SkyThemeExtension sky,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? sky.accentSoft : sky.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? sky.accentBrand.withValues(alpha: 0.35)
              : sky.borderSubtle,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: sky.accentBrand,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurface.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMonthHeader(
    ThemeData theme,
    SkyThemeExtension sky,
    int monthTotal,
  ) {
    final label =
        '${_focusedMonth.year} 年 ${_focusedMonth.month.toString().padLeft(2, '0')} 月';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: '上個月',
            onPressed: () => _changeMonth(-1),
            icon: Icon(Icons.chevron_left_rounded, color: sky.mutedText),
          ),
          Expanded(
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '本月 $monthTotal 筆行程',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: sky.mutedText,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '下個月',
            onPressed: () => _changeMonth(1),
            icon: Icon(Icons.chevron_right_rounded, color: sky.mutedText),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayRow(ThemeData theme, SkyThemeExtension sky) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: List.generate(7, (i) {
          final isWeekend = i == 0 || i == 6;
          return Expanded(
            child: Center(
              child: Text(
                _weekLabels[i],
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isWeekend ? sky.accentBrand : sky.mutedText,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCalendarGrid(
    ThemeData theme,
    SkyThemeExtension sky,
    DateTime today,
  ) {
    final firstDayOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final leadingBlanks = firstDayOfMonth.weekday % 7;
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final totalCells = ((leadingBlanks + daysInMonth + 6) ~/ 7) * 7;
    final selectedPairingIds = widget.controller
        .eventsForDate(_selectedDate)
        .map((e) => e.pairingId)
        .where((id) => id.isNotEmpty)
        .toSet();

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: totalCells,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        mainAxisExtent: 64,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemBuilder: (context, index) {
        final dayNumber = index - leadingBlanks + 1;
        if (dayNumber < 1 || dayNumber > daysInMonth) {
          return const SizedBox.shrink();
        }

        final date =
            DateTime(_focusedMonth.year, _focusedMonth.month, dayNumber);
        final events = widget.controller.eventsForDate(date);
        final isSelected = _isSameDay(date, _selectedDate);
        final isToday = _isSameDay(date, today);
        final isInSelectedPairing = !isSelected &&
            selectedPairingIds.isNotEmpty &&
            events.any((e) => selectedPairingIds.contains(e.pairingId));

        return InkWell(
          onTap: () => setState(() => _selectedDate = date),
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
            decoration: BoxDecoration(
              color: isSelected
                  ? sky.accentSoft
                  : isInSelectedPairing
                      ? sky.accentSoft.withValues(alpha: 0.45)
                      : isToday
                          ? sky.surfaceTint
                          : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected
                    ? sky.accentBrand
                    : isInSelectedPairing
                        ? sky.accentBrand.withValues(alpha: 0.45)
                        : isToday
                            ? sky.accentBrand.withValues(alpha: 0.5)
                            : sky.borderSubtle.withValues(alpha: 0.45),
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Text(
                  '$dayNumber',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight:
                        isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isSelected
                        ? theme.colorScheme.primary
                        : isToday
                            ? sky.accentBrand
                            : theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                if (events.isNotEmpty)
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: _buildDayBadge(sky, events),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDayBadge(SkyThemeExtension sky, List<CalendarEvent> events) {
    final primary = events.first;
    final codeUpper = primary.code.toUpperCase();
    final isLayover = codeUpper == 'LAYOVER';
    final isDuty = codeUpper == 'SBY' ||
        codeUpper.startsWith('AIC') ||
        codeUpper.startsWith('ICT') ||
        codeUpper.startsWith('ICRT') ||
        codeUpper.contains('+') ||
        codeUpper.startsWith('CCD') ||
        codeUpper.startsWith('MTM') ||
        codeUpper.startsWith('PT') ||
        codeUpper.startsWith('SH') ||
        codeUpper == 'SIM' ||
        codeUpper == 'TRN' ||
        codeUpper == 'OJT';

    final Color bgColor;
    final Color fgColor;
    if (primary.isOffDay) {
      bgColor = sky.dayOffBg;
      fgColor = sky.dayOffFg;
    } else if (isLayover) {
      bgColor = sky.layoverBg;
      fgColor = sky.layoverFg;
    } else if (isDuty) {
      bgColor = sky.dutyBg;
      fgColor = sky.dutyFg;
    } else {
      bgColor = sky.flightBarBg;
      fgColor = sky.flightBarFg;
    }

    final String label;
    if (events.length == 1) {
      label = isLayover
          ? (primary.destination.isNotEmpty
              ? '外站 ${primary.destination}'
              : '外站')
          : primary.code;
    } else {
      final line1 = events[0].code;
      final line2 = events.length > 2 ? '${events[1].code}+' : events[1].code;
      label = '$line1\n$line2';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: events.length >= 2 ? 8.5 : 9,
          height: 1.15,
          fontWeight: FontWeight.w700,
          color: fgColor,
        ),
      ),
    );
  }

  Widget _buildSelectedDayHeader(
    ThemeData theme,
    SkyThemeExtension sky,
    List<CalendarEvent> dayEvents, {
    bool readOnly = false,
  }) {
    final weekday = _weekLabels[_selectedDate.weekday % 7];
    final dateTitle =
        '${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.day.toString().padLeft(2, '0')}（週$weekday）';
    final count = dayEvents.length;

    String? pairingSpan;
    for (final ev in dayEvents) {
      if (ev.pairingStartDate.isNotEmpty &&
          ev.pairingEndDate.isNotEmpty &&
          ev.pairingStartDate != ev.pairingEndDate) {
        final startShort = ev.pairingStartDate.length >= 10
            ? ev.pairingStartDate.substring(5).replaceAll('-', '/')
            : ev.pairingStartDate;
        final endShort = ev.pairingEndDate.length >= 10
            ? ev.pairingEndDate.substring(5).replaceAll('-', '/')
            : ev.pairingEndDate;
        pairingSpan = '$startShort ➔ $endShort';
        break;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  dateTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  count == 0
                      ? '無排班'
                      : pairingSpan != null
                          ? '整趟 $pairingSpan（共 $count 筆）'
                          : '$count 筆行程',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: sky.mutedText,
                  ),
                ),
              ],
            ),
          ),
          if (!readOnly) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _isRefreshingDayData ? null : _refreshSelectedDayData,
              style: OutlinedButton.styleFrom(
                backgroundColor: sky.surfaceCard,
                foregroundColor: sky.accentBrand,
                side: BorderSide(color: sky.borderSubtle),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isRefreshingDayData)
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: sky.accentBrand,
                      ),
                    )
                  else
                    Icon(
                      Icons.sync_rounded,
                      size: 14,
                      color: sky.accentBrand,
                    ),
                  const SizedBox(width: 4),
                  Text(
                    _isRefreshingDayData ? '更新中' : '更新資料',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNoEventsPlaceholder(ThemeData theme, SkyThemeExtension sky) {
    return Center(
      child: SkySurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        color: sky.surfaceTint,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SkyMascotSticker(
              role: SkyMascotRole.dayOff,
              size: 76,
            ),
            const SizedBox(height: 8),
            Text(
              '這一天尚未安排行程',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: sky.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _compactEventTitle(CalendarEvent event) {
    return compactRosterTitle(
      title: event.title,
      code: event.code,
      airline: event.airline,
    );
  }

  Widget _buildEventCard(
    ThemeData theme,
    SkyThemeExtension sky,
    CalendarEvent event, {
    bool readOnly = false,
    bool showMascotStub = false,
    int mascotSeed = 0,
  }) {
    final isOff = event.isOffDay;
    final codeUpper = event.code.toUpperCase();
    final isLayover = codeUpper == 'LAYOVER';
    final isDuty = codeUpper == 'SBY' ||
        codeUpper.startsWith('AIC') ||
        codeUpper.startsWith('ICT') ||
        codeUpper.startsWith('ICRT') ||
        codeUpper.contains('+') ||
        codeUpper.startsWith('CCD') ||
        codeUpper.startsWith('MTM') ||
        codeUpper.startsWith('PT') ||
        codeUpper.startsWith('SH') ||
        codeUpper == 'SIM' ||
        codeUpper == 'TRN' ||
        codeUpper == 'OJT';

    final Color pillBg;
    final Color pillFg;
    final IconData pillIcon;
    if (isOff) {
      pillBg = sky.dayOffBg;
      pillFg = sky.dayOffFg;
      pillIcon = Icons.nightlight_round;
    } else if (isLayover) {
      pillBg = sky.layoverBg;
      pillFg = sky.layoverFg;
      pillIcon = Icons.luggage_rounded;
    } else if (isDuty) {
      pillBg = sky.dutyBg;
      pillFg = sky.dutyFg;
      pillIcon = Icons.work_outline_rounded;
    } else {
      pillBg = sky.accentSoft;
      pillFg = sky.accentBrand;
      pillIcon = Icons.flight_takeoff_rounded;
    }

    final Widget? stub = showMascotStub
        ? SkyMascotSticker.random(
            seed: mascotSeed,
            size: 64,
            pool: isOff
                ? const [
                    SkyMascotRole.dayOff,
                    SkyMascotRole.yayCheer,
                    SkyMascotRole.peekingHi,
                    SkyMascotRole.playfulWink,
                  ]
                : isDuty
                    ? const [
                        SkyMascotRole.sleepyStandby,
                        SkyMascotRole.coffeeFuel,
                        SkyMascotRole.hardWork,
                        SkyMascotRole.engineer,
                        SkyMascotRole.dizzyJetLag,
                      ]
                    : isLayover
                        ? const [
                            SkyMascotRole.cabinCrew,
                            SkyMascotRole.dayOff,
                            SkyMascotRole.dizzyJetLag,
                            SkyMascotRole.playfulWink,
                            SkyMascotRole.coffeeFuel,
                          ]
                        : const [
                            SkyMascotRole.captain,
                            SkyMascotRole.cabinCrew,
                            SkyMascotRole.engineer,
                            SkyMascotRole.playfulWink,
                            SkyMascotRole.hardWork,
                            SkyMascotRole.coffeeFuel,
                            SkyMascotRole.yayCheer,
                            SkyMascotRole.dizzyJetLag,
                            SkyMascotRole.rushing,
                            SkyMascotRole.peekingHi,
                          ],
          )
        : null;

    final displayTitle = _compactEventTitle(event);
    final noteSegments = event.notes
        .split(RegExp(r'[｜|]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return SkyBoardingPassCard(
      accentColor: isOff ? sky.dayOffFg.withValues(alpha: 0.7) : sky.accentBrand,
      stubWidth: 78,
      stubContent: stub,
      mainContent: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SkyStatusPill(
                    label: event.code,
                    backgroundColor: pillBg,
                    foregroundColor: pillFg,
                    icon: pillIcon,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4.5,
                    ),
                    fontSize: 12,
                  ),
                ),
              ),
              if (!readOnly) ...[
                IconButton(
                  tooltip: '編輯',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(Icons.edit_outlined, size: 18, color: sky.mutedText),
                  onPressed: () => _openEventEditor(event: event),
                ),
                IconButton(
                  tooltip: '刪除',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: sky.mutedText,
                  ),
                  onPressed: () => _confirmDeleteEvent(event),
                ),
              ],
            ],
          ),
          if (displayTitle.isNotEmpty &&
              displayTitle.toUpperCase() != event.code.toUpperCase()) ...[
            const SizedBox(height: 6),
            Text(
              displayTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _InfoPill(
                icon: Icons.schedule_rounded,
                label: event.timeRangeLabel,
              ),
              if (event.duration.isNotEmpty)
                _InfoPill(
                  icon: Icons.timelapse_rounded,
                  label: event.duration,
                ),
            ],
          ),
          if (event.terminalGateSummary.isNotEmpty) ...[
            const SizedBox(height: 7),
            _InfoPill(
              icon: Icons.connecting_airports_rounded,
              label: event.terminalGateSummary,
            ),
          ],
          for (var i = 0; i < noteSegments.length; i++) ...[
            const SizedBox(height: 6),
            _InfoPill(
              icon: noteSegments[i].startsWith('機型')
                  ? Icons.airplanemode_active_rounded
                  : noteSegments.length > 1
                      ? Icons.place_outlined
                      : Icons.notes_rounded,
              label: noteSegments[i],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoPill({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14.5, color: sky.accentBrand),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: sky.mutedText,
            ),
          ),
        ),
      ],
    );
  }
}
