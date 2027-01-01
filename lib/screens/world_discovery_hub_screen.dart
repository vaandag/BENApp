import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import '../features/world/domain/world_place.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../features/world/domain/world_repository_contract.dart';
import '../services/location_service.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

/// Discovery workspace kept separate from the existing 3D BEN WORLD map.
class WorldDiscoveryHubScreen extends StatefulWidget {
  final WorldRepositoryContract worldRepository;
  final WorldDiscoveryRepositoryContract discoveryRepository;

  const WorldDiscoveryHubScreen({
    super.key,
    required this.worldRepository,
    required this.discoveryRepository,
  });

  @override
  State<WorldDiscoveryHubScreen> createState() => _WorldDiscoveryHubScreenState();
}

class _WorldDiscoveryHubScreenState extends State<WorldDiscoveryHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final TextEditingController _placeQuery = TextEditingController();
  final TextEditingController _shareCodeQuery = TextEditingController();
  final LocationService _locationService = LocationService();

  Map<String, dynamic>? _region;
  List<Map<String, dynamic>> _savedPlaces = const [];
  List<Map<String, dynamic>> _followedPlaces = const [];
  List<Map<String, dynamic>> _followedRegions = const [];
  List<Map<String, dynamic>> _publicCollections = const [];
  List<Map<String, dynamic>> _tasks = const [];
  List<WorldPlace> _placeResults = const [];

  bool _loadingRegion = true;
  bool _loadingPlaces = true;
  bool _loadingCollections = true;
  bool _loadingTasks = true;
  bool _searchingPlaces = false;
  bool _working = false;
  String? _regionError;
  String? _placeError;

  WorldPlaceSearchRepositoryContract? get _placeSearch =>
      widget.worldRepository is WorldPlaceSearchRepositoryContract
          ? widget.worldRepository as WorldPlaceSearchRepositoryContract
          : null;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _loadPlaces();
    _loadCollections();
    _loadTasks();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCurrentRegion());
  }

  @override
  void dispose() {
    _tabs.dispose();
    _placeQuery.dispose();
    _shareCodeQuery.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentRegion() async {
    if (!mounted) return;
    setState(() {
      _loadingRegion = true;
      _regionError = null;
    });
    try {
      final location = await _locationService.getCurrent(context, showFeedback: false);
      final snapshot = location.snapshot;
      if (snapshot == null) throw StateError(location.message ?? 'Konum bilgisi alınamadı.');
      await _loadRegionAt(snapshot.latLng.latitude, snapshot.latLng.longitude);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingRegion = false;
        _regionError = 'Yakınındaki bölge bulunamadı. Konum iznini kontrol edip yeniden dene.';
      });
    }
  }

  Future<void> _loadRegionAt(double latitude, double longitude) async {
    setState(() {
      _loadingRegion = true;
      _regionError = null;
    });
    try {
      final result = await widget.discoveryRepository.loadRegionFeed(
        latitude: latitude,
        longitude: longitude,
      );
      if (!mounted) return;
      setState(() {
        _region = result;
        _loadingRegion = false;
      });
      await widget.discoveryRepository.trackEvent(
        eventName: 'region_open',
        properties: {
          'surface': 'world_discovery',
          'region': result['region']?.toString() ?? '',
          'result_count': result['memory_count']?.toString() ?? '0',
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingRegion = false;
        _regionError = 'Bölge akışı yüklenemedi. Yeniden deneyebilirsin.';
      });
    }
  }

  Future<void> _loadPlaces() async {
    setState(() => _loadingPlaces = true);
    try {
      final results = await Future.wait([
        widget.discoveryRepository.listSavedPlaces(),
        widget.discoveryRepository.listFollowedPlaces(),
        widget.discoveryRepository.listFollowedRegions(),
      ]);
      if (!mounted) return;
      setState(() {
        _savedPlaces = results[0];
        _followedPlaces = results[1];
        _followedRegions = results[2];
        _loadingPlaces = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPlaces = false);
    }
  }

  Future<void> _loadCollections() async {
    setState(() => _loadingCollections = true);
    try {
      final rows = await widget.discoveryRepository.listPublicCollections();
      if (!mounted) return;
      setState(() {
        _publicCollections = rows;
        _loadingCollections = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingCollections = false);
    }
  }

  Future<void> _loadTasks() async {
    setState(() => _loadingTasks = true);
    try {
      final result = await widget.discoveryRepository.getDiscoveryTasks();
      if (!mounted) return;
      final tasks = result['tasks'];
      setState(() {
        _tasks = tasks is List
            ? tasks.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
            : const [];
        _loadingTasks = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingTasks = false);
    }
  }

  Future<void> _searchPlaces() async {
    final repository = _placeSearch;
    final query = _placeQuery.text.trim();
    if (repository == null || query.length < 3) {
      setState(() => _placeError = 'Yer araması için en az 3 karakter yaz.');
      return;
    }
    setState(() {
      _searchingPlaces = true;
      _placeError = null;
      _placeResults = const [];
    });
    try {
      final results = await repository.searchPlaces(query, limit: 8);
      if (!mounted) return;
      setState(() {
        _placeResults = results;
        _searchingPlaces = false;
        if (results.isEmpty) _placeError = 'Bu aramayla eşleşen bir yer bulunamadı.';
      });
      await widget.discoveryRepository.trackEvent(
        eventName: 'discovery_search',
        properties: {'surface': 'places', 'result_count': results.length.toString()},
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _searchingPlaces = false;
          _placeError = 'Yer araması tamamlanamadı. Tekrar dene.';
        });
      }
    }
  }

  Future<void> _savePlace(WorldPlace place) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await widget.discoveryRepository.savePlace(
        name: place.name,
        displayName: place.displayName,
        category: place.category,
        latitude: place.latitude,
        longitude: place.longitude,
      );
      await widget.discoveryRepository.trackEvent(
        eventName: 'place_save',
        properties: {'surface': 'places', 'category': place.category},
      );
      await _loadPlaces();
      if (mounted) _message('Mekân kaydedildi.');
    } catch (_) {
      if (mounted) _message('Mekân kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _followPlace(WorldPlace place) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await widget.discoveryRepository.followPlace(
        name: place.name,
        displayName: place.displayName,
        category: place.category,
        latitude: place.latitude,
        longitude: place.longitude,
      );
      await widget.discoveryRepository.trackEvent(
        eventName: 'place_follow',
        properties: {'surface': 'places', 'category': place.category},
      );
      await _loadPlaces();
      if (mounted) _message('Mekân takibe alındı.');
    } catch (_) {
      if (mounted) _message('Mekân takip edilemedi.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _toggleRegionFollow() async {
    final region = _region;
    if (region == null || _working) return;
    setState(() => _working = true);
    final current = region['following'] == true;
    try {
      if (current) {
        await widget.discoveryRepository.unfollowRegion(
          region: region['region']?.toString() ?? '',
          country: region['country']?.toString() ?? 'TR',
        );
      } else {
        await widget.discoveryRepository.followRegion(
          region: region['region']?.toString() ?? '',
          country: region['country']?.toString() ?? 'TR',
        );
      }
      await widget.discoveryRepository.trackEvent(
        eventName: 'region_follow',
        properties: {'surface': 'region', 'region': region['region']?.toString() ?? ''},
      );
      if (!mounted) return;
      setState(() => _region = {...region, 'following': !current});
      await _loadPlaces();
    } catch (_) {
      if (mounted) _message('Bölge takibi güncellenemedi.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _removePlace(Map<String, dynamic> place, {required bool saved}) async {
    final key = place['place_key']?.toString() ?? '';
    if (_working || key.isEmpty) return;
    setState(() => _working = true);
    try {
      if (saved) {
        await widget.discoveryRepository.removeSavedPlace(key);
      } else {
        await widget.discoveryRepository.unfollowPlace(key);
      }
      await _loadPlaces();
    } catch (_) {
      if (mounted) _message('Mekân listesi güncellenemedi.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openSharedCollectionCode() async {
    final code = _shareCodeQuery.text.trim();
    if (!RegExp(r'^[a-f0-9]{24}
    final slug = item['share_slug']?.toString() ?? '';
    if (slug.isEmpty) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _SharedCollectionScreen(
        repository: widget.discoveryRepository,
        shareSlug: slug,
      ),
    ));
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(value),
      ));
  }

  Widget _sectionTitle(String title, String subtitle, {IconData icon = Icons.explore_rounded}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Row(
        children: [
          Icon(icon, color: BenTokens.cyan, size: 20),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                Text(subtitle, style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: BenTokens.line),
      ),
      child: child,
    );
  }

  Widget _regionTab() {
    final region = _region;
    if (_loadingRegion) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    if (_regionError != null || region == null) {
      return ListView(children: [
        _panel(child: Column(children: [
          const Icon(Icons.location_searching_rounded, color: BenTokens.cyan, size: 34),
          const SizedBox(height: 10),
          Text(_regionError ?? 'Bölge bulunamadı.', textAlign: TextAlign.center),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _loadCurrentRegion,
            icon: const Icon(Icons.refresh),
            label: const Text('Yeniden dene'),
          ),
        ])),
      ]);
    }

    final memories = region['memories'] is List ? (region['memories'] as List).whereType<Map>().toList() : const [];
    final events = region['events'] is List ? (region['events'] as List).whereType<Map>().toList() : const [];
    final featured = region['featured_places'] is List ? (region['featured_places'] as List).whereType<Map>().toList() : const [];
    final collections = region['public_collections'] is List ? (region['public_collections'] as List).whereType<Map>().toList() : const [];

    return RefreshIndicator(
      onRefresh: _loadCurrentRegion,
      color: BenTokens.cyan,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _panel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.location_city_rounded, color: BenTokens.cyan, size: 27),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(region['region']?.toString() ?? 'Bölge', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  Text((region['country']?.toString() ?? '') + ' · ' + (region['memory_count']?.toString() ?? '0') + ' görünür anı', style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
                ])),
                OutlinedButton(
                  onPressed: _working ? null : _toggleRegionFollow,
                  child: Text(region['following'] == true ? 'Takipte' : 'Takip et'),
                ),
              ]),
              const SizedBox(height: 12),
              const Text('Bu bölgede paylaşılan herkese açık anılar, etkinlikler ve öne çıkan noktalar.', style: TextStyle(color: BenTokens.muted, height: 1.4)),
            ],
          )),
          _sectionTitle('Bölgedeki anılar', 'Son paylaşımlar', icon: Icons.auto_awesome_rounded),
          if (memories.isEmpty)
            _panel(child: const Text('Bu bölgede henüz herkese açık anı yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...memories.map((memory) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.bookmark_outline, color: BenTokens.cyan)),
              title: Text(memory['title']?.toString() ?? 'İsimsiz anı', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('@' + (memory['username']?.toString() ?? 'BEN') + ' · ' + (memory['created_at']?.toString() ?? ''), maxLines: 1, overflow: TextOverflow.ellipsis),
            ))),
          _sectionTitle('Yaklaşan etkinlikler', 'Yakın çevrendeki buluşmalar', icon: Icons.event_rounded),
          if (events.isEmpty)
            _panel(child: const Text('Şu anda bu bölgede listelenen etkinlik yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...events.map((event) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.event, color: BenTokens.cyan)),
              title: Text(event['title']?.toString() ?? 'Etkinlik', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text((event['location_name']?.toString() ?? '') + ' · ' + (event['starts_at']?.toString() ?? ''), maxLines: 2, overflow: TextOverflow.ellipsis),
            ))),
          _sectionTitle('Öne çıkan mekânlar', 'Editör seçkisi ve şehir noktaları', icon: Icons.place_rounded),
          if (featured.isEmpty)
            _panel(child: const Text('Bu bölge için henüz öne çıkan mekân yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...featured.map((place) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place, color: BenTokens.cyan)),
              title: Text(place['title']?.toString() ?? 'Mekân'),
              subtitle: Text(place['address']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
            ))),
          if (collections.isNotEmpty) ...[
            _sectionTitle('Paylaşılan keşif listeleri', 'Bu bölgeden topluluk seçkileri', icon: Icons.collections_bookmark_rounded),
            ...collections.map((item) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.collections_bookmark, color: BenTokens.cyan)),
              title: Text(item['name']?.toString() ?? 'Keşif listesi'),
              subtitle: Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['item_count']?.toString() ?? '0') + ' anı'),
              onTap: () => _openCollection(Map<String, dynamic>.from(item)),
            ))),
          ],
        ],
      ),
    );
  }

  Widget _placesTab() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _sectionTitle('Mekân ara', 'Yerleri kaydet veya takip listene ekle', icon: Icons.search_rounded),
        _panel(child: Column(children: [
          TextField(
            controller: _placeQuery,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchPlaces(),
            decoration: InputDecoration(
              hintText: 'Kafe, park, müze veya adres ara',
              suffixIcon: IconButton(onPressed: _searchPlaces, icon: const Icon(Icons.search_rounded)),
            ),
          ),
          if (_searchingPlaces) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator(minHeight: 2)),
          if (_placeError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_placeError!, style: const TextStyle(color: BenTokens.muted))),
        ])),
        if (_placeResults.isNotEmpty)
          ..._placeResults.map((place) => _panel(child: Column(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place_rounded, color: BenTokens.cyan)),
              title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(place.displayName, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _working ? null : () => _savePlace(place), icon: const Icon(Icons.bookmark_add_outlined, size: 16), label: const Text('Kaydet'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton.tonalIcon(onPressed: _working ? null : () => _followPlace(place), icon: const Icon(Icons.notifications_active_outlined, size: 16), label: const Text('Takip et'))),
            ]),
          ]))),
        _sectionTitle('Kaydedilen mekânlar', 'Daha sonra gitmek istediklerin', icon: Icons.bookmarks_rounded),
        if (_loadingPlaces)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
        else if (_savedPlaces.isEmpty)
          _panel(child: const Text('Henüz mekân kaydetmedin.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._savedPlaces.map((place) => _placeListTile(place, saved: true)),
        _sectionTitle('Takip ettiğin mekânlar', 'Mekân listendeki yerler', icon: Icons.visibility_rounded),
        if (!_loadingPlaces && _followedPlaces.isEmpty)
          _panel(child: const Text('Henüz bir mekânı takip etmiyorsun.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._followedPlaces.map((place) => _placeListTile(place, saved: false)),
        _sectionTitle('Takip ettiğin bölgeler', 'Yeni paylaşımları keşfet', icon: Icons.location_city_rounded),
        if (!_loadingPlaces && _followedRegions.isEmpty)
          _panel(child: const Text('Henüz bölge takip etmiyorsun.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._followedRegions.map((region) => _panel(child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.location_city, color: BenTokens.cyan)),
            title: Text(region['region_name']?.toString() ?? 'Bölge'),
            subtitle: Text(region['country']?.toString() ?? ''),
          ))),
      ],
    );
  }

  Widget _placeListTile(Map<String, dynamic> place, {required bool saved}) => _panel(child: ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place, color: BenTokens.cyan)),
    title: Text(place['name']?.toString() ?? 'Mekân', maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(place['display_name']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: IconButton(
      tooltip: saved ? 'Kaydedilenlerden çıkar' : 'Takipten çıkar',
      onPressed: _working ? null : () => _removePlace(place, saved: saved),
      icon: const Icon(Icons.close_rounded),
    ),
  ));

  Widget _collectionsTab() {
    if (_loadingCollections) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    if (_publicCollections.isEmpty) return ListView(children: [
      _sectionTitle('Paylaşılan koleksiyonlar', 'Topluluğun keşif listeleri', icon: Icons.collections_bookmark_rounded),
      _panel(child: const Text('Henüz herkese açık keşif listesi yok. İlk listeyi kendi koleksiyonlarından paylaşabilirsin.', style: TextStyle(color: BenTokens.muted))),
    ]);
    return RefreshIndicator(
      onRefresh: _loadCollections,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _sectionTitle('Paylaşım koduyla aç', 'Bir arkadaşının gönderdiği koleksiyon kodunu gir', icon: Icons.qr_code_rounded),
          _panel(child: Row(children: [
            Expanded(child: TextField(
              controller: _shareCodeQuery,
              maxLength: 24,
              decoration: const InputDecoration(
                hintText: '24 karakterli koleksiyon kodu',
                counterText: '',
                isDense: true,
              ),
            )),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Koleksiyonu aç',
              onPressed: _openSharedCollectionCode,
              icon: const Icon(Icons.arrow_forward_rounded),
            ),
          ])),
          _sectionTitle('Topluluk seçkileri', 'Herkese açık anı ve mekân listeleri', icon: Icons.collections_bookmark_rounded),
          ..._publicCollections.map((item) => _panel(child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.collections_bookmark, color: BenTokens.cyan)),
            title: Text(item['name']?.toString() ?? 'Keşif listesi', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['item_count']?.toString() ?? '0') + ' anı'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _openCollection(item),
          ))),
        ],
      ),
    );
  }

  Widget _tasksTab() {
    if (_loadingTasks) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    return RefreshIndicator(
      onRefresh: _loadTasks,
      color: BenTokens.cyan,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _sectionTitle('Günlük keşif görevleri', 'Tamamladığın görevlerden BEN XP kazan', icon: Icons.flag_rounded),
          ..._tasks.map((task) {
            final target = int.tryParse(task['target']?.toString() ?? '') ?? 1;
            final progress = int.tryParse(task['progress']?.toString() ?? '') ?? 0;
            final completed = task['completed'] == true;
            final xp = int.tryParse(task['xp']?.toString() ?? '') ?? 0;
            return _panel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(completed ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: completed ? BenTokens.cyan : BenTokens.muted, size: 20),
                  const SizedBox(width: 9),
                  Expanded(child: Text(task['title']?.toString() ?? 'Keşif görevi', style: const TextStyle(fontWeight: FontWeight.w900))),
                  Text('+' + xp.toString() + ' XP', style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w900, fontSize: 12)),
                ]),
                const SizedBox(height: 7),
                Text(task['description']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: BenTokens.panel2,
                    color: BenTokens.cyan,
                  ),
                ),
                const SizedBox(height: 5),
                Text(completed ? 'Tamamlandı' : progress.toString() + ' / ' + target.toString(), style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
              ],
            ));
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
        title: const Text('BEN WORLD Keşif'),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: () {
              switch (_tabs.index) {
                case 0: _loadCurrentRegion(); break;
                case 1: _loadPlaces(); break;
                case 2: _loadCollections(); break;
                case 3: _loadTasks(); break;
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          indicatorColor: BenTokens.cyan,
          labelColor: BenTokens.cyanBright,
          unselectedLabelColor: BenTokens.muted,
          tabs: const [
            Tab(icon: Icon(Icons.location_city_rounded, size: 16), text: 'Bölge'),
            Tab(icon: Icon(Icons.place_rounded, size: 16), text: 'Mekânlar'),
            Tab(icon: Icon(Icons.collections_bookmark_rounded, size: 16), text: 'Listeler'),
            Tab(icon: Icon(Icons.flag_rounded, size: 16), text: 'Görevler'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [_regionTab(), _placesTab(), _collectionsTab(), _tasksTab()],
      ),
    );
  }
}

