import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';
import '../features/world/domain/world_map_events_repository_contract.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class AdminWorldEventsScreen extends StatefulWidget {
  const AdminWorldEventsScreen({
    super.key,
    required this.repository,
    this.showBenBottomNav = true,
  });

  final WorldMapEventsRepositoryContract repository;
  final bool showBenBottomNav;

  @override
  State<AdminWorldEventsScreen> createState() => _AdminWorldEventsScreenState();
}

class _AdminWorldEventsScreenState extends State<AdminWorldEventsScreen> {
  static const _statuses = <(String, String)>[
    ('pending', 'İnceleme bekliyor'),
    ('active', 'Yayında'),
    ('rejected', 'Reddedildi'),
    ('cancelled', 'İptal edildi'),
  ];

  String _status = 'pending';
  bool _loading = true;
  int? _updatingId;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.repository.listAdminWorldEvents(
        status: _status,
        limit: 200,
      );
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = const [];
        _error =
            'Etkinlik inceleme listesi alınamadı. Yönetici oturumunu ve API bağlantısını kontrol et.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String?> _askNote({
    required String title,
    required String hint,
  }) async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: BenTokens.panel,
          title: Text(
            title,
            style: const TextStyle(
              color: BenTokens.white,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 500,
            maxLines: 3,
            style: const TextStyle(color: BenTokens.white, fontSize: 12),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: BenTokens.muted, fontSize: 11),
              enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: BenTokens.line),
              ),
              focusedBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: BenTokens.cyan),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              style: FilledButton.styleFrom(
                backgroundColor: BenTokens.cyan,
                foregroundColor: BenTokens.night,
              ),
              child: const Text('Devam et'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _setStatus(
    Map<String, dynamic> event,
    String nextStatus,
  ) async {
    final rawId = event['id'] ?? event['event_id'];
    final id = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (id <= 0 || _updatingId != null) return;

    final isReject = nextStatus == 'rejected';
    final isCancel = nextStatus == 'cancelled';
    final isApproval = nextStatus == 'active';
    final note = await _askNote(
      title: isReject
          ? 'Etkinlik önerisini reddet'
          : isCancel
              ? 'Etkinliği iptal et'
              : 'Etkinliği yayınla',
      hint: isReject
          ? 'Red nedeni (isteğe bağlı)'
          : isCancel
              ? 'İptal notu (isteğe bağlı)'
              : 'İnceleme notu (isteğe bağlı)',
    );
    if (note == null || !mounted) return;

    setState(() {
      _updatingId = id;
      _error = null;
    });
    try {
      await widget.repository.setAdminWorldEventStatus(
        eventId: id,
        status: nextStatus,
        moderationNote: note,
      );
      if (!mounted) return;
      _notice(
        isApproval
            ? 'Etkinlik onaylandı ve harita yayınına alındı.'
            : isReject
                ? 'Etkinlik önerisi reddedildi.'
                : 'Etkinlik iptal edildi.',
      );
      await _load();
    } catch (_) {
      if (!mounted) return;
      _notice('Etkinlik durumu güncellenemedi. Yeniden deneyebilirsin.');
    } finally {
      if (mounted) setState(() => _updatingId = null);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _categoryLabel(String value) => switch (value) {
        'concert' => 'Konser',
        'festival' => 'Festival',
        'meetup' => 'Buluşma',
        'exhibition' => 'Sergi',
        'sports' => 'Spor',
        'walking' => 'Yürüyüş',
        'workshop' => 'Atölye',
        'community' => 'Topluluk',
        _ => 'Diğer',
      };

  String _dateLabel(dynamic value) {
    final raw = value?.toString().trim() ?? '';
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
  Widget build(BuildContext context) {
    return BENPageScaffold(
      showBottomNavigation: widget.showBenBottomNav,
      backgroundColor: BenTokens.night,
      bottomNavigationBar:
          widget.showBenBottomNav ? const BENSecondaryBottomNav() : null,
      appBar: BENAppBar(
        backgroundColor: BenTokens.night,
        title: const Text(
          'BEN WORLD etkinlikleri',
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
                  Icon(
                    Icons.fact_check_outlined,
                    color: BenTokens.cyan,
                    size: 20,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Kullanıcı önerileri incelendikten sonra yayınlanır. Yalnızca onaylanan, henüz bitmemiş etkinlikler BEN WORLD haritasında görünür.',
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
            const SizedBox(height: 13),
            DropdownButtonFormField<String>(
              initialValue: _status,
              dropdownColor: BenTokens.panel,
              style: const TextStyle(color: BenTokens.white, fontSize: 12),
              decoration: InputDecoration(
                labelText: 'İnceleme durumu',
                labelStyle: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 11,
                ),
                filled: true,
                fillColor: BenTokens.panel,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              items: [
                for (final status in _statuses)
                  DropdownMenuItem(
                    value: status.$1,
                    child: Text(status.$2),
                  ),
              ],
              onChanged: _loading || _updatingId != null
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _status = value);
                      _load();
                    },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _statuses.firstWhere((item) => item.$1 == _status).$2,
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  '${_items.length} kayıt',
                  style: const TextStyle(
                    color: BenTokens.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(26),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              _messagePanel(_error!, icon: Icons.wifi_off_rounded)
            else if (_items.isEmpty)
              _messagePanel(
                _status == 'pending'
                    ? 'İnceleme bekleyen etkinlik önerisi bulunmuyor.'
                    : 'Bu durumda görüntülenecek etkinlik bulunmuyor.',
                icon: Icons.event_busy_outlined,
              )
            else
              for (final item in _items) _eventCard(item),
          ],
        ),
      ),
    );
  }

  Widget _eventCard(Map<String, dynamic> event) {
    final rawId = event['id'] ?? event['event_id'];
    final id = int.tryParse(rawId?.toString() ?? '') ?? 0;
    final title = event['title']?.toString() ?? 'Başlıksız etkinlik';
    final category = _categoryLabel(event['category']?.toString() ?? '');
    final location = event['location_name']?.toString() ?? '';
    final organizer = event['organizer_username']?.toString() ?? 'Bilinmiyor';
    final status = event['status']?.toString() ?? _status;
    final going = int.tryParse(event['going_count']?.toString() ?? '') ?? 0;
    final interested =
        int.tryParse(event['interested_count']?.toString() ?? '') ?? 0;
    final capacity = event['capacity'] == null
        ? null
        : int.tryParse(event['capacity'].toString());
    final note = event['moderation_note']?.toString().trim() ?? '';
    final busy = id > 0 && _updatingId == id;

    return Card(
      color: BenTokens.panel,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(color: BenTokens.line.withValues(alpha: .8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.event_available_rounded,
                  color: BenTokens.cyan,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                _statusChip(status),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              '$category · Düzenleyen @$organizer',
              style: const TextStyle(
                color: BenTokens.cyan,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            _infoLine(Icons.place_outlined, location),
            _infoLine(
              Icons.calendar_month_outlined,
              'Başlangıç · ${_dateLabel(event['starts_at'])}',
            ),
            _infoLine(
              Icons.schedule_rounded,
              'Bitiş · ${_dateLabel(event['ends_at'])}',
            ),
            _infoLine(
              Icons.people_alt_outlined,
              capacity == null
                  ? '$going katılımcı · $interested ilgili'
                  : '$going / $capacity katılımcı · $interested ilgili',
            ),
            if (event['description']?.toString().trim().isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Text(
                event['description'].toString(),
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
            if (note.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(
                'Önceki inceleme notu: $note',
                style: const TextStyle(
                  color: BenTokens.gold,
                  fontSize: 10,
                  height: 1.35,
                ),
              ),
            ],
            if (status == 'pending' || status == 'active') ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (status == 'pending')
                    FilledButton.tonal(
                      onPressed: busy || _updatingId != null || id <= 0
                          ? null
                          : () => _setStatus(event, 'active'),
                      style: FilledButton.styleFrom(
                        foregroundColor: BenTokens.night,
                        backgroundColor: BenTokens.cyan,
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Yayına al'),
                    ),
                  if (status == 'pending')
                    OutlinedButton(
                      onPressed: _updatingId != null || id <= 0
                          ? null
                          : () => _setStatus(event, 'rejected'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: BenTokens.redBright,
                        side: BorderSide(
                          color: BenTokens.redBright.withValues(alpha: .45),
                        ),
                      ),
                      child: const Text('Reddet'),
                    ),
                  if (status == 'active')
                    OutlinedButton(
                      onPressed: _updatingId != null || id <= 0
                          ? null
                          : () => _setStatus(event, 'cancelled'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: BenTokens.gold,
                        side: BorderSide(
                          color: BenTokens.gold.withValues(alpha: .45),
                        ),
                      ),
                      child: const Text('Etkinliği iptal et'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String status) {
    final (label, color) = switch (status) {
      'active' => ('Yayında', BenTokens.success),
      'rejected' => ('Reddedildi', BenTokens.redBright),
      'cancelled' => ('İptal edildi', BenTokens.muted),
      _ => ('Bekliyor', BenTokens.gold),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: .25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _infoLine(IconData icon, String value) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 14, color: BenTokens.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                value.isEmpty ? 'Belirtilmedi' : value,
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 10,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _messagePanel(String message, {required IconData icon}) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: BenTokens.line),
        ),
        child: Row(
          children: [
            Icon(icon, color: BenTokens.muted, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
}
