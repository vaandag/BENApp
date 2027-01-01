import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';
import '../features/world/domain/world_map_featured_places_repository_contract.dart';
import '../features/world/domain/world_place.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class AdminWorldPlacesScreen extends StatefulWidget {
  const AdminWorldPlacesScreen({
    super.key,
    required this.repository,
    this.placeSearchRepository,
    this.showBenBottomNav = true,
  });

  final WorldMapFeaturedPlacesRepositoryContract repository;
  final WorldPlaceSearchRepositoryContract? placeSearchRepository;
  final bool showBenBottomNav;

  @override
  State<AdminWorldPlacesScreen> createState() => _AdminWorldPlacesScreenState();
}

class _AdminWorldPlacesScreenState extends State<AdminWorldPlacesScreen> {
  final _title = TextEditingController();
  final _address = TextEditingController();
  final _description = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _image = TextEditingController();
  final _actionLabel = TextEditingController();
  final _actionUrl = TextEditingController();

  static const _kinds = <(String, String)>[
    ('featured_place', 'Öne çıkan mekân'),
    ('public_point', 'Kamusal nokta'),
    ('event_zone', 'Etkinlik alanı'),
    ('editorial', 'Editoryal keşif'),
  ];
  static const _categories = <String>[
    'Kültür',
    'Doğa',
    'Tarih',
    'Sanat',
    'Topluluk',
    'Turizm',
    'Hizmet',
    'Diğer',
  ];

