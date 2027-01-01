import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_state_panel.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import 'admin_moderation_screen.dart';
import 'legal_information_screen.dart';

class TrustSafetyScreen extends StatefulWidget {
  final TrustRepositoryContract repository;
  final ConnectRepositoryContract connectRepository;

  const TrustSafetyScreen({
    super.key,
    required this.repository,
    required this.connectRepository,
  });

  @override
  State<TrustSafetyScreen> createState() => _TrustSafetyScreenState();
}

class _TrustSafetyScreenState extends State<TrustSafetyScreen> {
  late final TrustRepositoryContract _repository;
  List<Map<String, dynamic>> _blocked = [];
  bool _isAdmin = false;
  bool _searchable = true;
  bool _privacyReady = false;
  bool _savingSearchable = false;
  String? _privacyError;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repository.listBlockedUsers();
      final isAdmin = await _repository.isCurrentUserAdmin();
      Map<String, dynamic>? privacy;
      String? privacyError;
      try {
        privacy = await _repository.getPrivacySettings();
      } catch (error) {
        privacyError = error.toString();
      }
      if (!mounted) return;
      setState(() {
        _blocked = rows;
        _isAdmin = isAdmin;
        if (privacy != null) {
          _searchable = privacy['searchable'] == true;
          _privacyReady = true;
          _privacyError = null;
        } else {
          _privacyReady = false;
          _privacyError = privacyError;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _updateSearchable(bool searchable) async {
    if (!_privacyReady || _savingSearchable || searchable == _searchable) return;
    final previous = _searchable;
    setState(() {
      _searchable = searchable;
      _savingSearchable = true;
    });
    try {
      await _repository.updatePrivacySettings(searchable: searchable);
    } catch (error) {
      if (!mounted) return;
      setState(() => _searchable = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gizlilik tercihi kaydedilemedi: $error')),
      );
    } finally {
      if (mounted) setState(() => _savingSearchable = false);
    }
  }

  Future<void> _unblock(Map<String, dynamic> user) async {
    final id = int.tryParse('${user['id']}') ?? 0;
    if (id <= 0) return;
    try {
      await _repository.unblockUser(id);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Engel kaldırılamadı: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(title: const Text('Güvenlik ve gizlilik')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
          const Text(
            'Gizlilik tercihlerin',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Card(
            child: SwitchListTile.adaptive(
              value: _searchable,
              onChanged: !_privacyReady || _savingSearchable
                  ? null
                  : _updateSearchable,
              title: const Text(
                'Aramada görün',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: Text(
                _privacyError != null
                    ? 'Tercih yüklenemedi. Yeniden yüklemek için ekranı yenile.'
                    : _searchable
                        ? 'Diğer kullanıcılar BEN aramasında profilini bulabilir.'
                        : 'Profilin kullanıcı arama sonuçlarında gösterilmez.',
              ),
              secondary: _savingSearchable
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.manage_search_rounded),
            ),
          ),
          const SizedBox(height: 18),
          const Text('Engellediğin kişiler',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          else if (_error != null)
            BenStatePanel(
              icon: Icons.shield_outlined,
              title: 'Engellenen kişiler yüklenemedi.',
              message: _error!,
              actionLabel: 'Tekrar dene',
              onAction: _load,
              isError: true,
              compact: true,
            )
          else if (_blocked.isEmpty)
            const BenStatePanel(
              icon: Icons.shield_outlined,
              title: 'Henüz engellediğin biri yok.',
              message: 'Engellediğin hesaplar bu alanda listelenir.',
              compact: true,
            )
          else
            ..._blocked.map((user) {
              final username = '${user['username'] ?? 'BEN kullanıcısı'}';
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(username.isEmpty ? '?' : username[0].toUpperCase()),
                  ),
                  title: Text('@$username'),
                  trailing: TextButton(
                    onPressed: () => _unblock(user),
                    child: const Text('Engeli kaldır'),
                  ),
                ),
              );
            }),
          if (_isAdmin) ...[
            const SizedBox(height: 20),
            Card(
              child: ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Şikâyet yönetimi',
                    style: TextStyle(fontWeight: FontWeight.w900)),
                subtitle: const Text('Kullanıcı bildirimlerini incele ve sonuçlandır'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AdminModerationScreen(
                      trustRepository: widget.repository,
                      connectRepository: widget.connectRepository,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 28),
          const Text('BEN topluluk kuralları',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          const _PolicyCard(
            title: 'Saygılı iletişim',
            body: 'Taciz, tehdit, zorbalık, nefret söylemi ve hedef gösterme yasaktır.',
          ),
          const _PolicyCard(
            title: 'Güvenli içerik',
            body: 'Şiddeti teşvik eden, cinsel istismar içeren, kendine veya başkasına zarar vermeyi özendiren içerikler paylaşılmaz.',
          ),
          const _PolicyCard(
            title: 'Haklar ve mahremiyet',
            body: 'Yalnızca paylaşma hakkına sahip olduğun içerikleri yükle. Başkalarının özel bilgilerini ve konumunu izinsiz paylaşma.',
          ),
          const _PolicyCard(
            title: 'Şikâyet ve yaptırım',
            body: 'Uygunsuz kullanıcı veya anıları şikâyet edebilirsin. Şikâyetler incelenir; kuralları ihlal eden içerikler kaldırılabilir ve hesaplar kısıtlanabilir.',
          ),
          const SizedBox(height: 26),
          const Text(
            'YASAL BİLGİLER',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text(
                'Gizlilik politikası',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Hangi verilerin işlendiğini ve hesap silmeyi öğren'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const LegalInformationScreen(
                    document: LegalDocument.privacy,
                  ),
                ),
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text(
                'Kullanım koşulları',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('BEN topluluk ve kullanım şartları'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const LegalInformationScreen(
                    document: LegalDocument.terms,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Bu ekrandaki yasal belgeler taslaktır. Resmî politika olarak yayımlanmadan önce işletmeci bilgileri, gerçek hizmet sağlayıcıları ve veri saklama süreleri tamamlanmalıdır.',
            style: TextStyle(fontSize: 12, height: 1.45),
          ),
          ],
        ),
      ),
    );
  }
}

class _PolicyCard extends StatelessWidget {
  final String title;
  final String body;
  const _PolicyCard({required this.title, required this.body});

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              Text(body, style: const TextStyle(height: 1.4)),
            ],
          ),
        ),
      );
}
