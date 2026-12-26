import 'package:material_ui/material_ui.dart';

import '../services/web_access_gate.dart';
import '../theme/app_theme.dart';
import '../widgets/sky/sky_widgets.dart';

/// Style 3 Boutique Aviation first-visit passcode gate shown on Web builds
/// when `WEB_ACCESS_HASH` is configured.
class WebAccessGateScreen extends StatefulWidget {
  final Future<void> Function() onUnlocked;
  final String? expectedHashOverride;

  const WebAccessGateScreen({
    super.key,
    required this.onUnlocked,
    this.expectedHashOverride,
  });

  @override
  State<WebAccessGateScreen> createState() => _WebAccessGateScreenState();
}

class _WebAccessGateScreenState extends State<WebAccessGateScreen> {
  final _passcodeCtrl = TextEditingController();
  bool _obscureText = true;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void dispose() {
    _passcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final input = _passcodeCtrl.text.trim();
    if (input.isEmpty) {
      setState(() => _errorText = '請輸入存取密碼');
      return;
    }

    final ok = WebAccessGate.verifyPasscode(
      input,
      expectedHash: widget.expectedHashOverride,
    );
    if (!ok) {
      setState(() => _errorText = '密碼不正確，請確認後再試一次');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    try {
      await widget.onUnlocked();
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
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
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SkyMascotSticker.random(
                    seed: 42,
                    size: 102,
                    pool: const [
                      SkyMascotRole.captain,
                      SkyMascotRole.cabinCrew,
                      SkyMascotRole.peekingHi,
                      SkyMascotRole.playfulWink,
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'SkyWorker',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Web 版專屬入口・初次使用請輸入通行密碼',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: sky.mutedText,
                    ),
                  ),
                  const SizedBox(height: 22),
                  SkySurfaceCard(
                    showTopAccent: true,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: sky.accentSoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.lock_outline_rounded,
                                size: 20,
                                color: sky.accentBrand,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '登機前驗證',
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  Text(
                                    '驗證成功後，此瀏覽器之後免再次輸入',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: sky.mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          key: const Key('web_access_passcode_field'),
                          controller: _passcodeCtrl,
                          obscureText: _obscureText,
                          enabled: !_isSubmitting,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) {
                            if (_errorText != null) {
                              setState(() => _errorText = null);
                            }
                          },
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: '通行密碼',
                            hintText: '請輸入管理員提供的密碼',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              tooltip: _obscureText ? '顯示密碼' : '隱藏密碼',
                              icon: Icon(
                                _obscureText
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () {
                                setState(() => _obscureText = !_obscureText);
                              },
                            ),
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.errorContainer
                                  .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 18,
                                  color: theme.colorScheme.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorText!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          key: const Key('web_access_submit_button'),
                          onPressed: _isSubmitting ? null : _submit,
                          icon: _isSubmitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.flight_takeoff_rounded),
                          label: Text(_isSubmitting ? '驗證中...' : '進入 SkyWorker'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
