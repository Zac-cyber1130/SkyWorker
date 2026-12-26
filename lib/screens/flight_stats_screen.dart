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
  AiAnalysisResult? _aiResult;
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
      _aiResult = null;
      _aiError = null;
    });
  }

  Future<void> _runAiAnalysis() async {
    setState(() {
      _isAnalyzing = true;
      _aiError = null;
    });
    try {
      final result = await widget.controller.analyzeMonth(
        _focusedMonth.year,
        _focusedMonth.month,
      );
      if (!mounted) return;
      setState(() => _aiResult = result);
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
        // When Gemini AI analysis has succeeded, overwrite top stats with AI results
        final hasAiApplied = _aiResult != null && _aiResult!.usedGemini;
        final displayStats = hasAiApplied ? _aiResult!.stats : offlineStats;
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
              // Hero Flight Hours Card with randomly scattered SkyStar Crew mascot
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
                              label: _aiResult!.usedGoogleSearch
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

              // 2x2 Bento KPI Grid
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.9,
                children: [
                  _StatTile(
                    label: '航段／天數',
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

              if (hasAiApplied &&
                  (_aiResult!.delaySummary.isNotEmpty ||
                      _aiResult!.completedFlightMinutes != null)) ...[
                const SizedBox(height: 12),
                SkySurfaceCard(
                  showTopAccent: true,
                  padding: const EdgeInsets.all(15),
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
                                '已執飛準點與飛時',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          if (_aiResult!.completedFlightMinutes != null)
                            SkyStatusPill(
                              label:
                                  '已飛 ${_aiResult!.formattedCompletedFlightHours}',
                              backgroundColor: sky.accentSoft,
                              foregroundColor: sky.accentBrand,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _aiResult!.delaySummary.isNotEmpty
                            ? _aiResult!.delaySummary
                            : '已完成查核，詳見下方 AI 報告',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: sky.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (hasAiApplied &&
                  _aiResult!.weatherClothingAdvice.isNotEmpty) ...[
                const SizedBox(height: 10),
                SkySurfaceCard(
                  padding: const EdgeInsets.all(15),
                  color: sky.surfaceTint,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.wb_sunny_rounded,
                            size: 18,
                            color: sky.accentBrand,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '外站天氣與穿著',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _aiResult!.weatherClothingAdvice,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: sky.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Aircraft Hours Card with champagne-gold progress bars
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
              const SizedBox(height: 12),

              // AI Analysis Card
              SkySurfaceCard(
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
                          ],
                        ),
                        if (hasAiApplied)
                          SkyStatusPill(
                            label: '已完成',
                            backgroundColor: sky.accentSoft,
                            foregroundColor: sky.accentBrand,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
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
                              Icons.auto_awesome_rounded,
                              size: 18,
                              color: sky.accentSoft,
                            ),
                      label: Text(_isAnalyzing ? 'AI 分析中...' : '開始分析'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hasApiKey
                          ? '透過 Gemini AI 與 Google Search 查核已執飛準點率與飛時，並查詢未執飛目的地天氣與穿著建議。'
                          : AiAnalysisService.missingApiKeyMessage,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: sky.mutedText,
                      ),
                    ),
                    if (_aiError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        '分析失敗：$_aiError',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    if (_aiResult != null && _aiResult!.usedGemini) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: sky.surfaceTint,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sky.borderSubtle),
                        ),
                        child: Text(_aiResult!.summaryText),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
