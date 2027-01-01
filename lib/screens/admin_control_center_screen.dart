import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../features/world/domain/world_map_featured_places_repository_contract.dart';
import '../features/world/domain/world_map_events_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import '../services/auth_service.dart';
import 'admin_announcement_history_screen.dart';
import 'admin_map_ads_screen.dart';
import 'admin_world_places_screen.dart';
import 'admin_world_events_screen.dart';
import 'admin_moderation_screen.dart';
import 'admin_users_screen.dart';

/// Admin-only BEN workspace. The public five-tab navigation stays untouched;
/// this route owns a compact admin navigation while the workspace is open.
class AdminControlCenterScreen extends StatefulWidget {
  const AdminControlCenterScreen({
    super.key,
    required this.trustRepository,
    required this.connectRepository,
    this.placeSearchRepository,
    this.featuredPlacesRepository,
    this.worldEventsRepository,
    this.growthRepository,
  });

  final TrustRepositoryContract trustRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldPlaceSearchRepositoryContract? placeSearchRepository;
  final WorldMapFeaturedPlacesRepositoryContract? featuredPlacesRepository;
  final WorldMapEventsRepositoryContract? worldEventsRepository;
  final WorldDiscoveryRepositoryContract? growthRepository;

  @override
  State<AdminControlCenterScreen> createState() =>
      _AdminControlCenterScreenState();
}

class _AdminControlCenterScreenState extends State<AdminControlCenterScreen> {
  int _selectedIndex = 0;
  bool _checkingAccess = true;
  bool _isAdmin = false;
  bool _loadingOverview = false;
  String? _overviewError;
  int _activeCampaigns = 0;
  int _draftCampaigns = 0;
  int _openReports = 0;
  int _announcements = 0;
  int _activeFeaturedPlaces = 0;
  int _draftFeaturedPlaces = 0;
  int _pendingWorldEvents = 0;

