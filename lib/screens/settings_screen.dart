import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/identity/domain/identity_repository_contract.dart';
import 'trust_safety_screen.dart';

class SettingsScreen extends StatelessWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final TrustRepositoryContract trustRepository;
  final ConnectRepositoryContract connectRepository;
  final IdentityRepositoryContract identityRepository;

  const SettingsScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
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
              if (newPassword.length < 8 || newPassword.length > 72) {
                setDialogState(() => errorMessage = 'Yeni şifre 8-72 karakter olmalı.');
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

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Ayarlar',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Text(
            'Görünüm',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .55),
            ),
          ),
          const SizedBox(height: 10),
          _ThemeChoice(
            icon: Icons.wb_sunny_outlined,
            title: 'Açık tema',
            subtitle: 'BEN\'i açık ve ferah görünümde kullan',
            selected: themeMode == ThemeMode.light,
            onTap: () { onThemeChanged(ThemeMode.light); Navigator.pop(context); },
          ),
          _ThemeChoice(
            icon: Icons.dark_mode_outlined,
            title: 'Koyu tema',
            subtitle: 'BEN\'i gece görünümünde kullan',
            selected: themeMode == ThemeMode.dark,
            onTap: () { onThemeChanged(ThemeMode.dark); Navigator.pop(context); },
          ),
          _ThemeChoice(
            icon: Icons.settings_suggest_outlined,
            title: 'Sistem',
            subtitle: 'Telefonun tema ayarını kullan',
            selected: themeMode == ThemeMode.system,
            onTap: () { onThemeChanged(ThemeMode.system); Navigator.pop(context); },
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: dark
                  ? BenTokens.panel
                  : const Color(0xFFFFF6C9),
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
                    color: Color(0xFFFFD200),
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
            subtitle: 'Sarı • Lacivert • Beyaz',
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

class _ThemeChoice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: selected
                    ? const Color(0xFFFFD200)
                    : Theme.of(context).dividerColor.withValues(alpha: .28),
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 45,
                  height: 45,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFFFD200)
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: BenTokens.ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .55),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 25,
                  height: 25,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFFFD200)
                          : (dark ? Colors.white38 : Colors.black26),
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? Center(
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFD200),
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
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
      trailing: const Icon(Icons.chevron_right_rounded),
    );
  }
}
