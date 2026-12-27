import 'package:material_ui/material_ui.dart';

import '../services/ai_analysis_service.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sky/sky_widgets.dart';

class FlightStatsScreen extends StatefulWidget {
  final RosterController controller;

  const FlightStatsScreen({
    super.key,
    required this.controller,
  });

  @override
  State<FlightStatsScreen> createState() => _FlightStatsScreenState();
}

class _FlightStatsScreenState extends State<FlightStatsScreen> {
  late DateTime _focusedMonth;
  bool _isAnalyzing = false;
  String? _aiError;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
  }

  void _changeMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
        1,
      );
      _aiError = null;
    });
  }

  void _jumpToYearMonth(String ym) {
    final parts = ym.split('-');
    if (parts.length != 2) return;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (y == null || m == null) return;
    setState(() {
      _focusedMonth = DateTime(y, m, 1);
      _aiError = null;
    });
  }

  Future<void> _syncCrewAiToCloud() async {
    final ok = await widget.controller.syncSelfAiAnalysesToCloud();
    if (!mounted) return;
    final err = widget.controller.lastAiCloudSyncError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已將本月 AI 分析報告同步至雲端，親友端同步後即可查看'
              : 'AI 報告雲端同步失敗：${err ?? '請確認網路連線後再試'}',
        ),
      ),
    );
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          summary.allSucceeded
              ? '已手動同步最新雲端班表與 AI 報告（${summary.syncedCount} 位）'
              : '同步部分失敗（成功 ${summary.syncedCount}/${summary.totalCount}），請確認網路後再試',
        ),
      ),
    );
  }

  Future<void> _runAiAnalysis() async {
    final targetYear = _focusedMonth.year;
    final targetMonth = _focusedMonth.month;
    setState(() {
      _isAnalyzing = true;
      _aiError = null;
    });
    try {
      await widget.controller.analyzeMonth(targetYear, targetMonth);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() => _aiError = msg);
    } finally {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final monthEvents = widget.controller.eventsForMonth(
          _focusedMonth.year,
          _focusedMonth.month,
        );
        final offlineStats = AiAnalysisService.computeStats(
          year: _focusedMonth.year,
          month: _focusedMonth.month,
          monthEvents: monthEvents,
        );
        final cachedAi = widget.controller.cachedAiAnalysis(
          _focusedMonth.year,
          _focusedMonth.month,
        );
        final hasAiApplied = cachedAi != null && cachedAi.usedGemini;
        final displayStats = hasAiApplied ? cachedAi.stats : offlineStats;
        final hasApiKey = widget.controller.geminiApiKey.trim().isNotEmpty;

        final maxAircraftMin = displayStats.aircraftMinutes.values.isEmpty
            ? 1
            : displayStats.aircraftMinutes.values
                .reduce((a, b) => a > b ? a : b)
                .clamp(1, 999999);

        return Scaffold(
          backgroundColor: sky.canvasBg,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  size: 20,
                  color: sky.accentBrand,
                ),
                const SizedBox(width: 8),
                const Text('飛行統計'),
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
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: sky.surfaceCard,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: sky.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '上個月',
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        onPressed: () => _changeMonth(-1),
                        icon: Icon(
                          Icons.chevron_left_rounded,
                          size: 18,
                          color: sky.mutedText,
                        ),
                      ),
                      Text(
                        '${_focusedMonth.year}年${_focusedMonth.month.toString().padLeft(2, '0')}月',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        tooltip: '下個月',
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        onPressed: () => _changeMonth(1),
                        icon: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: sky.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              // 1. Hero Flight Hours Card
              SkySurfaceCard(
                showTopAccent: true,
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.flight_takeoff_rounded,
                                size: 16,
                                color: sky.accentBrand,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  hasAiApplied ? '累積飛時 (AI)' : '累積飛時',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: sky.mutedText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              displayStats.formattedFlightHours,
                              maxLines: 1,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (hasAiApplied) ...[
                            const SizedBox(height: 6),
                            SkyStatusPill(
                              label: cachedAi.usedGoogleSearch
                                  ? '聯網查核完成'
                                  : '標準 AI 分析完成',
                              backgroundColor: sky.accentSoft,
                              foregroundColor: sky.accentBrand,
                              icon: Icons.verified_rounded,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SkyMascotSticker.random(
                      seed: _focusedMonth.month + 41,
                      size: 82,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. 2x2 Bento KPI Grid
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.95,
                children: [
                  _StatTile(
                    label: '航段 / 天數',
                    value:
                        '${displayStats.flightLegs} 段 / ${displayStats.flightDays} 天',
                    icon: Icons.connecting_airports_rounded,
                    iconColor: sky.accentBrand,
                  ),
                  _StatTile(
                    label: '外站時數',
                    value: displayStats.formattedLayoverHours,
                    icon: Icons.luggage_rounded,
                    iconColor: sky.layoverFg,
                  ),
                  _StatTile(
                    label: '休假天數',
                    value: '${displayStats.offDays} 天',
                    icon: Icons.nightlight_round,
                    iconColor: sky.dayOffFg,
                  ),
                  _StatTile(
                    label: '勤務／待命',
                    value: '${displayStats.dutyStandbyDays} 天',
                    icon: Icons.work_outline_rounded,
                    iconColor: sky.dutyFg,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3. Aircraft Hours Card (Local / Total Month)
              SkySurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.airplanemode_active_rounded,
                              size: 18,
                              color: sky.accentBrand,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '執飛機型時數',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        if (hasAiApplied)
                          SkyStatusPill(
                            label: 'AI 已更新',
                            backgroundColor: sky.accentSoft,
                            foregroundColor: sky.accentBrand,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (displayStats.aircraftMinutes.isEmpty)
                      Text(
                        '本月尚無執飛機型資料',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: sky.mutedText,
                        ),
                      )
                    else
                      ...displayStats.aircraftMinutes.entries.map((e) {
                        final ratio =
                            (e.value / maxAircraftMin).clamp(0.08, 1.0);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Expanded(
                                    child: Text(
                                      e.key,
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    MonthlyRosterStats.formatAircraftDuration(
                                      e.value,
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: sky.mutedText,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 7,
                                  backgroundColor:
                                      sky.borderSubtle.withValues(alpha: 0.7),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    sky.accentBrand,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),

              // ============================================================
              // 4. Dedicated AI Analysis Section (Below Aircraft Hours)
              // ============================================================
              const SizedBox(height: 20),
              Builder(
                builder: (context) {
                  final isReadOnlyAi = widget.controller.isFamilyMode ||
                      widget.controller.isViewingSharedRoster;
                  final isSyncingAi = widget.controller.isSyncingAiToCloud;
                  final aiSyncError = widget.controller.lastAiCloudSyncError;
                  final otherSyncedMonths = widget.controller
                      .syncedAiMonthsForActiveOwner()
                      .where(
                        (ym) =>
                            ym !=
                            '${_focusedMonth.year.toString().padLeft(4, '0')}-${_focusedMonth.month.toString().padLeft(2, '0')}',
                      )
                      .toList();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                              color: sky.accentBrand,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'AI 班表分析',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            if (hasAiApplied)
                              SkyStatusPill(
                                label: cachedAi.formattedAnalyzedDate.isNotEmpty
                                    ? (isReadOnlyAi
                                        ? '雲端分析日期 ${cachedAi.formattedAnalyzedDate}'
                                        : '分析日期 ${cachedAi.formattedAnalyzedDate}')
                                    : (isReadOnlyAi ? '雲端已分析' : '已分析'),
                                backgroundColor: sky.surfaceTint,
                                foregroundColor: sky.mutedText,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (!isReadOnlyAi) ...[
                        // AI Control Card (Crew mode only — always allows re-analysis)
                        SkySurfaceCard(
                          showTopAccent: true,
                          padding: const EdgeInsets.all(15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (hasAiApplied) ...[
                                Row(
                                  children: [
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 15,
                                      color: sky.accentBrand,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        cachedAi.formattedAnalyzedDate.isNotEmpty
                                            ? '上次分析日期：${cachedAi.formattedAnalyzedDate}（可隨時重新分析更新）'
                                            : '本月已有分析紀錄（可隨時重新分析更新）',
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: sky.accentBrand,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                              ],
                              FilledButton.icon(
                                onPressed: _isAnalyzing ? null : _runAiAnalysis,
                                icon: _isAnalyzing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        hasAiApplied
                                            ? Icons.refresh_rounded
                                            : Icons.auto_awesome_rounded,
                                        size: 18,
                                        color: sky.accentSoft,
                                      ),
                                label: Text(
                                  _isAnalyzing
                                      ? 'AI 分析中...'
                                      : hasAiApplied
                                          ? '重新分析本月班表'
                                          : '開始分析',
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(44),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                hasApiKey
                                    ? '結合 TDX 實際起降準點統計與 Open-Meteo 16 天目的地天氣，由 AI 產出精簡總結與穿衣建議（結果自動保留並同步至雲端供親友查看）。'
                                    : AiAnalysisService.missingApiKeyMessage,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: sky.mutedText,
                                ),
                              ),
                              if (hasAiApplied &&
                                  widget.controller.isFirebaseReady) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Icon(
                                      aiSyncError != null
                                          ? Icons.cloud_off_rounded
                                          : Icons.cloud_done_outlined,
                                      size: 16,
                                      color: aiSyncError != null
                                          ? theme.colorScheme.error
                                          : sky.accentBrand,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        isSyncingAi
                                            ? '正在將 AI 報告同步至雲端...'
                                            : aiSyncError != null
                                                ? 'AI 雲端同步失敗：$aiSyncError'
                                                : 'AI 報告將自動同步至雲端供親友查看',
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: aiSyncError != null
                                              ? theme.colorScheme.error
                                              : sky.mutedText,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: isSyncingAi
                                          ? null
                                          : _syncCrewAiToCloud,
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                      ),
                                      child: Text(
                                        aiSyncError != null ? '重試同步' : '立即同步',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (_aiError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  '分析失敗：$_aiError',
                                  style:
                                      TextStyle(color: theme.colorScheme.error),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ] else if (!hasAiApplied) ...[
                        // Family / Shared mode read-only empty state (Option B)
                        SkySurfaceCard(
                          padding: const EdgeInsets.all(15),
                          color: sky.surfaceTint,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.cloud_sync_outlined,
                                    size: 18,
                                    color: sky.accentBrand,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '組員尚未分享本月 AI 分析報告，待組員執行分析並同步後即可於此查看。',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: sky.mutedText,
                                        height: 1.45,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (otherSyncedMonths.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '可查看已同步月份：',
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: sky.mutedText,
                                      ),
                                    ),
                                    for (final ym in otherSyncedMonths.take(4))
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          '${ym.replaceFirst('-', '年')}月',
                                        ),
                                        onPressed: () => _jumpToYearMonth(ym),
                                      ),
                                  ],
                                ),
                              ],
                              if (widget.controller.subscriptions.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    onPressed: widget
                                            .controller.isSyncingSubscriptions
                                        ? null
                                        : _manualSyncSubscriptions,
                                    icon: widget
                                            .controller.isSyncingSubscriptions
                                        ? SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: sky.accentBrand,
                                            ),
                                          )
                                        : Icon(
                                            Icons.sync_rounded,
                                            size: 16,
                                            color: sky.accentBrand,
                                          ),
                                    label: const Text('立即同步雲端'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      shape: const StadiumBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (hasAiApplied) ...[
                        SizedBox(height: isReadOnlyAi ? 0 : 12),
                        // AI Card 1: 本月已執飛航班
                        _buildCompletedFlightsCard(theme, sky, cachedAi),
                        const SizedBox(height: 12),
                        // AI Card 2: 本月未執飛航班
                        _buildUpcomingFlightsCard(theme, sky, cachedAi),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompletedFlightsCard(
    ThemeData theme,
    SkyThemeExtension sky,
    AiAnalysisResult result,
  ) {
    final completedAc = result.completedAircraftMinutes;
    final hasRate = result.onTimeRateLabel.isNotEmpty &&
        result.onTimeRateLabel != '尚無' &&
        result.onTimeRateLabel != '無';

    return SkySurfaceCard(
      showTopAccent: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.av_timer_rounded,
                    size: 18,
                    color: sky.accentBrand,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '本月已執飛航班',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (result.completedFlightMinutes != null)
                SkyStatusPill(
                  label: '已飛 ${result.formattedCompletedFlightHours}',
                  backgroundColor: sky.accentSoft,
                  foregroundColor: sky.accentBrand,
                ),
              if (hasRate)
                SkyStatusPill(
                  label: '準點率 ${result.onTimeRateLabel}',
                  backgroundColor: sky.dutyBg,
                  foregroundColor: sky.dutyFg,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            result.delaySummary.isNotEmpty
                ? result.delaySummary
                : '本月截至今日尚無已執飛航班紀錄。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: sky.mutedText,
              height: 1.5,
            ),
          ),
          if (!result.usedGoogleSearch) ...[
            const SizedBox(height: 6),
            Text(
              '※ 結合 TDX 實測起降／班表基準與 Open-Meteo 16 天氣象預報，由純文字 AI 彙整。',
              style: theme.textTheme.labelSmall?.copyWith(
                color: sky.mutedText.withValues(alpha: 0.85),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: sky.surfaceTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sky.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已飛行各機型時數',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: sky.accentBrand,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (completedAc.isEmpty)
                  Text(
                    '截至今日尚未有已執飛機型時數',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: sky.mutedText,
                    ),
                  )
                else
                  ...completedAc.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            Icons.airplanemode_active_rounded,
                            size: 14,
                            color: sky.accentBrand,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              e.key,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            MonthlyRosterStats.formatAircraftDuration(e.value),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpcomingFlightsCard(
    ThemeData theme,
    SkyThemeExtension sky,
    AiAnalysisResult result,
  ) {
    final upcoming = result.upcomingFlights;

    return SkySurfaceCard(
      padding: const EdgeInsets.all(16),
      color: sky.surfaceCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.wb_sunny_rounded,
                    size: 18,
                    color: sky.accentBrand,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '本月未執飛航班',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (upcoming.isNotEmpty)
                SkyStatusPill(
                  label: '尚餘 ${upcoming.length} 筆',
                  backgroundColor: sky.layoverBg,
                  foregroundColor: sky.layoverFg,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (upcoming.isNotEmpty)
            Column(
              children: [
                for (var i = 0; i < upcoming.length; i++) ...[
                  _UpcomingFlightRow(item: upcoming[i]),
                  if (i < upcoming.length - 1) const SizedBox(height: 10),
                ],
              ],
            )
          else if (result.weatherClothingAdvice.isNotEmpty)
            Text(
              result.weatherClothingAdvice,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: sky.mutedText,
                height: 1.5,
              ),
            )
          else
            Text(
              '本月已無尚未執飛航班。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: sky.mutedText,
              ),
            ),
        ],
      ),
    );
  }
}

class _UpcomingFlightRow extends StatelessWidget {
  final UpcomingFlightAdvice item;

  const _UpcomingFlightRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    final headerParts = [
      if (item.route.isNotEmpty) item.route,
      if (item.destinationCity.isNotEmpty) item.destinationCity,
    ].join(' · ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: sky.surfaceTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: sky.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (item.date.isNotEmpty)
                SkyStatusPill(
                  label: item.date,
                  backgroundColor: sky.accentSoft,
                  foregroundColor: sky.accentBrand,
                ),
              if (item.flightCode.isNotEmpty)
                Text(
                  item.flightCode,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              if (headerParts.isNotEmpty)
                Text(
                  headerParts,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: sky.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (item.weather.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.cloud_outlined,
                  size: 15,
                  color: sky.accentBrand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.weather,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (item.clothingAdvice.isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.checkroom_rounded,
                  size: 15,
                  color: sky.layoverFg,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.clothingAdvice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: sky.mutedText,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color iconColor;

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    return SkySurfaceCard(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: sky.mutedText,
                  ),
                ),
              ),
              Icon(icon, size: 16, color: iconColor),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
