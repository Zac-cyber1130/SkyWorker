import 'package:material_ui/material_ui.dart';

import '../services/cloud_sync_service.dart';
import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sky/sky_widgets.dart';

class OnboardingScreen extends StatefulWidget {
  final RosterController controller;

  const OnboardingScreen({
    super.key,
    required this.controller,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _inCrewSetupStep = false;
  bool _isRegisterMode = true;
  bool _isBusy = false;
  bool _obscurePassword = true;
  String? _authError;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectFamilyMode() async {
    setState(() => _isBusy = true);
    try {
      await widget.controller.enterFamilyMode();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _startCrewAnonymously() async {
    setState(() {
      _isBusy = true;
      _authError = null;
    });
    try {
      await widget.controller.enterCrewModeAnonymously();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _submitEmailAuth() async {
    FocusScope.of(context).unfocus();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _authError = '請輸入正確的 Email 信箱');
      return;
    }
    if (password.length < 6) {
      setState(() => _authError = '密碼長度至少需 6 個字元');
      return;
    }

    setState(() {
      _isBusy = true;
      _authError = null;
    });
    try {
      final profile = await widget.controller.bindOrSignInCrewEmail(
        email: email,
        password: password,
        isRegistering: _isRegisterMode,
      );
      if (!mounted) return;
      final msg = profile.restoredFromCloud
          ? '歡迎回來！已還原邀請碼 ${profile.inviteCode} 與 ${profile.events.length} 筆班表'
          : 'Email 綁定成功！專屬邀請碼：${profile.inviteCode}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      final readable = CloudSyncService.formatAuthError(
        e,
        isRegistering: _isRegisterMode,
      );
      setState(() => _authError = readable);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(readable),
        ),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    return Scaffold(
      backgroundColor: sky.canvasBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _inCrewSetupStep
                  ? _buildCrewSetupStep(theme, sky)
                  : _buildModeChoiceStep(theme, sky),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeChoiceStep(ThemeData theme, SkyThemeExtension sky) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: sky.surfaceCard,
              shape: BoxShape.circle,
              border: Border.all(color: sky.borderSubtle),
              boxShadow: sky.cardShadow,
            ),
            child: SkyMascotSticker.random(seed: 91, size: 84),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'SkyWorker',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '選擇使用模式（日後可於設定頁切換）',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: sky.mutedText,
          ),
        ),
        const SizedBox(height: 26),
        _ModeCard(
          icon: Icons.flight_takeoff_rounded,
          title: '組員模式',
          subtitle: '掃描匯入個人班表，可匿名快速開始，或綁定 Email 保留專屬邀請碼。',
          badge: '班表上傳',
          enabled: !_isBusy,
          onTap: () => setState(() {
            _inCrewSetupStep = true;
            _authError = null;
          }),
        ),
        const SizedBox(height: 14),
        _ModeCard(
          icon: Icons.favorite_outline_rounded,
          title: '親友模式',
          subtitle: '免註冊、免登入！輸入組員邀請碼，開啟 App 自動同步最新班表。',
          badge: '免登入訂閱',
          enabled: !_isBusy,
          onTap: _selectFamilyMode,
        ),
      ],
    );
  }

  Widget _buildCrewSetupStep(ThemeData theme, SkyThemeExtension sky) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _isBusy
                ? null
                : () => setState(() {
                      _inCrewSetupStep = false;
                      _authError = null;
                    }),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('返回'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '組員身分設定',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SkyMascotSticker.random(seed: 103, size: 58),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '可匿名快速開始，或綁定 Email 以便換機還原邀請碼（SKY-XXXXXX）與雲端班表。',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: sky.mutedText,
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _isBusy ? null : _startCrewAnonymously,
          icon: Icon(Icons.flight_takeoff_rounded, color: sky.accentSoft),
          label: const Text('匿名快速開始'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '或使用 Email',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: sky.mutedText,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 14),
        SkySurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<bool>(
                    value: true,
                    label: Text('註冊 Email'),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    label: Text('登入帳號'),
                  ),
                ],
                selected: {_isRegisterMode},
                onSelectionChanged: _isBusy
                    ? null
                    : (selection) {
                        setState(() {
                          _isRegisterMode = selection.first;
                          _authError = null;
                        });
                      },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                enabled: !_isBusy,
                onChanged: (_) {
                  if (_authError != null) setState(() => _authError = null);
                },
                decoration: const InputDecoration(
                  labelText: 'Email 信箱',
                  hintText: 'pilot@example.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                enabled: !_isBusy,
                onChanged: (_) {
                  if (_authError != null) setState(() => _authError = null);
                },
                onSubmitted: (_) => _isBusy ? null : _submitEmailAuth(),
                decoration: InputDecoration(
                  labelText: '密碼（至少 6 碼）',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              if (_authError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.error.withValues(alpha: 0.45),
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
                          _authError!,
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
              OutlinedButton.icon(
                onPressed: _isBusy ? null : _submitEmailAuth,
                icon: _isBusy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: sky.accentBrand,
                        ),
                      )
                    : Icon(
                        _isRegisterMode
                            ? Icons.verified_user_outlined
                            : Icons.restore_rounded,
                        color: sky.accentBrand,
                      ),
                label: Text(_isRegisterMode ? '註冊並綁定 Email' : '登入還原邀請碼'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '匿名登入後仍可隨時於「設定 → 使用模式」補綁定或登出。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: sky.mutedText,
          ),
        ),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final bool enabled;
  final VoidCallback onTap;

  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sky = context.sky;
    return SkySurfaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: sky.accentSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  size: 24,
                  color: sky.accentBrand,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SkyStatusPill(
                          label: badge,
                          backgroundColor: sky.accentSoft,
                          foregroundColor: sky.accentBrand,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: sky.mutedText,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: sky.mutedText),
            ],
          ),
        ),
      ),
    );
  }
}
