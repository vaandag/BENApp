import 'dart:convert';

import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/identity/domain/identity_repository_contract.dart';
import 'trust_safety_screen.dart';

class SettingsScreen extends StatelessWidget {
  final TrustRepositoryContract trustRepository;
  final ConnectRepositoryContract connectRepository;
  final IdentityRepositoryContract identityRepository;

  const SettingsScreen({
    super.key,
    required this.trustRepository,
    required this.connectRepository,
    required this.identityRepository,
  });

  Future<void> _showPasswordChangeDialog(BuildContext context) async {
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    var saving = false;
    String? errorMessage;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> submit() async {
              if (saving) return;
              final currentPassword = currentController.text;
              final newPassword = newController.text;
              final confirmation = confirmController.text;
              if (currentPassword.isEmpty) {
                setDialogState(() => errorMessage = 'Mevcut şifreni gir.');
                return;
              }
              if (newPassword.runes.length < 8 || utf8.encode(newPassword).length > 72) {
                setDialogState(() => errorMessage = 'Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.');
                return;
              }
              if (newPassword != confirmation) {
                setDialogState(() => errorMessage = 'Yeni şifreler eşleşmiyor.');
                return;
              }
              setDialogState(() {
                saving = true;
                errorMessage = null;
              });
              try {
                await identityRepository.changePassword(
                  currentPassword: currentPassword,
                  newPassword: newPassword,
                );
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Şifren değiştirildi. Diğer cihazlardaki oturumların kapatıldı.'),
                    ),
                  );
                }
              } catch (error) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  saving = false;
                  errorMessage = error.toString().replaceFirst('ApiException: ', '');
                });
              }
            }

            return AlertDialog(
              title: const Text('Şifreyi değiştir'),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 360,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: currentController,
                        obscureText: true,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Mevcut şifre',
                          prefixIcon: Icon(Icons.lock_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: newController,
                        obscureText: true,
                        enabled: !saving,
                        maxLength: 72,
                        decoration: const InputDecoration(
                          labelText: 'Yeni şifre',
                          helperText: 'En az 8 karakter',
                          prefixIcon: Icon(Icons.password_rounded),
                        ),
                      ),
                      TextField(
                        controller: confirmController,
                        obscureText: true,
                        enabled: !saving,
                        maxLength: 72,
                        onSubmitted: (_) => submit(),
                        decoration: const InputDecoration(
                          labelText: 'Yeni şifre tekrar',
                          prefixIcon: Icon(Icons.check_circle_outline_rounded),
                        ),
                      ),
                      if (errorMessage != null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            errorMessage!,
                            style: TextStyle(
                              color: Theme.of(dialogContext).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Vazgeç'),
                ),
                FilledButton(
                  onPressed: saving ? null : submit,
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Kaydet'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      currentController.dispose();
      newController.dispose();
      confirmController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return BENPageScaffold(
      appBar: BENAppBar(
        title: const Text(
          'Ayarlar',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          const Text(
            'Görünüm',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: BenTokens.muted,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: BenTokens.panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)),
            ),
            child: const Row(
              children: [
                Icon(Icons.dark_mode_rounded, color: BenTokens.cyan, size: 22),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Koyu BEN görünümü',
                        style: TextStyle(
                          color: BenTokens.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Harita, profil ve tüm ekranlarda tek tutarlı tema kullanılır.',
                        style: TextStyle(
                          color: BenTokens.muted,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.check_circle_rounded, color: BenTokens.cyan, size: 18),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: dark ? Colors.white10 : Colors.black12,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: BenTokens.cyan,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: BenTokens.ink,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'BEN tasarımı',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _SettingTile(
            icon: Icons.palette_outlined,
            title: 'BEN renkleri',
            subtitle: 'Turkuaz • Gece laciverti • Anı altını',
          ),
          _SettingTile(
            icon: Icons.verified_outlined,
            title: 'Rozetler ve seviyeler',
            subtitle: 'Profilindeki ilerleme sistemini yönet',
          ),
          _SettingTile(
            icon: Icons.map_outlined,
            title: 'Harita görünümü',
            subtitle: 'Harita stili ve konum tercihleri',
          ),
          const SizedBox(height: 14),
          _SettingTile(
            icon: Icons.password_rounded,
            title: 'Şifreyi değiştir',
            subtitle: 'Mevcut şifreni doğrula ve diğer oturumları kapat',
            onTap: () => _showPasswordChangeDialog(context),
          ),
          _SettingTile(
            icon: Icons.shield_outlined,
            title: 'Güvenlik ve gizlilik',
            subtitle: 'Engellenen kişiler ve BEN topluluk kuralları',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TrustSafetyScreen(
                  repository: trustRepository,
                  connectRepository: connectRepository,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _SettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      trailing: onTap == null
          ? const Icon(Icons.info_outline_rounded, color: BenTokens.muted, size: 18)
          : const Icon(Icons.chevron_right_rounded),
    );
  }
}
