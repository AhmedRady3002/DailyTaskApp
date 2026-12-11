import 'package:flutter/material.dart';

import 'task_controller.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.controller});

  final TaskController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  String? _localError;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _clearLocalError() {
    if (_localError != null) {
      setState(() => _localError = null);
    }
  }

  InputDecoration _fieldDecoration({
    required String labelText,
    required IconData prefixIcon,
    String? hintText,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      prefixIcon: Icon(prefixIcon),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }

  void _switchMode(bool registerMode) {
    if (_isRegisterMode == registerMode) return;
    widget.controller.clearAuthError();
    setState(() {
      _isRegisterMode = registerMode;
      _localError = null;
    });
  }

  Future<void> _submit() async {
    final s = widget.controller.strings;
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    widget.controller.clearAuthError();
    if (username.length < 3 ||
        username.length > 32 ||
        RegExp(r'\s').hasMatch(username)) {
      setState(() => _localError = s.usernameValidationError);
      return;
    }
    if (password.length < 6 || password.length > 128) {
      setState(() => _localError = s.passwordValidationError);
      return;
    }
    if (_isRegisterMode && password != _confirmController.text) {
      setState(() => _localError = s.passwordMismatchError);
      return;
    }

    setState(() => _localError = null);

    if (_isRegisterMode) {
      await widget.controller.register(username: username, password: password);
    } else {
      await widget.controller.login(username: username, password: password);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final s = widget.controller.strings;
        final scheme = Theme.of(context).colorScheme;
        final isBusy = widget.controller.isAuthBusy;
        final errorText = _localError ?? widget.controller.authErrorMessage;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.appTitle),
            actions: [
              TextButton.icon(
                onPressed: isBusy
                    ? null
                    : () {
                        final nextLocale = s.isArabic ? 'en' : 'ar';
                        widget.controller.updateSettings(
                          widget.controller.settings.copyWith(
                            localeCode: nextLocale,
                          ),
                        );
                      },
                icon: const Icon(Icons.language_outlined, size: 18),
                label: Text(s.isArabic ? s.englishLabel : s.arabicLabel),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Card(
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            Icons.lock_person_rounded,
                            size: 44,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.accountTitle,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.authSubtitle,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 20),
                          SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(s.loginTab),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(s.registerTab),
                              ),
                            ],
                            selected: {_isRegisterMode},
                            onSelectionChanged: isBusy
                                ? null
                                : (sel) => _switchMode(sel.first),
                          ),
                          const SizedBox(height: 18),
                          TextField(
                            controller: _usernameController,
                            enabled: !isBusy,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: _fieldDecoration(
                              labelText: s.usernameLabel,
                              hintText: s.usernameHint,
                              prefixIcon: Icons.person_outline,
                            ),
                            onChanged: (_) => _clearLocalError(),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _passwordController,
                            enabled: !isBusy,
                            obscureText: _obscurePassword,
                            textInputAction: _isRegisterMode
                                ? TextInputAction.next
                                : TextInputAction.done,
                            onSubmitted: (_) {
                              if (!_isRegisterMode) {
                                _submit();
                              }
                            },
                            decoration: _fieldDecoration(
                              labelText: s.passwordLabel,
                              prefixIcon: Icons.lock_outline,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () {
                                  setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  );
                                },
                              ),
                            ),
                            onChanged: (_) => _clearLocalError(),
                          ),
                          if (_isRegisterMode) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _confirmController,
                              enabled: !isBusy,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submit(),
                              decoration: _fieldDecoration(
                                labelText: s.confirmPasswordLabel,
                                prefixIcon: Icons.verified_user_outlined,
                              ),
                              onChanged: (_) => _clearLocalError(),
                            ),
                          ],
                          if (errorText != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                errorText,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: scheme.onErrorContainer),
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: isBusy ? null : _submit,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: isBusy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      _isRegisterMode
                                          ? s.registerButton
                                          : s.loginButton,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