  static const _sections = [
    _AdminSection('Özet', Icons.dashboard_rounded),
    _AdminSection('Kullanıcılar', Icons.people_alt_rounded),
    _AdminSection('Harita', Icons.map_rounded),
    _AdminSection('Mekânlar', Icons.add_location_alt_rounded),
    _AdminSection('Moderasyon', Icons.shield_outlined),
    _AdminSection('Duyurular', Icons.campaign_outlined),
    _AdminSection('Etkinlikler', Icons.event_available_rounded),
    _AdminSection('Ölçüm', Icons.insights_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _verifyAdmin();
  }

  Future<void> _verifyAdmin() async {
    var allowed = false;
    try {
      allowed = await widget.trustRepository.isCurrentUserAdmin();
    } catch (_) {
      allowed = false;
    }
    if (!mounted) return;
    setState(() {
      _isAdmin = allowed;
      _checkingAccess = false;
    });
    if (allowed) _loadOverview();
  }

  Future<void> _loadOverview() async {
    if (_loadingOverview) return;
    setState(() {
      _loadingOverview = true;
      _overviewError = null;
    });

    final results = await Future.wait<Object?>([
      widget.connectRepository.listAdminMapAds().then<Object?>((value) => value)
          .catchError((_) => null),
      widget.trustRepository.listReports(status: 'open').then<Object?>((value) => value)
          .catchError((_) => null),
      widget.connectRepository.listAdminAnnouncements(limit: 100).then<Object?>((value) => value)
          .catchError((_) => null),
      widget.featuredPlacesRepository
              ?.listAdminFeaturedPlaces()
              .then<Object?>((value) => value)
              .catchError((_) => null) ??
          Future<Object?>.value(null),
      widget.worldEventsRepository
              ?.listAdminWorldEvents(status: 'pending', limit: 200)
              .then<Object?>((value) => value)
              .catchError((_) => null) ??
          Future<Object?>.value(null),
    ]);

    if (!mounted) return;
    final campaigns = results[0];
    final reports = results[1];
    final announcements = results[2];
    final featuredPlaces = results[3];
    final worldEvents = results[4];
    var successCount = 0;
    if (campaigns is List<Map<String, dynamic>>) {
      _activeCampaigns = campaigns
          .where((item) => item['status'] == 'active')
          .length;
      _draftCampaigns = campaigns
          .where((item) => item['status'] == 'draft')
          .length;
      successCount++;
    }
    if (reports is List<Map<String, dynamic>>) {
      _openReports = reports.length;
      successCount++;
    }
    if (announcements is List<Map<String, dynamic>>) {
      _announcements = announcements.length;
      successCount++;
    }
    if (featuredPlaces is List<Map<String, dynamic>>) {
      _activeFeaturedPlaces =
          featuredPlaces.where((item) => item['status'] == 'active').length;
      _draftFeaturedPlaces =
          featuredPlaces.where((item) => item['status'] == 'draft').length;
      successCount++;
    }
    if (worldEvents is List<Map<String, dynamic>>) {
      _pendingWorldEvents = worldEvents.length;
      successCount++;
    }
    setState(() {
      _loadingOverview = false;
      if (successCount == 0) {
        _overviewError = 'Yönetim verileri alınamadı. Bağlantını kontrol edip yenile.';
      }
    });
  }

  void _selectSection(int index) {
    if (index < 0 || index >= _sections.length) return;
    setState(() => _selectedIndex = index);
    if (index == 0) _loadOverview();
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingAccess) {
      return const BENPageScaffold(
      showBottomNavigation: false,
        backgroundColor: BenTokens.night,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (!_isAdmin) {
      return BENPageScaffold(
      showBottomNavigation: false,
        backgroundColor: BenTokens.night,
        appBar: BENAppBar(title: const Text('Yönetim erişimi')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded,
                    color: BenTokens.gold, size: 42),
                const SizedBox(height: 14),
                const Text(
                  'Bu alan yalnızca yetkili yöneticilere açıktır.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: BenTokens.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Geri dön'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return BENPageScaffold(
      showBottomNavigation: false,
      backgroundColor: BenTokens.night,
      appBar: _selectedIndex == 0
          ? BENAppBar(
              backgroundColor: BenTokens.night,
              titleSpacing: 18,
              title: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BEN CONTROL',
                    style: TextStyle(
                      color: BenTokens.cyan,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.8,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Yönetim merkezi',
                    style: TextStyle(
                      color: BenTokens.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Yenile',
                  onPressed: _loadingOverview ? null : _loadOverview,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            )
          : null,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _overviewPage(),
          AdminUsersScreen(repository: widget.trustRepository),
          AdminMapAdsScreen(
            repository: widget.connectRepository,
            placeSearchRepository: widget.placeSearchRepository,
            showBenBottomNav: false,
          ),
          if (widget.featuredPlacesRepository != null)
            AdminWorldPlacesScreen(
              repository: widget.featuredPlacesRepository!,
              placeSearchRepository: widget.placeSearchRepository,
              showBenBottomNav: false,
            )
          else
            const _AdminWorldPlacesUnavailable(),
          AdminModerationScreen(
            trustRepository: widget.trustRepository,
            connectRepository: widget.connectRepository,
            placeSearchRepository: widget.placeSearchRepository,
            showBenBottomNav: false,
          ),
          AdminAnnouncementHistoryScreen(
            repository: widget.connectRepository,
            showBenBottomNav: false,
          ),
          if (widget.worldEventsRepository != null)
            AdminWorldEventsScreen(
              repository: widget.worldEventsRepository!,
              showBenBottomNav: false,
            )
          else
            const _AdminWorldEventsUnavailable(),
          if (widget.growthRepository != null)
            _GrowthAnalyticsScreen(repository: widget.growthRepository!)
          else
            const _AdminGrowthUnavailable(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        backgroundColor: BenTokens.panel,
        indicatorColor: BenTokens.cyan.withValues(alpha: .15),
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectSection,
        destinations: [
          for (var index = 0; index < _sections.length; index++)
            NavigationDestination(
              icon: Icon(_sections[index].icon),
              selectedIcon: Icon(
                _sections[index].icon,
                color: BenTokens.cyan,
              ),
              label: _sections[index].label,
            ),
        ],
      ),
    );
  }

  Widget _overviewPage() {
    final username = AuthService.currentUser?.username ?? 'Yönetici';
    return RefreshIndicator(
      onRefresh: _loadOverview,
      color: BenTokens.cyan,
      backgroundColor: BenTokens.panel,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [BenTokens.panel2, BenTokens.navy, BenTokens.ink],
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .22)),
              boxShadow: BenTokens.softShadow(true),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: BenTokens.cyan.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: BenTokens.cyan.withValues(alpha: .25),
                        ),
                      ),
                      child: const Icon(
                        Icons.admin_panel_settings_rounded,
                        color: BenTokens.cyan,
                        size: 26,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: BenTokens.success.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 7, color: BenTokens.success),
                          SizedBox(width: 6),
                          Text(
                            'YETKİLİ OTURUM',
                            style: TextStyle(
                              color: BenTokens.success,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: .8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'Hoş geldin, $username',
                  style: const TextStyle(
                    color: BenTokens.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'BEN dünyasının içeriklerini, kampanyalarını ve topluluk güvenliğini buradan yönet.',
                  style: TextStyle(
                    color: BenTokens.muted,
                    height: 1.45,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sistem özeti',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (_loadingOverview)
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_overviewError != null)
            _errorPanel(_overviewError!)
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.72,
              children: [
                _MetricCard(
                  label: 'Yayındaki reklam',
                  value: '$_activeCampaigns',
                  icon: Icons.campaign_rounded,
                  accent: BenTokens.cyan,
                  onTap: () => _selectSection(2),
                ),
                _MetricCard(
                  label: 'Taslak kampanya',
                  value: '$_draftCampaigns',
                  icon: Icons.edit_note_rounded,
                  accent: BenTokens.gold,
                  onTap: () => _selectSection(2),
                ),
                _MetricCard(
                  label: 'Açık şikâyet',
                  value: '$_openReports',
                  icon: Icons.shield_outlined,
                  accent: BenTokens.redBright,
                  onTap: () => _selectSection(4),
                ),
                _MetricCard(
                  label: 'Duyuru geçmişi',
                  value: '$_announcements',
                  icon: Icons.campaign_outlined,
                  accent: BenTokens.violet,
                  onTap: () => _selectSection(5),
                ),
                _MetricCard(
                  label: 'Yayındaki BEN World noktası',
                  value: '$_activeFeaturedPlaces',
                  icon: Icons.add_location_alt_rounded,
                  accent: BenTokens.cyan,
                  onTap: () => _selectSection(3),
                ),
                _MetricCard(
                  label: 'Taslak BEN World noktası',
                  value: '$_draftFeaturedPlaces',
                  icon: Icons.push_pin_outlined,
                  accent: BenTokens.gold,
                  onTap: () => _selectSection(3),
                ),
                _MetricCard(
                  label: 'Bekleyen etkinlik önerisi',
                  value: '$_pendingWorldEvents',
                  icon: Icons.event_available_rounded,
                  accent: BenTokens.gold,
                  onTap: () => _selectSection(6),
                ),
              ],
            ),
          const SizedBox(height: 22),
          const Text(
            'Yönetim alanları',
            style: TextStyle(
              color: BenTokens.white,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          _ActionTile(
            icon: Icons.people_alt_rounded,
            color: BenTokens.violet,
            title: 'Kullanıcı dizini',
            subtitle: 'Kullanıcı adından hesap ara ve temel hesap kimliğini görüntüle.',
            onTap: () => _selectSection(1),
          ),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.map_rounded,
            color: BenTokens.cyan,
            title: 'Harita ve reklam yönetimi',
            subtitle: 'Kampanya oluştur, yayınla, duraklat ve konumlarını kontrol et.',
            onTap: () => _selectSection(2),
          ),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.add_location_alt_rounded,
            color: BenTokens.gold,
            title: 'BEN World mekânları',
            subtitle: 'Öne çıkan mekânlar, kamusal noktalar ve editoryal keşif işaretleri ekle.',
            onTap: () => _selectSection(3),
          ),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.event_available_rounded,
            color: BenTokens.cyan,
            title: 'BEN WORLD etkinlikleri',
            subtitle: 'Kullanıcı önerilerini incele, onayla veya reddet; yayınlanan etkinlikleri yönet.',
            onTap: () => _selectSection(6),
          ),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.insights_rounded,
            color: BenTokens.cyan,
            title: 'Ürün ölçümleri ve geri dönüş',
            subtitle: 'Aktivasyon hunisi, D1/D7/D30 geri dönüş ve keşif olaylarını incele.',
            onTap: () => _selectSection(7),
          ),
          const SizedBox(height: 9),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.shield_moon_rounded,
            color: BenTokens.redBright,
            title: 'Topluluk güvenliği',
            subtitle: 'Şikâyetleri incele ve moderasyon kararlarını yönet.',
            onTap: () => _selectSection(4),
          ),
          const SizedBox(height: 9),
          _ActionTile(
            icon: Icons.campaign_rounded,
            color: BenTokens.gold,
            title: 'Duyuru merkezi',
            subtitle: 'Gönderilmiş duyuruları izle; yeni duyuru moderasyon bölümünden gönderilir.',
            onTap: () => _selectSection(5),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: BenTokens.panel.withValues(alpha: .72),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: BenTokens.line),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded,
                    color: BenTokens.muted, size: 18),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Yönetim erişimi sunucu tarafından doğrulanır. Normal kullanıcıların ana gezinmesi ve profil alanı değişmez.',
                    style: TextStyle(
                      color: BenTokens.muted,
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorPanel(String message) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: BenTokens.red.withValues(alpha: .08),
          border: Border.all(color: BenTokens.red.withValues(alpha: .25)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: BenTokens.redBright),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: BenTokens.white, fontSize: 12),
              ),
            ),
          ],
        ),
      );
}


