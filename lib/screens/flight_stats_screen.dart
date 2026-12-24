import 'package:material_ui/material_ui.dart';

import '../services/ai_analysis_service.dart';
import '../state/roster_controller.dart';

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

        return Scaffold(
          appBar: AppBar(
            title: const Text('飛行統計'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              // Month Switcher Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color:
                        theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
                            Text(
                              '${_focusedMonth.year} 年 ${_focusedMonth.month.toString().padLeft(2, '0')} 月 飛行統計',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (hasAiApplied)
                              Text(
                                _aiResult!.usedGoogleSearch
                                    ? '✓ 已透過 Google Search 聯網查核完成'
                                    : '✓ 已完成 AI 分析',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Colors.green.shade700,
                                  fontWeight: FontWeight.bold,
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
                ),
              ),
              const SizedBox(height: 12),

              // 4 Core KPI Cards
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.9,
                children: [
                  _StatTile(
                    label: hasAiApplied ? '累積飛行時數 (AI)' : '累積飛行時數',
                    value: displayStats.formattedFlightHours,
                    icon: Icons.schedule,
                  ),
                  _StatTile(
                    label: '飛行航段 / 天數',
                    value:
                        '${displayStats.flightLegs} 段 / ${displayStats.flightDays} 天',
                    icon: Icons.flight_takeoff,
                  ),
                  _StatTile(
                    label: '外站時數',
                    value: displayStats.formattedLayoverHours,
                    icon: Icons.hotel_outlined,
                  ),
                  _StatTile(
                    label: '休假 / 勤務天數',
                    value:
                        '${displayStats.offDays} 休 / ${displayStats.dutyStandbyDays} 勤',
                    icon: Icons.beach_access_outlined,
                  ),
                ],
              ),

              if (hasAiApplied &&
                  (_aiResult!.delaySummary.isNotEmpty ||
                      _aiResult!.completedFlightMinutes != null)) ...[
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: theme.colorScheme.secondary),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.av_timer,
                      color: theme.colorScheme.secondary,
                    ),
                    title: Text(
                      _aiResult!.completedFlightMinutes != null
                          ? '已執飛準點率與時數（已飛 ${_aiResult!.formattedCompletedFlightHours}）'
                          : '已執飛準點率與時數',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      _aiResult!.delaySummary.isNotEmpty
                          ? _aiResult!.delaySummary
                          : '已完成查核，詳見下方 AI 分析報告',
                    ),
                  ),
                ),
              ],

              if (hasAiApplied &&
                  _aiResult!.weatherClothingAdvice.isNotEmpty) ...[
                const SizedBox(height: 10),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: theme.colorScheme.primary.withValues(alpha: 0.45),
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.wb_sunny_outlined,
                      color: theme.colorScheme.secondary,
                    ),
                    title: const Text(
                      '尚未執飛目的地天氣與穿著建議',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(_aiResult!.weatherClothingAdvice),
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Aircraft Hours Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color:
                        theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasAiApplied ? '執飛機型時數統計（AI 已更新）' : '執飛機型時數統計',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (displayStats.aircraftMinutes.isEmpty)
                        Text(
                          '本月尚無執飛機型資料',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        ...displayStats.aircraftMinutes.entries.map(
                          (e) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.airplanemode_active,
                                  size: 18,
                                  color: theme.colorScheme.secondary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    e.key,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  MonthlyRosterStats.formatAircraftDuration(
                                    e.value,
                                  ),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // AI Analysis Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: theme.colorScheme.secondary.withValues(alpha: 0.6),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            color: theme.colorScheme.secondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'AI 分析當月班表',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (hasAiApplied)
                            Chip(
                              label: const Text('已完成 AI 分析'),
                              visualDensity: VisualDensity.compact,
                              backgroundColor: Colors.green.shade100,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _isAnalyzing ? null : _runAiAnalysis,
                        icon: _isAnalyzing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.auto_awesome),
                        label: Text(
                            _isAnalyzing
                                ? '正在透過 Google Search 聯網分析...'
                                : '執行 AI 當月班表分析'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        hasApiKey
                            ? '將透過 Gemini AI ＋ Google Search 聯網查核已執飛航班的準點率與已飛行時數，並查詢尚未執飛目的地的當地天氣與穿著建議。'
                            : AiAnalysisService.missingApiKeyMessage,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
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
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(_aiResult!.summaryText),
                        ),
                      ],
                    ],
                  ),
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

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: theme.colorScheme.secondary),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