  String _kind = 'featured_place';
  String _category = 'Kültür';
  DateTime _endsAt = DateTime.now().add(const Duration(days: 30));
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _address.dispose();
    _description.dispose();
    _lat.dispose();
    _lng.dispose();
    _image.dispose();
    _actionLabel.dispose();
    _actionUrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final items = await widget.repository.listAdminFeaturedPlaces();
      if (!mounted) return;
      setState(() => _items = items);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _searchAddress() async {
    final search = widget.placeSearchRepository;
    final query = _address.text.trim();
    if (search == null || query.length < 3) {
      _notice('Konum aramak için en az 3 karakter gir.');
      return;
    }
    try {
      final places = await search.searchPlaces(query, limit: 8);
      if (!mounted) return;
      if (places.isEmpty) {
        _notice('Bu aramayla eşleşen bir konum bulunamadı.');
        return;
      }
      final selected = await showModalBottomSheet<WorldPlace>(
        context: context,
        backgroundColor: BenTokens.panel,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text(
                  'Mekân konumunu seç',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              for (final place in places)
                ListTile(
                  leading: const Icon(Icons.place_outlined, color: BenTokens.cyan),
                  title: Text(place.name),
                  subtitle: Text(
                    place.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(sheetContext, place),
                ),
            ],
          ),
        ),
      );
      if (selected == null || !mounted) return;
      setState(() {
        _address.text = selected.displayName;
        _lat.text = selected.latitude.toStringAsFixed(6);
        _lng.text = selected.longitude.toStringAsFixed(6);
      });
    } catch (error) {
      if (mounted) _notice('Konum aranamadı: $error');
    }
  }

  Future<void> _pickDate() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _endsAt,
      firstDate: DateTime.now().add(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (value == null || !mounted) return;
    setState(() {
      _endsAt = DateTime(value.year, value.month, value.day, 23, 59, 59);
    });
  }

  Future<void> _create() async {
    final latitude = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    final longitude = double.tryParse(_lng.text.trim().replaceAll(',', '.'));
    if (_title.text.trim().isEmpty ||
        _address.text.trim().isEmpty ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      _notice('Başlık, adres ve geçerli koordinatlar gerekli.');
      return;
    }
    bool isHttpsUrl(String value) {
      if (value.trim().isEmpty) return true;
      final uri = Uri.tryParse(value.trim());
      return uri != null &&
          uri.hasAuthority &&
          uri.scheme.toLowerCase() == 'https';
    }

    if (!isHttpsUrl(_image.text) || !isHttpsUrl(_actionUrl.text)) {
      _notice('Görsel ve aksiyon bağlantıları HTTPS adresi olmalı.');
      return;
    }

    setState(() => _saving = true);
    try {
      final id = await widget.repository.createAdminFeaturedPlace(
        title: _title.text,
        kind: _kind,
        category: _category,
        address: _address.text,
        description: _description.text,
        latitude: latitude,
        longitude: longitude,
        imageUrl: _image.text,
        actionLabel: _actionLabel.text,
        actionUrl: _actionUrl.text,
        endsAt: _endsAt,
      );
      if (!mounted) return;
      _title.clear();
      _address.clear();
      _description.clear();
      _lat.clear();
      _lng.clear();
      _image.clear();
      _actionLabel.clear();
      _actionUrl.clear();
      _notice('Mekân #$id taslak olarak kaydedildi.');
      await _load();
    } catch (error) {
      if (mounted) _notice('Mekân kaydedilemedi: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setStatus(int id, String status) async {
    try {
      await widget.repository.setAdminFeaturedPlaceStatus(id, status);
      await _load();
    } catch (error) {
      if (mounted) _notice('Durum değiştirilemedi: $error');
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _kindLabel(String value) => _kinds
      .firstWhere(
        (item) => item.$1 == value,
        orElse: () => ('', 'Özel konum'),
      )
      .$2;

  String _statusLabel(String value) => switch (value) {
        'active' => 'Yayında',
        'paused' => 'Duraklatıldı',
        'ended' => 'Sonlandırıldı',
        _ => 'Taslak',
      };

  Color _statusColor(String value) => switch (value) {
        'active' => BenTokens.success,
        'paused' => BenTokens.gold,
        'ended' => BenTokens.muted,
        _ => BenTokens.cyan,
      };

  String _formatDate(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return 'Belirtilmedi';
    final normalized = raw.replaceFirst(' ', 'T');
    final hasOffset = normalized.endsWith('Z') ||
        RegExp(r'[+-][0-9]{2}:[0-9]{2}$').hasMatch(normalized) ||
        RegExp(r'[+-][0-9]{4}$').hasMatch(normalized);
    final parsed = DateTime.tryParse(
      hasOffset ? normalized : '${normalized}Z',
    );
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day.$month.${local.year} · $hour:$minute';
  }

  @override
  Widget build(BuildContext context) => BENPageScaffold(
      showBottomNavigation: widget.showBenBottomNav,
        backgroundColor: BenTokens.night,
        bottomNavigationBar:
            widget.showBenBottomNav ? const BENSecondaryBottomNav() : null,
        appBar: BENAppBar(
          backgroundColor: BenTokens.night,
          title: const Text(
            'BEN World mekânları',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: [
            IconButton(
              tooltip: 'Yenile',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          color: BenTokens.cyan,
          backgroundColor: BenTokens.panel,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: BenTokens.panel,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: BenTokens.cyan.withValues(alpha: .2),
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.layers_rounded, color: BenTokens.cyan),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Bu alan reklam kampanyalarından bağımsızdır. BEN tarafından seçilen mekânlar ve kamusal noktalar önce taslak olarak kaydedilir.',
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
              const SizedBox(height: 12),
              Card(
                color: BenTokens.panel,
                child: ExpansionTile(
                  initiallyExpanded: false,
                  leading: const Icon(
                    Icons.add_location_alt_rounded,
                    color: BenTokens.cyan,
                  ),
                  title: const Text(
                    'Yeni harita noktası',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: const Text(
                    'Mekân, kamusal nokta veya editoryal içerik ekle.',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    TextField(
                      controller: _title,
                      maxLength: 120,
                      decoration: const InputDecoration(labelText: 'Başlık'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _kind,
                      decoration: const InputDecoration(labelText: 'İşaret türü'),
                      items: [
                        for (final item in _kinds)
                          DropdownMenuItem(
                            value: item.$1,
                            child: Text(item.$2),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _kind = value ?? _kind),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _category,
                      decoration: const InputDecoration(labelText: 'Kategori'),
                      items: _categories
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (value) =>
                          setState(() => _category = value ?? _category),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _address,
                      decoration: const InputDecoration(
                        labelText: 'Adres veya konum adı',
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: widget.placeSearchRepository == null
                            ? null
                            : _searchAddress,
                        icon: const Icon(Icons.travel_explore_rounded),
                        label: const Text('Konumu ara ve koordinatları doldur'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _lat,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration:
                                const InputDecoration(labelText: 'Enlem'),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: TextField(
                            controller: _lng,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration:
                                const InputDecoration(labelText: 'Boylam'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _description,
                      maxLength: 700,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Açıklama',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _image,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Görsel URL (HTTPS, isteğe bağlı)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _actionLabel,
                      maxLength: 48,
                      decoration: const InputDecoration(
                        labelText: 'Aksiyon metni (isteğe bağlı)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _actionUrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Aksiyon bağlantısı (HTTPS, isteğe bağlı)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_month_rounded),
                      label: Text(
                        'Yayın bitişi: ${_endsAt.day}.${_endsAt.month}.${_endsAt.year}',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _create,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.save_rounded),
                        label: const Text('Taslak kaydet'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  _countChip(
                    'Yayında',
                    _items.where((item) => item['status'] == 'active').length,
                    BenTokens.success,
                  ),
                  _countChip(
                    'Taslak',
                    _items.where((item) => item['status'] == 'draft').length,
                    BenTokens.cyan,
                  ),
                  _countChip(
                    'Duraklatıldı',
                    _items.where((item) => item['status'] == 'paused').length,
                    BenTokens.gold,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Yönetilen noktalar',
                style: TextStyle(
                  color: BenTokens.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_error != null)
                _errorPanel(_error!)
              else if (_items.isEmpty)
                _emptyPanel()
              else
                for (final item in _items) _placeCard(item),
            ],
          ),
        ),
      );

  Widget _countChip(String label, int count, Color color) => Chip(
        avatar: Icon(Icons.circle, size: 8, color: color),
        label: Text('$label $count'),
        backgroundColor: color.withValues(alpha: .08),
        side: BorderSide(color: color.withValues(alpha: .2)),
      );

  Widget _emptyPanel() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: BenTokens.line),
        ),
        child: const Text(
          'Henüz özel harita noktası yok.',
          style: TextStyle(color: BenTokens.muted),
        ),
      );

  Widget _errorPanel(String message) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: BenTokens.red.withValues(alpha: .3)),
        ),
        child: Text(
          message,
          style: const TextStyle(color: BenTokens.white, fontSize: 11),
        ),
      );

  Widget _placeCard(Map<String, dynamic> item) {
    final id = int.tryParse('${item['id'] ?? ''}') ?? 0;
    final status = item['status']?.toString() ?? 'draft';
    final kind = _kindLabel(item['kind']?.toString() ?? '');
    return Card(
      color: BenTokens.panel,
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.push_pin_rounded,
                  color: BenTokens.cyan,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item['title']?.toString() ?? 'BEN World noktası',
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Chip(
                  label: Text(_statusLabel(status)),
                  backgroundColor: _statusColor(status).withValues(alpha: .1),
                  side: BorderSide(
                    color: _statusColor(status).withValues(alpha: .25),
                  ),
                ),
              ],
            ),
            Text(
              '$kind · ${item['category'] ?? ''}',
              style: const TextStyle(
                color: BenTokens.cyan,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item['address']?.toString() ?? '',
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 11,
              ),
            ),
            Text(
              '${item['lat']}, ${item['lng']}',
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 9,
              ),
            ),
            Text(
              'Bitiş: ${_formatDate(item['ends_at'])}',
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 9,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              children: [
                if (status != 'active')
                  FilledButton.tonal(
                    onPressed: id <= 0 ? null : () => _setStatus(id, 'active'),
                    child: const Text('Yayına al'),
                  ),
                if (status == 'active')
                  OutlinedButton(
                    onPressed: id <= 0 ? null : () => _setStatus(id, 'paused'),
                    child: const Text('Duraklat'),
                  ),
                if (status != 'ended')
                  TextButton(
                    onPressed: id <= 0 ? null : () => _setStatus(id, 'ended'),
                    child: const Text('Sonlandır'),
                  ),
                if (status == 'paused' || status == 'draft')
                  TextButton(
                    onPressed: id <= 0 ? null : () => _setStatus(id, 'draft'),
                    child: const Text('Taslak yap'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