class _AdminGrowthUnavailable extends StatelessWidget {
  const _AdminGrowthUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Ürün ölçüm servisi bu API yapılandırmasında kullanılamıyor.',
            textAlign: TextAlign.center,
            style: TextStyle(color: BenTokens.muted),
          ),
        ),
      );
}

class _GrowthAnalyticsScreen extends StatefulWidget {
  const _GrowthAnalyticsScreen({required this.repository});

  final WorldDiscoveryRepositoryContract repository;

  @override
  State<_GrowthAnalyticsScreen> createState() => _GrowthAnalyticsScreenState();
}

class _GrowthAnalyticsScreenState extends State<_GrowthAnalyticsScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.repository.getGrowthMetrics(days: 30);
  }

  void _refresh() {
    setState(() => _future = widget.repository.getGrowthMetrics(days: 30));
  }

  Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  String _number(Object? value) {
    final parsed = num.tryParse(value?.toString() ?? '');
    return parsed?.toInt().toString() ?? '0';
  }

  String _percent(Object? value) {
    final parsed = num.tryParse(value?.toString() ?? '') ?? 0;
    return (parsed * 100).toStringAsFixed(1) + '%';
  }

  Widget _metric(String title, String value, IconData icon) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: BenTokens.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: BenTokens.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: BenTokens.cyan, size: 19),
              const SizedBox(height: 9),
              Text(value, style: const TextStyle(
                color: BenTokens.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              )),
              const SizedBox(height: 3),
              Text(title, style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              )),
            ],
          ),
        ),
      );

  Widget _retentionCard(String title, Map<String, dynamic> value) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: BenTokens.line),
        ),
        child: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(
              color: BenTokens.white,
              fontWeight: FontWeight.w900,
            ))),
            Text(
              _percent(value['rate']),
              style: const TextStyle(
                color: BenTokens.cyan,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              _number(value['returned_users']) + '/' + _number(value['cohort_users']),
              style: const TextStyle(color: BenTokens.muted, fontSize: 10),
            ),
          ],
        ),
      );

  Widget _funnelRow(String title, Object? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(color: BenTokens.white, fontSize: 12))),
            Text(_number(value), style: const TextStyle(
              color: BenTokens.cyan,
              fontWeight: FontWeight.w900,
            )),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.query_stats_rounded, color: BenTokens.muted, size: 38),
              const SizedBox(height: 12),
              const Text('Ürün ölçümleri yüklenemedi.', textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('Yeniden dene')),
            ]),
          ));
        }

        final result = snapshot.data!;
        final summary = _map(result['summary']);
        final funnel = _map(result['funnel']);
        final retention = _map(result['retention']);
        final events = result['events'] is List
            ? (result['events'] as List).whereType<Map>().map(_map).toList()
            : <Map<String, dynamic>>[];

        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          color: BenTokens.cyan,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(children: [
                const Expanded(child: Text('Son 30 gün', style: TextStyle(
                  color: BenTokens.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ))),
                IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                _metric('Olay', _number(summary['events']), Icons.bolt_rounded),
                const SizedBox(width: 8),
                _metric('Aktif hesap', _number(summary['active_users']), Icons.people_alt_rounded),
                const SizedBox(width: 8),
                _metric('Açılış yapan', _number(summary['app_open_users']), Icons.open_in_new_rounded),
              ]),
              const SizedBox(height: 22),
              const Text('GERİ DÖNÜŞ', style: TextStyle(color: BenTokens.cyan, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 9),
              _retentionCard('D1 — ertesi gün', _map(retention['d1'])),
              const SizedBox(height: 8),
              _retentionCard('D7 — 7. gün', _map(retention['d7'])),
              const SizedBox(height: 8),
              _retentionCard('D30 — 30. gün', _map(retention['d30'])),
              const SizedBox(height: 22),
              const Text('KEŞİF HUNİSİ', style: TextStyle(color: BenTokens.cyan, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: BenTokens.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: BenTokens.line),
                ),
                child: Column(children: [
                  _funnelRow('Uygulamayı açan', funnel['opened']),
                  _funnelRow('Haritayı açan', funnel['map_opened']),
                  _funnelRow('Bölge keşfeden', funnel['region_opened']),
                  _funnelRow('Mekân kaydeden', funnel['saved_place']),
                  _funnelRow('Anı yayınlayan', funnel['published_memory']),
                ]),
              ),
              const SizedBox(height: 22),
              const Text('EN ÇOK KULLANILAN EYLEMLER', style: TextStyle(color: BenTokens.cyan, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 9),
              ...events.map((event) => Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: BenTokens.panel,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: BenTokens.line),
                ),
                child: Row(children: [
                  Expanded(child: Text(event['event_name']?.toString() ?? 'event', style: const TextStyle(color: BenTokens.white, fontWeight: FontWeight.w700, fontSize: 11))),
                  Text(_number(event['total']), style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w900)),
                  const SizedBox(width: 12),
                  Text(_number(event['users']) + ' hesap', style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
                ]),
              )),
              const SizedBox(height: 20),
              const Text('Bu veriler BEN uygulamasındaki izinli, toplulaştırılmış ürün olaylarından hesaplanır. Kesin konum ve özel mesaj içerikleri ölçüm olaylarına alınmaz.', style: TextStyle(color: BenTokens.muted, fontSize: 10, height: 1.4)),
            ],
          ),
        );
      },
    );
  }
}

class _AdminWorldPlacesUnavailable extends StatelessWidget {
  const _AdminWorldPlacesUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'BEN World mekân yönetimi bu API yapılandırmasında kullanılamıyor.',
            textAlign: TextAlign.center,
            style: TextStyle(color: BenTokens.muted),
          ),
        ),
      );
}

class _AdminWorldEventsUnavailable extends StatelessWidget {
  const _AdminWorldEventsUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'BEN WORLD etkinlik yönetimi bu API yapılandırmasında kullanılamıyor.',
            textAlign: TextAlign.center,
            style: TextStyle(color: BenTokens.muted),
          ),
        ),
      );
}

class _AdminSection {
  const _AdminSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(19),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(19),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(19),
              border: Border.all(color: accent.withValues(alpha: .23)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: accent, size: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: BenTokens.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: BenTokens.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: BenTokens.muted,
                          fontSize: 10,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: BenTokens.muted),
              ],
            ),
          ),
        ),
      );
}
