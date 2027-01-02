import 'dart:convert';

import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../core/theme/app_tokens.dart';
import '../features/identity/domain/identity_repository_contract.dart';

class PasswordRecoveryScreen extends StatefulWidget {
  final IdentityRepositoryContract repository;
  final String initialEmail;

  const PasswordRecoveryScreen({
    super.key,
    required this.repository,
    this.initialEmail = '',
  });

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();

  bool _codeRequested = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.initialEmail;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    if (_busy) return;
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Geçerli bir e-posta adresi gir.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.repository.requestPasswordRecovery(email: email);
      if (!mounted) return;
      setState(() => _codeRequested = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Adres kayıtlıysa doğrulama kodu e-postana gönderildi.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('ApiException: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _completeRecovery() async {
    if (_busy) return;
    final code = _codeController.text.trim();
    final password = _passwordController.text;
    if (!RegExp(r'^\d{8}$').hasMatch(code)) {
      setState(() => _error = 'E-postana gelen 8 haneli kodu gir.');
      return;
    }
    if (password.runes.length < 8 || utf8.encode(password).length > 72) {
      setState(() => _error = 'Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.');
      return;
    }
    if (password != _confirmationController.text) {
      setState(() => _error = 'Yeni şifreler eşleşmiyor.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.repository.completePasswordRecovery(
        email: _emailController.text.trim(),
        code: code,
        newPassword: password,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Şifren yenilendi. Yeni şifrenle giriş yapabilirsin.')),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('ApiException: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      showBottomNavigation: false,
      backgroundColor: BenTokens.night,
      appBar: BENAppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: BenTokens.white,
        elevation: 0,
        title: const Text('Şifre yenileme', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: BenTokens.cyan.withValues(alpha: .13),
                  shape: BoxShape.circle,
                  border: Border.all(color: BenTokens.cyan.withValues(alpha: .35)),
                ),
                child: const Icon(Icons.lock_reset_rounded, color: BenTokens.cyan, size: 32),
              ),
              const SizedBox(height: 20),
              const Text(
                'Hesabına yeniden eriş',
                style: TextStyle(color: BenTokens.white, fontSize: 25, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(
                _codeRequested
                    ? 'E-posta adresine gelen 8 haneli kodu ve yeni şifreni gir.'
                    : 'Kayıtlı e-posta adresine tek kullanımlık bir doğrulama kodu gönderelim.',
                style: const TextStyle(color: BenTokens.muted, height: 1.5),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _emailController,
                enabled: !_codeRequested && !_busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'E-posta adresi',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
              ),
              if (_codeRequested) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _codeController,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '8 haneli doğrulama kodu',
                    prefixIcon: Icon(Icons.password_rounded),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passwordController,
                  enabled: !_busy,
                  obscureText: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Yeni şifre',
                    prefixIcon: Icon(Icons.lock_outline_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _confirmationController,
                  enabled: !_busy,
                  obscureText: true,
                  onSubmitted: (_) => _completeRecovery(),
                  decoration: const InputDecoration(
                    labelText: 'Yeni şifreyi tekrar gir',
                    prefixIcon: Icon(Icons.lock_reset_rounded),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BenTokens.danger.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(BenTokens.radiusMd),
                    border: Border.all(color: BenTokens.danger.withValues(alpha: .28)),
                  ),
                  child: Text(_error!, style: const TextStyle(color: BenTokens.redBright)),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton.icon(
                  onPressed: _busy ? null : (_codeRequested ? _completeRecovery : _requestCode),
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(_codeRequested ? Icons.check_circle_outline_rounded : Icons.send_rounded),
                  label: Text(
                    _busy ? 'İşleniyor...' : (_codeRequested ? 'Şifreyi yenile' : 'Doğrulama kodu gönder'),
                  ),
                ),
              ),
              if (_codeRequested) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            _codeController.clear();
                            setState(() { _codeRequested = false; _error = null; });
                          },
                    child: const Text('E-posta adresini değiştir'),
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
