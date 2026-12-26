import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/local_database.dart';
import '../services/cloud_sync_service.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sky/sky_widgets.dart';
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
    final sky = context.sky;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: sky.canvasBg,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 20,
                  color: sky.accentBrand,
                ),
                const SizedBox(width: 8),
                const Text('設定'),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              // Top Boarding-Pass Profile Card with randomly scattered SkyStar Crew mascot
              SkyBoardingPassCard(
                stubWidth: 96,
                stubContent: SkyMascotSticker.random(seed: 73, size: 74),
                mainContent: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkyStatusPill(
                      label: controller.isFamilyMode ? '親友同步' : 'SkyWorker 組員',
                      backgroundColor: sky.accentSoft,
                      foregroundColor: sky.accentBrand,
                      icon: controller.isFamilyMode
                          ? Icons.favorite_rounded
                          : Icons.flight_takeoff_rounded,
                    ),
                    const SizedBox(height: 10),
                    _buildProfileIdentity(theme, sky),
                    const SizedBox(height: 6),
                    if (!controller.isFamilyMode)
                      InkWell(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: controller.ownerShareCode),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '已複製專屬邀請碼：${controller.ownerShareCode}',
                              ),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '邀請碼 ',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: sky.mutedText,
                              ),
                            ),
                            Text(
                              controller.ownerShareCode,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: sky.accentBrand,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.copy_rounded,
                              size: 13.5,
                              color: sky.accentBrand,
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        '支援自動與手動同步',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: sky.mutedText,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Grouped Boutique Menu Card
              SkySurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _SettingsMenuRow(
                      icon: Icons.document_scanner_outlined,
                      title: '匯入當月班表',
                      subtitle: '掃描截圖、自動配對去回程',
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
                    const Divider(indent: 58, endIndent: 16),
                    _SettingsMenuRow(
                      icon: Icons.flight_class_outlined,
                      title: '代碼資料庫',
                      subtitle: '共 ${controller.flightCodes.length} 筆航班與勤務代碼',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                CodeDatabaseScreen(controller: controller),
                          ),
                        );
                      },
                    ),
                    const Divider(indent: 58, endIndent: 16),
                    _SettingsMenuRow(
                      icon: Icons.palette_outlined,
                      title: '介面風格',
                      subtitle: controller.themeStyle.displayName,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final s in AppThemeStyle.values)
                            Container(
                              width: 11,
                              height: 11,
                              margin: const EdgeInsets.only(right: 4),
                              decoration: BoxDecoration(
                                color: s.previewAccent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: controller.themeStyle == s
                                      ? theme.colorScheme.primary
                                      : Colors.transparent,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: sky.mutedText,
                            size: 20,
                          ),
                        ],
                      ),
                      onTap: () => _openThemePicker(context),
                    ),
                    const Divider(indent: 58, endIndent: 16),
                    _SettingsMenuRow(
                      icon: controller.isFamilyMode
                          ? Icons.favorite_outline_rounded
                          : Icons.flight_takeoff_rounded,
                      title: '使用模式',
                      subtitle: controller.isFamilyMode
                          ? '親友模式 · 開啟自動同步'
                          : controller.isEmailVerified
                              ? '組員模式 · ${controller.ownerEmail}'
                              : '組員模式 · 匿名使用（可綁定 Email）',
                      onTap: () => _openModeSwitchSheet(context),
                    ),
                    const Divider(indent: 58, endIndent: 16),
                    _SettingsMenuRow(
                      icon: Icons.people_outline_rounded,
                      title: '共享行事曆',
                      subtitle: controller.isFamilyMode
                          ? controller.subscriptions.isEmpty
                              ? '輸入組員邀請碼（SKY-XXXXXX）'
                              : '已訂閱 ${controller.subscriptions.length} 位組員'
                          : controller.subscriptions.isEmpty
                              ? '邀請碼 ${controller.ownerShareCode}'
                              : '已訂閱 ${controller.subscriptions.length} 位 · ${controller.ownerShareCode}',
                      onTap: () => _openShareSheet(context),
                    ),
                    if (!controller.isFamilyMode) ...[
                      const Divider(indent: 58, endIndent: 16),
                      _SettingsMenuRow(
                        icon: Icons.auto_awesome_outlined,
                        title: '連接 AI (API KEY)',
                        subtitle: controller.geminiApiKey.isEmpty
                            ? '設定 Gemini API Key 啟用 AI 分析'
                            : '已加密儲存 Gemini API Key',
                        onTap: () => _openAiSettingsSheet(context),
                      ),
                    ],
                    const Divider(indent: 58, endIndent: 16),
                    _SettingsMenuRow(
                      icon: Icons.info_outline_rounded,
                      title: '關於',
                      subtitle:
                          'v1.7.0 · 代碼庫 ${LocalDatabase.bundledCodesVersion}',
                      onTap: () => _openAboutDialog(context, theme),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProfileIdentity(ThemeData theme, SkyThemeExtension sky) {
    if (controller.isFamilyMode) {
      return Text(
        '已訂閱 ${controller.subscriptions.length} 位組員',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      );
    }
    if (!controller.isEmailVerified) {
      return Text(
        '匿名使用中',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      );
    }

    final email = controller.ownerEmail.trim();
    final atIndex = email.indexOf('@');
    if (atIndex <= 0 || atIndex >= email.length - 1) {
      return Text(
        email,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      );
    }

    final localPart = email.substring(0, atIndex);
    final domainPart = email.substring(atIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              localPart,
              maxLines: 1,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 1),
        Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              domainPart,
              maxLines: 1,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: sky.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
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
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        controller.isEmailVerified
                            ? '已綁定 ${controller.ownerEmail}'
                            : '管理與上傳班表（建議綁定 Email）',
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
                                icon: const Icon(Icons.logout, size: 15),
                                label: const Text('登出'),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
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
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: const Text(
                        '免登入訂閱組員班表，開啟 App 自動同步，亦可手動更新',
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
                      label: const Text('立即綁定 Email'),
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
        title: const Text('登出 Email 帳號'),
        content: Text(
          '確定要登出「${controller.ownerEmail}」嗎？\n\n本機行程資料會保留，登出後可登入其他 Email 或改用匿名／親友模式。',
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
    String? authError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            final theme = Theme.of(sheetContext);

            Future<void> submit() async {
              FocusScope.of(sheetContext).unfocus();
              final email = emailCtrl.text.trim();
              final password = passwordCtrl.text;
              if (email.isEmpty || !email.contains('@')) {
                setModalState(() => authError = '請輸入正確的 Email 信箱');
                return;
              }
              if (password.length < 6) {
                setModalState(() => authError = '密碼長度至少需 6 個字元');
                return;
              }

              setModalState(() {
                isBusy = true;
                authError = null;
              });
              try {
                final profile = await controller.bindOrSignInCrewEmail(
                  email: email,
                  password: password,
                  isRegistering: isRegisterMode,
                );
                if (!sheetContext.mounted) return;
                Navigator.of(sheetContext).pop();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      profile.restoredFromCloud
                          ? '已還原邀請碼 ${profile.inviteCode} 與 ${profile.events.length} 筆班表'
                          : 'Email 綁定成功！邀請碼：${profile.inviteCode}',
                    ),
                  ),
                );
              } catch (e) {
                if (!sheetContext.mounted) return;
                final readable = CloudSyncService.formatAuthError(
                  e,
                  isRegistering: isRegisterMode,
                );
                setModalState(() => authError = readable);
              } finally {
                if (sheetContext.mounted) {
                  setModalState(() => isBusy = false);
                }
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.viewInsetsOf(sheetContext).bottom +
                    MediaQuery.paddingOf(sheetContext).bottom +
                    24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '綁定 Email 帳號',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '綁定 Email 後，換機或重裝 App 只需登入即可還原專屬邀請碼（SKY-XXXXXX）與雲端班表。',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment<bool>(
                            value: true,
                            label: Text('註冊新帳號'),
                          ),
                          ButtonSegment<bool>(
                            value: false,
                            label: Text('登入還原'),
                          ),
                        ],
                        selected: {isRegisterMode},
                        onSelectionChanged: isBusy
                            ? null
                            : (selection) => setModalState(() {
                                  isRegisterMode = selection.first;
                                  authError = null;
                                }),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      enabled: !isBusy,
                      onChanged: (_) {
                        if (authError != null) {
                          setModalState(() => authError = null);
                        }
                      },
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
                      onChanged: (_) {
                        if (authError != null) {
                          setModalState(() => authError = null);
                        }
                      },
                      onSubmitted: (_) => isBusy ? null : submit(),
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
                    if (authError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                theme.colorScheme.error.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 18,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                authError!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: isBusy ? null : submit,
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
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                  ],
                ),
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
                    Text(
                      '共享行事曆',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '分享專屬邀請碼（SKY-XXXXXX）後，親友免登入輸入一次即可於開啟 App 時自動同步，並可隨時手動更新。',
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
                                title: const Text('編輯後自動同步'),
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
                                    isPullingOwner ? '同步中...' : '從雲端下載',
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
                          isSyncingSubs ? '同步中...' : '手動同步',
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
                    Text(
                      '連接 Gemini AI',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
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
                                  const SnackBar(
                                      content: Text('已清除 Gemini API Key')),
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
              child: Text('SkyWorker'),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('SkyWorker · v1.7.0'),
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
                applicationName: 'SkyWorker',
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

class _SettingsMenuRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _SettingsMenuRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: sky.accentSoft,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: sky.accentBrand, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: sky.mutedText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                Icon(
                  Icons.chevron_right_rounded,
                  color: sky.mutedText,
                  size: 20,
                ),
          ],
        ),
      ),
    );
  }
}