class _SharedCollectionScreen extends StatefulWidget {
  final WorldDiscoveryRepositoryContract repository;
  final String shareSlug;
  const _SharedCollectionScreen({required this.repository, required this.shareSlug});

  @override
  State<_SharedCollectionScreen> createState() => _SharedCollectionScreenState();
}

class _SharedCollectionScreenState extends State<_SharedCollectionScreen> {
  Map<String, dynamic>? _collection;
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await widget.repository.getSharedCollection(widget.shareSlug);
      if (!mounted) return;
      final collection = result['collection'];
      final items = result['items'];
      setState(() {
        _collection = collection is Map ? Map<String, dynamic>.from(collection) : null;
        _items = items is List
            ? items.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
            : const [];
        _loading = false;
      });
      await widget.repository.trackEvent(
        eventName: 'collection_open',
        properties: {'surface': 'public_collection'},
      );
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(title: Text(_collection?['name']?.toString() ?? 'Keşif listesi')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _collection == null
              ? const Center(child: Text('Bu koleksiyon artık paylaşılmıyor.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(_collection?['description']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted)),
                    const SizedBox(height: 12),
                    Text('@' + (_collection?['username']?.toString() ?? 'BEN') + ' · ' + _items.length.toString() + ' anı', style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    ..._items.map((item) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: BenTokens.panel,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: BenTokens.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item['title']?.toString() ?? 'İsimsiz anı', style: const TextStyle(fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text(item['body']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted)),
                          const SizedBox(height: 5),
                          Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['created_at']?.toString() ?? ''), style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
                        ],
                      ),
                    )),
                  ],
                ),
    );
  }
}
).hasMatch(code)) {
      _message('Geçerli 24 karakterli BEN koleksiyon kodu yaz.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _SharedCollectionScreen(
        repository: widget.discoveryRepository,
        shareSlug: code,
      ),
    ));
  }

  Future<void> _openCollection(Map<String, dynamic> item) async {
    final slug = item['share_slug']?.toString() ?? '';
    if (slug.isEmpty) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _SharedCollectionScreen(
        repository: widget.discoveryRepository,
        shareSlug: slug,
      ),
    ));
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(value),
      ));
  }

  Widget _sectionTitle(String title, String subtitle, {IconData icon = Icons.explore_rounded}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Row(
        children: [
          Icon(icon, color: BenTokens.cyan, size: 20),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                Text(subtitle, style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: BenTokens.line),
      ),
      child: child,
    );
  }

  Widget _regionTab() {
    final region = _region;
    if (_loadingRegion) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    if (_regionError != null || region == null) {
      return ListView(children: [
        _panel(child: Column(children: [
          const Icon(Icons.location_searching_rounded, color: BenTokens.cyan, size: 34),
          const SizedBox(height: 10),
          Text(_regionError ?? 'Bölge bulunamadı.', textAlign: TextAlign.center),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _loadCurrentRegion,
            icon: const Icon(Icons.refresh),
            label: const Text('Yeniden dene'),
          ),
        ])),
      ]);
    }

    final memories = region['memories'] is List ? (region['memories'] as List).whereType<Map>().toList() : const [];
    final events = region['events'] is List ? (region['events'] as List).whereType<Map>().toList() : const [];
    final featured = region['featured_places'] is List ? (region['featured_places'] as List).whereType<Map>().toList() : const [];
    final collections = region['public_collections'] is List ? (region['public_collections'] as List).whereType<Map>().toList() : const [];

    return RefreshIndicator(
      onRefresh: _loadCurrentRegion,
      color: BenTokens.cyan,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _panel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.location_city_rounded, color: BenTokens.cyan, size: 27),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(region['region']?.toString() ?? 'Bölge', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  Text((region['country']?.toString() ?? '') + ' · ' + (region['memory_count']?.toString() ?? '0') + ' görünür anı', style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
                ])),
                OutlinedButton(
                  onPressed: _working ? null : _toggleRegionFollow,
                  child: Text(region['following'] == true ? 'Takipte' : 'Takip et'),
                ),
              ]),
              const SizedBox(height: 12),
              const Text('Bu bölgede paylaşılan herkese açık anılar, etkinlikler ve öne çıkan noktalar.', style: TextStyle(color: BenTokens.muted, height: 1.4)),
            ],
          )),
          _sectionTitle('Bölgedeki anılar', 'Son paylaşımlar', icon: Icons.auto_awesome_rounded),
          if (memories.isEmpty)
            _panel(child: const Text('Bu bölgede henüz herkese açık anı yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...memories.map((memory) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.bookmark_outline, color: BenTokens.cyan)),
              title: Text(memory['title']?.toString() ?? 'İsimsiz anı', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('@' + (memory['username']?.toString() ?? 'BEN') + ' · ' + (memory['created_at']?.toString() ?? ''), maxLines: 1, overflow: TextOverflow.ellipsis),
            ))),
          _sectionTitle('Yaklaşan etkinlikler', 'Yakın çevrendeki buluşmalar', icon: Icons.event_rounded),
          if (events.isEmpty)
            _panel(child: const Text('Şu anda bu bölgede listelenen etkinlik yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...events.map((event) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.event, color: BenTokens.cyan)),
              title: Text(event['title']?.toString() ?? 'Etkinlik', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text((event['location_name']?.toString() ?? '') + ' · ' + (event['starts_at']?.toString() ?? ''), maxLines: 2, overflow: TextOverflow.ellipsis),
            ))),
          _sectionTitle('Öne çıkan mekânlar', 'Editör seçkisi ve şehir noktaları', icon: Icons.place_rounded),
          if (featured.isEmpty)
            _panel(child: const Text('Bu bölge için henüz öne çıkan mekân yok.', style: TextStyle(color: BenTokens.muted)))
          else
            ...featured.map((place) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place, color: BenTokens.cyan)),
              title: Text(place['title']?.toString() ?? 'Mekân'),
              subtitle: Text(place['address']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
            ))),
          if (collections.isNotEmpty) ...[
            _sectionTitle('Paylaşılan keşif listeleri', 'Bu bölgeden topluluk seçkileri', icon: Icons.collections_bookmark_rounded),
            ...collections.map((item) => _panel(child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.collections_bookmark, color: BenTokens.cyan)),
              title: Text(item['name']?.toString() ?? 'Keşif listesi'),
              subtitle: Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['item_count']?.toString() ?? '0') + ' anı'),
              onTap: () => _openCollection(Map<String, dynamic>.from(item)),
            ))),
          ],
        ],
      ),
    );
  }

  Widget _placesTab() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _sectionTitle('Mekân ara', 'Yerleri kaydet veya takip listene ekle', icon: Icons.search_rounded),
        _panel(child: Column(children: [
          TextField(
            controller: _placeQuery,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchPlaces(),
            decoration: InputDecoration(
              hintText: 'Kafe, park, müze veya adres ara',
              suffixIcon: IconButton(onPressed: _searchPlaces, icon: const Icon(Icons.search_rounded)),
            ),
          ),
          if (_searchingPlaces) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator(minHeight: 2)),
          if (_placeError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_placeError!, style: const TextStyle(color: BenTokens.muted))),
        ])),
        if (_placeResults.isNotEmpty)
          ..._placeResults.map((place) => _panel(child: Column(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place_rounded, color: BenTokens.cyan)),
              title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(place.displayName, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _working ? null : () => _savePlace(place), icon: const Icon(Icons.bookmark_add_outlined, size: 16), label: const Text('Kaydet'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton.tonalIcon(onPressed: _working ? null : () => _followPlace(place), icon: const Icon(Icons.notifications_active_outlined, size: 16), label: const Text('Takip et'))),
            ]),
          ]))),
        _sectionTitle('Kaydedilen mekânlar', 'Daha sonra gitmek istediklerin', icon: Icons.bookmarks_rounded),
        if (_loadingPlaces)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
        else if (_savedPlaces.isEmpty)
          _panel(child: const Text('Henüz mekân kaydetmedin.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._savedPlaces.map((place) => _placeListTile(place, saved: true)),
        _sectionTitle('Takip ettiğin mekânlar', 'Mekân listendeki yerler', icon: Icons.visibility_rounded),
        if (!_loadingPlaces && _followedPlaces.isEmpty)
          _panel(child: const Text('Henüz bir mekânı takip etmiyorsun.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._followedPlaces.map((place) => _placeListTile(place, saved: false)),
        _sectionTitle('Takip ettiğin bölgeler', 'Yeni paylaşımları keşfet', icon: Icons.location_city_rounded),
        if (!_loadingPlaces && _followedRegions.isEmpty)
          _panel(child: const Text('Henüz bölge takip etmiyorsun.', style: TextStyle(color: BenTokens.muted)))
        else
          ..._followedRegions.map((region) => _panel(child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.location_city, color: BenTokens.cyan)),
            title: Text(region['region_name']?.toString() ?? 'Bölge'),
            subtitle: Text(region['country']?.toString() ?? ''),
          ))),
      ],
    );
  }

  Widget _placeListTile(Map<String, dynamic> place, {required bool saved}) => _panel(child: ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.place, color: BenTokens.cyan)),
    title: Text(place['name']?.toString() ?? 'Mekân', maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(place['display_name']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: IconButton(
      tooltip: saved ? 'Kaydedilenlerden çıkar' : 'Takipten çıkar',
      onPressed: _working ? null : () => _removePlace(place, saved: saved),
      icon: const Icon(Icons.close_rounded),
    ),
  ));

  Widget _collectionsTab() {
    if (_loadingCollections) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    if (_publicCollections.isEmpty) return ListView(children: [
      _sectionTitle('Paylaşılan koleksiyonlar', 'Topluluğun keşif listeleri', icon: Icons.collections_bookmark_rounded),
      _panel(child: const Text('Henüz herkese açık keşif listesi yok. İlk listeyi kendi koleksiyonlarından paylaşabilirsin.', style: TextStyle(color: BenTokens.muted))),
    ]);
    return RefreshIndicator(
      onRefresh: _loadCollections,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _sectionTitle('Topluluk seçkileri', 'Herkese açık anı ve mekân listeleri', icon: Icons.collections_bookmark_rounded),
          ..._publicCollections.map((item) => _panel(child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(backgroundColor: BenTokens.panel2, child: Icon(Icons.collections_bookmark, color: BenTokens.cyan)),
            title: Text(item['name']?.toString() ?? 'Keşif listesi', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['item_count']?.toString() ?? '0') + ' anı'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _openCollection(item),
          ))),
        ],
      ),
    );
  }

  Widget _tasksTab() {
    if (_loadingTasks) return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    return RefreshIndicator(
      onRefresh: _loadTasks,
      color: BenTokens.cyan,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _sectionTitle('Günlük keşif görevleri', 'Tamamladığın görevlerden BEN XP kazan', icon: Icons.flag_rounded),
          ..._tasks.map((task) {
            final target = int.tryParse(task['target']?.toString() ?? '') ?? 1;
            final progress = int.tryParse(task['progress']?.toString() ?? '') ?? 0;
            final completed = task['completed'] == true;
            final xp = int.tryParse(task['xp']?.toString() ?? '') ?? 0;
            return _panel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(completed ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: completed ? BenTokens.cyan : BenTokens.muted, size: 20),
                  const SizedBox(width: 9),
                  Expanded(child: Text(task['title']?.toString() ?? 'Keşif görevi', style: const TextStyle(fontWeight: FontWeight.w900))),
                  Text('+' + xp.toString() + ' XP', style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w900, fontSize: 12)),
                ]),
                const SizedBox(height: 7),
                Text(task['description']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted, fontSize: 11)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: BenTokens.panel2,
                    color: BenTokens.cyan,
                  ),
                ),
                const SizedBox(height: 5),
                Text(completed ? 'Tamamlandı' : progress.toString() + ' / ' + target.toString(), style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
              ],
            ));
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
        title: const Text('BEN WORLD Keşif'),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: () {
              switch (_tabs.index) {
                case 0: _loadCurrentRegion(); break;
                case 1: _loadPlaces(); break;
                case 2: _loadCollections(); break;
                case 3: _loadTasks(); break;
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          indicatorColor: BenTokens.cyan,
          labelColor: BenTokens.cyanBright,
          unselectedLabelColor: BenTokens.muted,
          tabs: const [
            Tab(icon: Icon(Icons.location_city_rounded, size: 16), text: 'Bölge'),
            Tab(icon: Icon(Icons.place_rounded, size: 16), text: 'Mekânlar'),
            Tab(icon: Icon(Icons.collections_bookmark_rounded, size: 16), text: 'Listeler'),
            Tab(icon: Icon(Icons.flag_rounded, size: 16), text: 'Görevler'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [_regionTab(), _placesTab(), _collectionsTab(), _tasksTab()],
      ),
    );
  }
}

