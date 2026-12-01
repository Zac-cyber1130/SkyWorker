import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/local_database.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import 'code_database_screen.dart';
import 'import_roster_screen.dart';

class SettingsScreen extends StatelessWidget {
  final RosterController controller;
  final VoidCallback? onSwitchToCalendar;

  const SettingsScreen({
    super.key,
    required this.controller,
    this.onSwitchToCalendar,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('設定'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _SettingsMenuCard(
                icon: Icons.document_scanner_outlined,
                title: '匯入當月班表',
                subtitle: '上傳班表截圖進行 OCR 辨識、自動配對去回程並存入行事曆',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ImportRosterScreen(
                        controller: controller,
                        onImportCompleted: () {
                          Navigator.of(context).pop();
                          onSwitchToCalendar?.call();
                        },
                      ),
                    ),
                  );
                },
              ),
              _SettingsMenuCard(
                icon: Icons.flight_class_outlined,
                title: '代碼資料庫',
                subtitle: '管理地端航班與勤務代碼（共 ${controller.flightCodes.length} 筆）',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          CodeDatabaseScreen(controller: controller),
                    ),
                  );
                },
              ),
              _SettingsMenuCard(
                icon: Icons.palette_outlined,
                title: '介面風格',
                subtitle: '目前主題：${controller.themeStyle.displayName}',
                onTap: () => _openThemePicker(context),
              ),
              _SettingsMenuCard(
                icon: Icons.people_outline,
                title: '共享行事曆',
                subtitle: controller.subscriptions.isEmpty
                    ? '我的邀請碼：${controller.ownerShareCode}（雲端即時訂閱）'
                    : '已訂閱 ${controller.subscriptions.length} 位親友 · 邀請碼 ${controller.ownerShareCode}',
                onTap: () => _openShareSheet(context),
              ),
              _SettingsMenuCard(
                icon: Icons.auto_awesome_outlined,
                title: '連接 AI (API KEY)',
                subtitle: controller.geminiApiKey.isEmpty
                    ? '設定 Google Gemini API Key 以分析當月飛行狀況'
                    : '已設定 Google Gemini API Key（點擊管理或執行分析）',
                onTap: () => _openAiSettingsSheet(context),
              ),
              _SettingsMenuCard(
                icon: Icons.info_outline,
                title: '關於',
                subtitle: '飛行班表小幫手 v1.3.0 · 內建代碼版本 ${LocalDatabase.bundledCodesVersion}',
                onTap: () => _openAboutDialog(context, theme),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openThemePicker(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (context) {
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '選擇介面風格',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  for (final style in AppThemeStyle.values)
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: controller.themeStyle == style
                              ? style.previewAccent
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: controller.themeStyle == style ? 2 : 1,
                        ),
                      ),
                      child: ListTile(
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: style.previewPrimary,
                            ),
                            const SizedBox(width: 4),
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: style.previewAccent,
                            ),
                          ],
                        ),
                        title: Text(
                          style.displayName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(style.subtitle),
                        trailing: controller.themeStyle == style
                            ? const Icon(Icons.check_circle)
                            : null,
                        onTap: () async {
                          await controller.setThemeStyle(style);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openShareSheet(BuildContext context) async {
    final nameCtrl = TextEditingController(text: controller.ownerDisplayName);
    final subscribeCtrl = TextEditingController();
    var autoSync = controller.autoCloudSync;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '共享行事曆（雲端即時訂閱）',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '主要上傳者產生固定邀請碼後，親友只需輸入一次即可長期訂閱，往後您更新班表時親友端會自動同步。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    Card(
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '我的固定共享邀請碼',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    controller.ownerShareCode,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 2,
                                        ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: controller.ownerShareCode,
                                      ),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已複製固定邀請碼')),
                                    );
                                  },
                                  icon: const Icon(Icons.copy, size: 16),
                                  label: const Text('複製'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: '分享顯示名稱',
                                hintText: '例如：機師小明',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('更新班表時自動雲端同步'),
                              value: autoSync,
                              onChanged: (v) =>
                                  setModalState(() => autoSync = v),
                            ),
                            FilledButton.icon(
                              onPressed: () async {
                                await controller.updateShareProfile(
                                  displayName: nameCtrl.text,
                                  autoSync: autoSync,
                                );
                                await controller.publishMyRoster();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('已將最新班表同步至雲端共享頻道'),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.cloud_upload_outlined),
                              label: const Text('立即發佈 / 同步我的班表'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '訂閱親友班表',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subscribeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              hintText: '輸入親友邀請碼（如 SKY-XXXX）',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final sub = await controller.subscribeByInviteCode(
                              subscribeCtrl.text,
                            );
                            if (!context.mounted) return;
                            if (sub == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('找不到此邀請碼的共享班表，請確認上傳者已先發佈'),
                                ),
                              );
                            } else {
                              subscribeCtrl.clear();
                              setModalState(() {});
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('已成功訂閱「${sub.ownerName}」的班表'),
                                ),
                              );
                            }
                          },
                          child: const Text('訂閱'),
                        ),
                      ],
                    ),
                    if (controller.subscriptions.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      for (final sub in controller.subscriptions)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline),
                          ),
                          title: Text(sub.ownerName),
                          subtitle: Text(
                            '邀請碼：${sub.inviteCode} · ${sub.events.length} 筆行程',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () {
                                  controller
                                      .selectCalendarOwner(sub.inviteCode);
                                  Navigator.of(context).pop();
                                  onSwitchToCalendar?.call();
                                },
                                child: const Text('查看'),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  await controller
                                      .removeSubscription(sub.inviteCode);
                                  setModalState(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openAiSettingsSheet(BuildContext context) async {
    final keyCtrl = TextEditingController(text: controller.geminiApiKey);
    var obscure = true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '連接 AI (Google Gemini API KEY)',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'AI 功能專門用於分析當月班表的「飛行狀況、外站天數、飛行時數、飛行機型種類」。金鑰僅儲存於本機裝置。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: keyCtrl,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      labelText: 'Google Gemini API Key',
                      hintText: 'AIzaSy...',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setModalState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (controller.geminiApiKey.isNotEmpty)
                        OutlinedButton(
                          onPressed: () async {
                            await controller.setGeminiApiKey('');
                            keyCtrl.clear();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已清除 Gemini API Key')),
                              );
                            }
                          },
                          child: const Text('清除'),
                        ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: () async {
                          await controller.setGeminiApiKey(keyCtrl.text);
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('已儲存 Google Gemini API Key'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.save),
                        label: const Text('儲存金鑰'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openAboutDialog(BuildContext context, ThemeData theme) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/app_logo.png',
                width: 40,
                height: 40,
                errorBuilder: (_, _, _) => const Icon(Icons.flight_takeoff),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('飛行班表小幫手')),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FlightRoster Sync · v1.1.0'),
            SizedBox(height: 8),
            Text('• 離線本機代碼資料庫版本：${LocalDatabase.bundledCodesVersion}'),
            Text('• 支援星宇月曆截圖 OCR 與內建行事曆管理'),
            Text('• 支援 Google Gemini AI 當月班表飛行分析'),
            Text('• 支援雲端邀請碼與親友即時訂閱同步'),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('確定'),
          ),
        ],
      ),
    );
  }
}

class _SettingsMenuCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsMenuCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: theme.colorScheme.secondary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: theme.colorScheme.primary, size: 26),
        ),
        title: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(subtitle),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
