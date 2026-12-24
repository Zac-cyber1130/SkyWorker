import 'package:material_ui/material_ui.dart';

import '../models/calendar_event.dart';
import '../state/roster_controller.dart';
import '../widgets/event_editor_sheet.dart';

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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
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

  Future<void> _openAiAnalysis() async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('正在分析當月飛行狀況與時數...')),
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

      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            '${_focusedMonth.month}月 ${result.usedGemini ? 'AI 分析' : '班表統計'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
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
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('關閉'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI 分析失敗：$e')),
      );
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
          appBar: AppBar(
            title: const Text('飛行行事曆'),
            actions: [
              if (widget.controller.subscriptions.isNotEmpty)
                IconButton(
                  tooltip: '手動同步雲端資料',
                  onPressed: widget.controller.isSyncingSubscriptions
                      ? null
                      : _manualSyncSubscriptions,
                  icon: widget.controller.isSyncingSubscriptions
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync_outlined),
                ),
              IconButton(
                tooltip: 'AI 當月班表分析',
                onPressed: _openAiAnalysis,
                icon: const Icon(Icons.auto_awesome),
              ),
              TextButton.icon(
                onPressed: _goToToday,
                icon: const Icon(Icons.today, size: 18),
                label: const Text('今天'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.appBarTheme.foregroundColor,
                ),
              ),
            ],
          ),
          floatingActionButton: (isShared || isFamily)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openEventEditor(),
                  icon: const Icon(Icons.add),
                  label: const Text('新增行程'),
                ),
          body: CustomScrollView(
            slivers: [
              if (widget.controller.subscriptions.isNotEmpty)
                SliverToBoxAdapter(child: _buildOwnerSwitcher(theme))
              else if (isFamily)
                SliverToBoxAdapter(child: _buildFamilyEmptyBanner(theme)),
              SliverToBoxAdapter(child: _buildMonthHeader(theme, monthTotal)),
              SliverToBoxAdapter(child: _buildWeekdayRow(theme)),
              SliverToBoxAdapter(child: _buildCalendarGrid(theme, today)),
              const SliverToBoxAdapter(child: Divider(height: 1)),
              SliverToBoxAdapter(
                child: _buildSelectedDayHeader(theme, dayEvents),
              ),
              if (dayEvents.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: _buildNoEventsPlaceholder(theme),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  sliver: SliverList.builder(
                    itemCount: dayEvents.length,
                    itemBuilder: (context, index) {
                      return _buildEventCard(
                        theme,
                        dayEvents[index],
                        readOnly: isShared || isFamily,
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

  Widget _buildFamilyEmptyBanner(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_download_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '尚未訂閱雲端班表',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '請至「設定 → 共享行事曆」輸入組員邀請碼（SKY-XXXXXX），每次開啟 App 將自動同步一次，亦可隨時手動更新。',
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
    );
  }

  Widget _buildOwnerSwitcher(ThemeData theme) {
    final activeCode = widget.controller.activeSubscriptionCode;
    final isSyncing = widget.controller.isSyncingSubscriptions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (!widget.controller.isFamilyMode) ...[
                    ChoiceChip(
                      label: const Text('我的班表'),
                      selected: activeCode == null,
                      onSelected: (_) =>
                          widget.controller.selectCalendarOwner(null),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final sub in widget.controller.subscriptions) ...[
                    ChoiceChip(
                      label: Text(sub.ownerName),
                      selected: activeCode == sub.inviteCode,
                      onSelected: (_) => widget.controller
                          .selectCalendarOwner(sub.inviteCode),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            onPressed: isSyncing ? null : _manualSyncSubscriptions,
            icon: isSyncing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync, size: 16),
            label: const Text('手動同步'),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthHeader(ThemeData theme, int monthTotal) {
    final label =
        '${_focusedMonth.year} 年 ${_focusedMonth.month.toString().padLeft(2, '0')} 月';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: '上個月',
            onPressed: () => _changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  '本月已排 $monthTotal 筆行程',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '下個月',
            onPressed: () => _changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayRow(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: List.generate(7, (i) {
          final isWeekend = i == 0 || i == 6;
          return Expanded(
            child: Center(
              child: Text(
                _weekLabels[i],
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isWeekend
                      ? theme.colorScheme.error.withValues(alpha: 0.85)
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCalendarGrid(ThemeData theme, DateTime today) {
    final firstDayOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    // Sunday = 0, Monday = 1, ..., Saturday = 6
    final leadingBlanks = firstDayOfMonth.weekday % 7;
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final totalCells = ((leadingBlanks + daysInMonth + 6) ~/ 7) * 7;
    final selectedPairingIds = widget.controller
        .eventsForDate(_selectedDate)
        .map((e) => e.pairingId)
        .where((id) => id.isNotEmpty)
        .toSet();

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: GridView.builder(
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
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              decoration: BoxDecoration(
                color: isSelected
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.85)
                    : isInSelectedPairing
                        ? theme.colorScheme.primaryContainer
                            .withValues(alpha: 0.35)
                        : isToday
                            ? theme.colorScheme.secondary
                                .withValues(alpha: 0.16)
                            : theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected
                      ? theme.colorScheme.primary
                      : isInSelectedPairing
                          ? theme.colorScheme.primary.withValues(alpha: 0.55)
                          : theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.4),
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '$dayNumber',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: isSelected || isToday
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (events.isNotEmpty)
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: _buildDayBadge(theme, events),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDayBadge(ThemeData theme, List<CalendarEvent> events) {
    final primary = events.first;
    final isLayover = primary.code.toUpperCase() == 'LAYOVER';
    final bgColor = primary.isOffDay
        ? Colors.green.shade100
        : isLayover
            ? theme.colorScheme.secondaryContainer
            : primary.code.toUpperCase() == 'SBY'
                ? Colors.amber.shade100
                : theme.colorScheme.primary;
    final fgColor = primary.isOffDay
        ? Colors.green.shade900
        : isLayover
            ? theme.colorScheme.onSecondaryContainer
            : primary.code.toUpperCase() == 'SBY'
                ? Colors.amber.shade900
                : theme.colorScheme.onPrimary;

    final String label;
    if (events.length == 1) {
      label = isLayover
          ? (primary.destination.isNotEmpty ? '外站 ${primary.destination}' : '外站')
          : primary.code;
    } else {
      final line1 = events[0].code;
      final line2 = events.length > 2
          ? '${events[1].code}+'
          : events[1].code;
      label = '$line1\n$line2';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: events.length >= 2 ? 8.5 : 9,
          height: 1.15,
          fontWeight: FontWeight.bold,
          color: fgColor,
        ),
      ),
    );
  }

  Widget _buildSelectedDayHeader(
    ThemeData theme,
    List<CalendarEvent> dayEvents,
  ) {
    final weekday = _weekLabels[_selectedDate.weekday % 7];
    final dateTitle =
        '${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.day.toString().padLeft(2, '0')}（週$weekday）';
    final count = dayEvents.length;

    String? pairingSpan;
    for (final ev in dayEvents) {
      if (ev.pairingStartDate.isNotEmpty &&
          ev.pairingEndDate.isNotEmpty &&
          ev.pairingStartDate != ev.pairingEndDate) {
        final startShort =
            ev.pairingStartDate.length >= 10 ? ev.pairingStartDate.substring(5).replaceAll('-', '/') : ev.pairingStartDate;
        final endShort =
            ev.pairingEndDate.length >= 10 ? ev.pairingEndDate.substring(5).replaceAll('-', '/') : ev.pairingEndDate;
        pairingSpan = '$startShort ➔ $endShort';
        break;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          Text(
            dateTitle,
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              count == 0
                  ? '無排班'
                  : pairingSpan != null
                      ? '整趟 $pairingSpan（共 $count 筆）'
                      : '$count 筆行程',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoEventsPlaceholder(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.event_note_outlined,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 8),
          Text(
            '這一天尚未安排行程',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _compactEventTitle(CalendarEvent event) {
    final title = event.title.trim();
    final airline = event.airline.trim();
    if (airline.isNotEmpty && title.startsWith('$airline ')) {
      final stripped = title.substring(airline.length).trim();
      if (stripped.isNotEmpty) return stripped;
    }
    return title;
  }

  Widget _buildEventCard(
    ThemeData theme,
    CalendarEvent event, {
    bool readOnly = false,
  }) {
    final isOff = event.isOffDay;
    final accentColor = isOff
        ? Colors.green.shade700
        : event.code.toUpperCase() == 'SBY'
            ? Colors.amber.shade800
            : theme.colorScheme.primary;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    event.code,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _compactEventTitle(event),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!readOnly) ...[
                  IconButton(
                    tooltip: '編輯',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: () => _openEventEditor(event: event),
                  ),
                  IconButton(
                    tooltip: '刪除',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => _confirmDeleteEvent(event),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _InfoPill(
                  icon: Icons.schedule,
                  label: event.timeRangeLabel,
                ),
                if (event.duration.isNotEmpty)
                  _InfoPill(
                    icon: Icons.timelapse,
                    label: event.duration,
                  ),
              ],
            ),
            if (event.terminalGateSummary.isNotEmpty) ...[
              const SizedBox(height: 8),
              _InfoPill(
                icon: Icons.connecting_airports,
                label: event.terminalGateSummary,
              ),
            ],
            if (event.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              _InfoPill(
                icon: Icons.notes,
                label: event.notes,
              ),
            ],
          ],
        ),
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