class _SharedCollectionScreen extends StatefulWidget {
  final WorldDiscoveryRepositoryContract repository;
  final String shareSlug;
  const _SharedCollectionScreen({required this.repository, required this.shareSlug});

  @override
  State<_SharedCollectionScreen> createState() => _SharedCollectionScreenState();
}

class _SharedCollectionScreenState extends State<_SharedCollectionScreen> {
  Map<String, dynamic>? _collection;
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await widget.repository.getSharedCollection(widget.shareSlug);
      if (!mounted) return;
      final collection = result['collection'];
      final items = result['items'];
      setState(() {
        _collection = collection is Map ? Map<String, dynamic>.from(collection) : null;
        _items = items is List
            ? items.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
            : const [];
        _loading = false;
      });
      await widget.repository.trackEvent(
        eventName: 'collection_open',
        properties: {'surface': 'public_collection'},
      );
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(title: Text(_collection?['name']?.toString() ?? 'Keşif listesi')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _collection == null
              ? const Center(child: Text('Bu koleksiyon artık paylaşılmıyor.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(_collection?['description']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted)),
                    const SizedBox(height: 12),
                    Text('@' + (_collection?['username']?.toString() ?? 'BEN') + ' · ' + _items.length.toString() + ' anı', style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    ..._items.map((item) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: BenTokens.panel,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: BenTokens.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item['title']?.toString() ?? 'İsimsiz anı', style: const TextStyle(fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text(item['body']?.toString() ?? '', style: const TextStyle(color: BenTokens.muted)),
                          const SizedBox(height: 5),
                          Text('@' + (item['username']?.toString() ?? 'BEN') + ' · ' + (item['created_at']?.toString() ?? ''), style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
                        ],
                      ),
                    )),
                  ],
                ),
    );
  }
}
