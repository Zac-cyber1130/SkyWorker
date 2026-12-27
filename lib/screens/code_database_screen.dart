import 'package:material_ui/material_ui.dart';

import '../models/flight_code.dart';
import '../state/roster_controller.dart';
import '../utils/display_text.dart';
import '../widgets/flight_code_editor_sheet.dart';

class CodeDatabaseScreen extends StatefulWidget {
  final RosterController controller;

  const CodeDatabaseScreen({
    super.key,
    required this.controller,
  });

  @override
  State<CodeDatabaseScreen> createState() => _CodeDatabaseScreenState();
}

class _CodeDatabaseScreenState extends State<CodeDatabaseScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openEditor({FlightCode? code}) async {
    final result = await showModalBottomSheet<FlightCode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FlightCodeEditorSheet(initialCode: code),
    );
    if (result == null) return;
    await widget.controller.saveFlightCode(result);
  }

  Future<void> _confirmDelete(FlightCode code) async {
    if (code.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除代碼'),
        content: Text('確定要從代碼資料庫刪除「${code.normalizedCode}」嗎？'),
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
      await widget.controller.deleteFlightCode(code.id!);
    }
  }

  Future<void> _checkOtaUpdate() async {
    final result =
        await widget.controller.checkAndApplyFlightCodeOta(force: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final filtered = widget.controller.flightCodes.where((item) {
          if (q.isEmpty) return true;
          return item.normalizedCode.toLowerCase().contains(q) ||
              item.title.toLowerCase().contains(q) ||
              item.airline.toLowerCase().contains(q) ||
              item.origin.toLowerCase().contains(q) ||
              item.destination.toLowerCase().contains(q) ||
              item.notes.toLowerCase().contains(q);
        }).toList();

        final otaVer = widget.controller.otaFlightCodesVersion;
        final otaSeason = widget.controller.otaFlightCodesSeason;
        final isCheckingOta = widget.controller.isCheckingFlightCodeOta;
        final versionLabel = otaVer > 0
            ? '雲端代碼庫 v$otaVer${otaSeason.isNotEmpty ? ' · $otaSeason' : ''}'
            : '內建代碼庫 · 支援自動熱更新';

        return Scaffold(
          appBar: AppBar(
            title: const Text('代碼資料庫'),
            actions: [
              IconButton(
                tooltip: '檢查雲端代碼庫更新 (OTA)',
                icon: isCheckingOta
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                onPressed: isCheckingOta ? null : _checkOtaUpdate,
              ),
              IconButton(
                tooltip: '重新匯入最新內建代碼',
                icon: const Icon(Icons.system_update_alt),
                onPressed: () async {
                  final count =
                      await widget.controller.syncBundledDefaultCodes();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已同步最新內建班表代碼（共 $count 筆）')),
                  );
                },
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('新增代碼'),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: '搜尋代碼、航線、航空公司或備註...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    filled: true,
                    isDense: true,
                  ),
                  onChanged: (val) => setState(() => _query = val),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Icon(
                      otaVer > 0
                          ? Icons.cloud_done_outlined
                          : Icons.inventory_2_outlined,
                      size: 15,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        versionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: isCheckingOta ? null : _checkOtaUpdate,
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label: Text(isCheckingOta ? '檢查中…' : '檢查更新'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          _query.isEmpty
                              ? '目前沒有代碼資料，點擊右下角新增'
                              : '找不到符合「$_query」的代碼',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          return _buildCodeCard(theme, filtered[index]);
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCodeCard(ThemeData theme, FlightCode item) {
    final isOff = item.isAllDay;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: InkWell(
        onTap: () => _openEditor(code: item),
        borderRadius: BorderRadius.circular(14),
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
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isOff
                          ? Colors.green.shade100
                          : theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.normalizedCode,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: isOff
                            ? Colors.green.shade900
                            : theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      compactRosterTitle(
                        title: item.title,
                        code: item.normalizedCode,
                        airline: item.airline,
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '編輯',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    onPressed: () => _openEditor(code: item),
                  ),
                  IconButton(
                    tooltip: '刪除',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 19),
                    onPressed: () => _confirmDelete(item),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        item.timeRangeLabel,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  if (item.duration.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.timelapse,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(item.duration, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  if (item.terminalGateSummary.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.connecting_airports,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.terminalGateSummary,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                ],
              ),
              if (item.notes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  item.notes,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
