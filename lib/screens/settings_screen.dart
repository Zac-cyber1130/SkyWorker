import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/local_database.dart';
import '../services/cloud_sync_service.dart';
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
                icon: controller.isFamilyMode
                    ? Icons.favorite_outline
                    : Icons.flight_takeoff,
                title: '使用模式',
                subtitle: controller.isFamilyMode
                    ? '目前：親友模式（免登入訂閱，開啟 App 自動同步＋手動同步）'
                    : controller.isEmailVerified
                        ? '目前：組員模式 · 已綁定 ${controller.ownerEmail}'
                        : '目前：組員模式（匿名／離線使用，建議綁定 Email）',
                onTap: () => _openModeSwitchSheet(context),
              ),
              _SettingsMenuCard(
                icon: Icons.people_outline,
                title: '共享行事曆',
                subtitle: controller.isFamilyMode
                    ? controller.subscriptions.isEmpty
                        ? '尚未訂閱組員班表（點擊輸入 SKY-XXXXXX 邀請碼）'
                        : '已訂閱 ${controller.subscriptions.length} 位組員 · 開啟 App 自動同步一次'
                    : controller.subscriptions.isEmpty
                        ? '我的邀請碼：${controller.ownerShareCode}（Firebase 雲端訂閱同步）'
                        : '已訂閱 ${controller.subscriptions.length} 位親友 · 邀請碼 ${controller.ownerShareCode}',
                onTap: () => _openShareSheet(context),
              ),
              _SettingsMenuCard(
                icon: Icons.auto_awesome_outlined,
                title: '連接 AI (API KEY)',
                subtitle: controller.geminiApiKey.isEmpty
                    ? '加密儲存 Google Gemini API Key 以分析當月飛行狀況'
                    : '已安全儲存 Google Gemini API Key（點擊管理或清除）',
                onTap: () => _openAiSettingsSheet(context),
              ),
              _SettingsMenuCard(
                icon: Icons.info_outline,
                title: '關於',
                subtitle: '飛行班表小幫手 v1.7.0 · 內建代碼版本 ${LocalDatabase.bundledCodesVersion}',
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
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.paddingOf(context).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '選擇介面風格',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

  Future<void> _openModeSwitchSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (context) {
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.paddingOf(context).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '切換使用模式',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                    Card(
                      elevation: 0,
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.flight_takeoff),
                        ),
                        title: const Text(
                          '組員模式',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          controller.isEmailVerified
                              ? '管理與上傳個人班表 · 已綁定 ${controller.ownerEmail}'
                              : '管理與上傳個人班表 · 建議綁定 Email 以便換機還原',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (controller.isEmailVerified)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    final confirmed =
                                        await _confirmSignOutCrew(context);
                                    if (confirmed != true || !context.mounted) {
                                      return;
                                    }
                                    Navigator.of(context).pop();
                                    await controller.signOutCrewAccount();
                                  },
                                  icon: const Icon(Icons.logout, size: 16),
                                  label: const Text('登出'),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                ),
                              ),
                            if (controller.isCrewMode)
                              const Icon(Icons.check_circle),
                          ],
                        ),
                        onTap: () async {
                          await controller.switchAppMode(AppUserMode.crew);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                      ),
                    ),
                    Card(
                      elevation: 0,
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.favorite_outline),
                        ),
                        title: const Text(
                          '親友模式',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text(
                          '免登入訂閱組員班表，每次開啟 App 自動同步一次，亦可隨時手動同步',
                        ),
                        trailing: controller.isFamilyMode
                            ? const Icon(Icons.check_circle)
                            : null,
                        onTap: () async {
                          await controller.switchAppMode(AppUserMode.family);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                      ),
                    ),
                    if (controller.isCrewMode && !controller.isEmailVerified) ...[
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          _openEmailBindingSheet(context);
                        },
                        icon: const Icon(Icons.mark_email_read_outlined),
                        label: const Text(
                          '立即綁定 Email',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          );
        },
      );
    }

  Future<bool?> _confirmSignOutCrew(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('登出 Email 帳號', maxLines: 1, overflow: TextOverflow.ellipsis),
        content: Text(
          '確定要登出「${controller.ownerEmail}」嗎？\n\n本機已匯入的行事曆資料會保留，登出後您可以重新登入其他 Email 或改用匿名／親友模式。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('確定登出'),
          ),
        ],
      ),
    );
  }

  Future<void> _openEmailBindingSheet(BuildContext context) async {
    final emailCtrl = TextEditingController(text: controller.ownerEmail);
    final passwordCtrl = TextEditingController();
    var isRegisterMode = true;
    var obscure = true;
    var isBusy = false;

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
                bottom: MediaQuery.viewInsetsOf(context).bottom +
                    MediaQuery.paddingOf(context).bottom +
                    24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '綁定 Email 帳號',
                      maxLines: 1,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '將目前的匿名帳號綁定 Email 後，日後換手機或重裝 App 只需登入同一個 Email，即可自動還原原本的專屬邀請碼（SKY-XXXXXX）與雲端班表。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(
                            '註冊新帳號',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(
                            '登入還原',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: {isRegisterMode},
                      onSelectionChanged: isBusy
                          ? null
                          : (selection) => setModalState(
                                () => isRegisterMode = selection.first,
                              ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    enabled: !isBusy,
                    decoration: const InputDecoration(
                      labelText: 'Email 信箱',
                      hintText: 'pilot@example.com',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: obscure,
                    enabled: !isBusy,
                    decoration: InputDecoration(
                      labelText: '密碼（至少 6 碼）',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setModalState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () async {
                            setModalState(() => isBusy = true);
                            try {
                              final profile =
                                  await controller.bindOrSignInCrewEmail(
                                email: emailCtrl.text,
                                password: passwordCtrl.text,
                                isRegistering: isRegisterMode,
                              );
                              if (!context.mounted) return;
                              Navigator.of(context).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    profile.restoredFromCloud
                                        ? '已還原專屬邀請碼 ${profile.inviteCode} 與 ${profile.events.length} 筆雲端班表'
                                        : 'Email 綁定成功！專屬邀請碼：${profile.inviteCode}',
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '綁定／登入失敗：${CloudSyncService.formatAuthError(e)}',
                                  ),
                                ),
                              );
                            } finally {
                              if (context.mounted) {
                                setModalState(() => isBusy = false);
                              }
                            }
                          },
                    icon: isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.verified_user_outlined),
                    label: Text(
                      isBusy
                          ? '處理中...'
                          : isRegisterMode
                              ? '註冊並綁定 Email'
                              : '登入還原邀請碼',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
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
    var isPublishing = false;
    var isPullingOwner = false;
    var isSyncingSubs = false;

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
                bottom: MediaQuery.viewInsetsOf(context).bottom +
                    MediaQuery.paddingOf(context).bottom +
                    24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '共享行事曆',
                        maxLines: 1,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '組員產生專屬 6 碼固定邀請碼（SKY-XXXXXX）後，親友免登入輸入一次即可於每次開啟 App 時自動同步一次，亦可隨時手動同步雲端。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    if (!controller.isFamilyMode) ...[
                      Card(
                        elevation: 0,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      '我的邀請碼',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (controller.isEmailVerified)
                                    Chip(
                                      label: const Text('已綁定 Email'),
                                      visualDensity: VisualDensity.compact,
                                      avatar: const Icon(
                                        Icons.verified_outlined,
                                        size: 16,
                                      ),
                                    )
                                  else
                                    TextButton.icon(
                                      onPressed: () {
                                        Navigator.of(context).pop();
                                        _openEmailBindingSheet(context);
                                      },
                                      icon: const Icon(
                                        Icons.mark_email_unread_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('綁定 Email'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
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
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('已複製固定邀請碼'),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: const Text('複製'),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: '撤銷並重設新邀請碼',
                                    icon: const Icon(Icons.refresh),
                                    onPressed: () async {
                                      final confirmed =
                                          await showDialog<bool>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: const Text('重設固定邀請碼'),
                                          content: const Text(
                                            '重設後舊邀請碼將會立即失效，原訂閱親友需改用新邀請碼重新訂閱。確定要重設嗎？',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(ctx).pop(false),
                                              child: const Text('取消'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.of(ctx).pop(true),
                                              child: const Text('確定重設'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed != true) return;
                                      final nextCode = await controller
                                          .resetOwnerInviteCode();
                                      if (!context.mounted) return;
                                      setModalState(() {});
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text('已重設新邀請碼：$nextCode'),
                                        ),
                                      );
                                    },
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
                                title: const Text(
                                  '編輯後自動同步',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                value: autoSync,
                                onChanged: (v) =>
                                    setModalState(() => autoSync = v),
                              ),
                              FilledButton.icon(
                                onPressed: isPublishing || isPullingOwner
                                    ? null
                                    : () async {
                                        setModalState(
                                            () => isPublishing = true);
                                        try {
                                          await controller.updateShareProfile(
                                            displayName: nameCtrl.text,
                                            autoSync: autoSync,
                                          );
                                          final result = await controller
                                              .publishAndVerifyMyRoster();
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(result.message),
                                            ),
                                          );
                                        } finally {
                                          if (context.mounted) {
                                            setModalState(
                                                () => isPublishing = false);
                                          }
                                        }
                                      },
                                icon: isPublishing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.cloud_upload_outlined),
                                label: Text(
                                  isPublishing ? '上傳驗證中...' : '發佈並驗證雲端',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(44),
                                ),
                              ),
                              if (controller.isFirebaseReady) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: isPublishing || isPullingOwner
                                      ? null
                                      : () async {
                                          setModalState(
                                              () => isPullingOwner = true);
                                          try {
                                            final profile = await controller
                                                .syncMyRosterFromCloud();
                                            if (!context.mounted) return;
                                            setModalState(() {});
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  profile == null
                                                      ? '雲端尚無此帳號的已發佈班表，請先在有資料的裝置按「發佈並驗證雲端」'
                                                      : '已從雲端同步我的班表（邀請碼 ${profile.inviteCode}，共 ${profile.events.length} 筆行程）',
                                                ),
                                              ),
                                            );
                                          } catch (e) {
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text('雲端同步失敗：$e'),
                                              ),
                                            );
                                          } finally {
                                            if (context.mounted) {
                                              setModalState(
                                                () => isPullingOwner = false,
                                              );
                                            }
                                          }
                                        },
                                  icon: isPullingOwner
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.cloud_download_outlined,
                                          size: 18,
                                        ),
                                  label: Text(
                                    isPullingOwner ? '從雲端同步中...' : '從雲端下載我的班表',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    const Text(
                      '訂閱親友／組員班表',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                              hintText: '輸入邀請碼（如 SKY-XXXXXX）',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            try {
                              final sub =
                                  await controller.subscribeByInviteCode(
                                subscribeCtrl.text,
                              );
                              if (!context.mounted) return;
                              if (sub == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content:
                                        Text('找不到此邀請碼的共享班表，請確認上傳者已先發佈'),
                                  ),
                                );
                              } else {
                                subscribeCtrl.clear();
                                setModalState(() {});
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '已成功訂閱「${sub.ownerName}」的班表（開啟 App 時自動同步）',
                                    ),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('訂閱失敗：$e')),
                              );
                            }
                          },
                          child: const Text('訂閱'),
                        ),
                      ],
                    ),
                    if (controller.subscriptions.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: isSyncingSubs
                            ? null
                            : () async {
                                setModalState(() => isSyncingSubs = true);
                                try {
                                  final summary = await controller
                                      .refreshSubscriptions();
                                  if (!context.mounted) return;
                                  setModalState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        summary.allSucceeded
                                            ? '已手動同步最新雲端班表（${summary.syncedCount} 位）'
                                            : '同步部分失敗（成功 ${summary.syncedCount}/${summary.totalCount}），請確認網路後再試',
                                      ),
                                    ),
                                  );
                                } finally {
                                  if (context.mounted) {
                                    setModalState(() => isSyncingSubs = false);
                                  }
                                }
                              },
                        icon: isSyncingSubs
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.cloud_sync_outlined, size: 18),
                        label: Text(
                          isSyncingSubs ? '同步雲端資料中...' : '手動同步雲端班表',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                        ),
                      ),
                      const SizedBox(height: 8),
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
                bottom: MediaQuery.viewInsetsOf(context).bottom +
                    MediaQuery.paddingOf(context).bottom +
                    24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '連接 Gemini AI',
                      maxLines: 1,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'AI 功能用於分析當月班表與 AI 視覺辨識；金鑰以系統安全加密區（flutter_secure_storage）儲存在本機。注意：透過 API 傳送之班表資料可能依 AI 廠商條款被利用並用於訓練 AI，請確認知悉後再使用。',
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
                                content: Text('已加密儲存 Google Gemini API Key'),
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
            const Expanded(
              child: Text(
                '飛行班表小幫手',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('FlightRoster Sync · v1.7.0'),
              const SizedBox(height: 8),
              const Text('• 離線本機代碼資料庫版本：${LocalDatabase.bundledCodesVersion}'),
              const Text('• 支援星宇月曆截圖 OCR 與內建行事曆管理'),
              const Text('• 支援 Google Gemini AI 當月班表飛行分析（金鑰加密儲存於本機安全區）'),
              const Text('• 支援 Firebase Firestore 專屬邀請碼（SKY-XXXXXX），親友端每次開啟 App 自動同步一次並支援手動同步'),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: Colors.amber.shade900,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'AI API 使用注意事項',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: Colors.amber.shade900,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '使用「AI 班表分析」或「AI 視覺辨識」時，班表內容或截圖將透過您提供的 API Key 傳送至外部 AI 廠商（如 Google Gemini）處理。依各 AI 廠商政策（特別是免費額度方案），傳送之資料可能會被 AI 廠商利用並用於訓練 AI 模型。請確認您已充分知悉並接受此事項後再使用 AI 功能；若不希望上傳資料，請維持純離線模式。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.brown.shade900,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              showLicensePage(
                context: context,
                applicationName: '飛行班表小幫手',
                applicationVersion: 'v1.7.0',
                applicationLegalese: 'Tesseract OCR: Apache License 2.0 (see licenses/THIRD_PARTY_LICENSES.txt)',
              );
            },
            child: const Text('開放原始碼授權'),
          ),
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
