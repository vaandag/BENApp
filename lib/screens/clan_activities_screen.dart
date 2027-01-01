import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';

class ClanActivitiesPanel extends StatefulWidget {
  const ClanActivitiesPanel({
    super.key,
    required this.repository,
    required this.clanId,
    required this.isManager,
  });

  final SocialRepositoryContract repository;
  final int clanId;
  final bool isManager;

  @override
  State<ClanActivitiesPanel> createState() => _ClanActivitiesPanelState();
}

class _ClanActivitiesPanelState extends State<ClanActivitiesPanel> {
  List<Map<String, dynamic>> _events = const [];
  List<Map<String, dynamic>> _missions = const [];
  bool _loading = true;
  bool _creating = false;
  bool _showEvents = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final result = await widget.repository.getClanActivities(widget.clanId);
      if (!mounted) return;
      setState(() {
        _events = _asRows(result['events']);
        _missions = _asRows(result['missions']);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _activityError(error);
      });
    }
  }

  Future<void> _create() async {
    if (_creating) return;
    final values = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _showEvents ? const _CreateEventSheet() : const _CreateMissionSheet(),
    );
    if (values == null || !mounted) return;
    setState(() => _creating = true);
    try {
      if (_showEvents) {
        await widget.repository.createClanEvent(
          clanId: widget.clanId,
          title: values['title'] as String,
          description: values['description'] as String,
          locationName: values['location_name'] as String,
          latitude: values['latitude'] as double,
          longitude: values['longitude'] as double,
          startsAt: values['starts_at'] as DateTime,
          endsAt: values['ends_at'] as DateTime,
          capacity: values['capacity'] as int?,
        );
      } else {
        await widget.repository.createClanMission(
          clanId: widget.clanId,
          title: values['title'] as String,
          description: values['description'] as String,
          targetCount: values['target_count'] as int,
          endsAt: values['ends_at'] as DateTime,
          locationName: values['location_name'] as String?,
          latitude: values['latitude'] as double?,
          longitude: values['longitude'] as double?,
        );
      }
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_showEvents ? 'Etkinlik oluşturuldu.' : 'Ortak görev oluşturuldu.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_activityError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _rsvp(Map<String, dynamic> event, String status) async {
    try {
      await widget.repository.updateClanEventRsvp(
        clanId: widget.clanId,
        eventId: _toInt(event['id']),
        status: status,
      );
      await _load(silent: true);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _markAttended(Map<String, dynamic> event, int userId) async {
    try {
      await widget.repository.markClanEventAttended(
        clanId: widget.clanId,
        eventId: _toInt(event['id']),
        userId: userId,
      );
      await _load(silent: true);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _cancelEvent(Map<String, dynamic> event) async {
    if (!await _confirm('Etkinlik iptal edilsin mi?', 'Etkinlik katılımcılara kapatılacak.')) return;
    try {
      await widget.repository.cancelClanEvent(
        clanId: widget.clanId,
        eventId: _toInt(event['id']),
      );
      await _load(silent: true);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _contribute(Map<String, dynamic> mission) async {
    double? latitude;
    double? longitude;
    double? accuracy;
    if (mission['latitude'] != null && mission['longitude'] != null) {
      final result = await LocationService().getCurrent(context);
      final snapshot = result.snapshot;
      if (snapshot == null || !mounted) return;
      latitude = snapshot.latLng.latitude;
      longitude = snapshot.latLng.longitude;
      accuracy = snapshot.accuracy;
    }
    try {
      await widget.repository.contributeToClanMission(
        clanId: widget.clanId,
        missionId: _toInt(mission['id']),
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
      );
      await _load(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Katkın ortak görev ilerlemesine eklendi.')),
        );
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _cancelMission(Map<String, dynamic> mission) async {
    if (!await _confirm('Görev iptal edilsin mi?', 'Görev artık katkı kabul etmeyecek.')) return;
    try {
      await widget.repository.cancelClanMission(
        clanId: widget.clanId,
        missionId: _toInt(mission['id']),
      );
      await _load(silent: true);
    } catch (error) {
      _showError(error);
    }
  }

  Future<bool> _confirm(String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: BenTokens.panel,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Onayla')),
        ],
      ),
    );
    return result == true && mounted;
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_activityError(error))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = AuthService.currentUser?.id ?? 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: BenTokens.panel,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: BenTokens.cyan.withValues(alpha: .15)),
                  ),
                  child: Row(
                    children: [
                      _ModeChip(
                        label: 'Etkinlikler',
                        icon: Icons.location_on_outlined,
                        selected: _showEvents,
                        onTap: () => setState(() => _showEvents = true),
                      ),
                      _ModeChip(
                        label: 'Ortak görevler',
                        icon: Icons.flag_outlined,
                        selected: !_showEvents,
                        onTap: () => setState(() => _showEvents = false),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _creating || (!_showEvents && !widget.isManager) ? null : _create,
                style: FilledButton.styleFrom(
                  backgroundColor: BenTokens.cyan.withValues(alpha: .16),
                  foregroundColor: BenTokens.cyan,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: BenTokens.cyan.withValues(alpha: .25)),
                  ),
                ),
                child: _creating
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_showEvents ? Icons.add_location_alt_outlined : Icons.add_task_rounded, size: 16),
                          const SizedBox(width: 5),
                          Text(_showEvents ? 'Oluştur' : 'Görev ekle', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
                        ],
                      ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: BenTokens.cyan))
              : _error != null
                  ? _ActivityError(message: _error!, onRetry: _load)
                  : RefreshIndicator(
                      color: BenTokens.cyan,
                      backgroundColor: BenTokens.panel,
                      onRefresh: _load,
                      child: _showEvents
                          ? _events.isEmpty
                              ? const _ActivityEmpty(
                                  icon: Icons.place_outlined,
                                  title: 'Henüz buluşma yok',
                                  message: 'Klanın ilk konumlu etkinliğini oluşturup birlikte plan yapın.',
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 26),
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  itemCount: _events.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                                  itemBuilder: (context, index) {
                                    final event = _events[index];
                                    final canCancel = widget.isManager || _toInt(event['created_by']) == currentUserId;
                                    return _EventCard(
                                      event: event,
                                      isManager: widget.isManager,
                                      canCancel: canCancel,
                                      onRsvp: (value) => _rsvp(event, value),
                                      onCancel: () => _cancelEvent(event),
                                      onMarkAttended: (userId) => _markAttended(event, userId),
                                    );
                                  },
                                )
                          : _missions.isEmpty
                              ? const _ActivityEmpty(
                                  icon: Icons.flag_outlined,
                                  title: 'Henüz ortak görev yok',
                                  message: 'Klan yöneticileri tüm üyelerin katkısıyla tamamlanacak bir hedef oluşturabilir.',
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 26),
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  itemCount: _missions.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                                  itemBuilder: (context, index) => _MissionCard(
                                    mission: _missions[index],
                                    isManager: widget.isManager,
                                    onContribute: () => _contribute(_missions[index]),
                                    onCancel: () => _cancelMission(_missions[index]),
                                  ),
                                ),
                    ),
        ),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: BoxDecoration(
              color: selected ? BenTokens.cyan.withValues(alpha: .14) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: selected ? BenTokens.cyan : Colors.white54),
                const SizedBox(width: 5),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: selected ? BenTokens.cyan : Colors.white60, fontSize: 9, fontWeight: FontWeight.w900))),
              ],
            ),
          ),
        ),
      );
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.isManager,
    required this.canCancel,
    required this.onRsvp,
    required this.onCancel,
    required this.onMarkAttended,
  });

  final Map<String, dynamic> event;
  final bool isManager;
  final bool canCancel;
  final ValueChanged<String> onRsvp;
  final VoidCallback onCancel;
  final ValueChanged<int> onMarkAttended;

  @override
  Widget build(BuildContext context) {
    final start = _parseDate(event['starts_at']);
    final end = _parseDate(event['ends_at']);
    final status = event['viewer_status']?.toString();
    final attendees = _asRows(event['attendees']);
    final started = start != null && !start.isAfter(DateTime.now());
    final going = _toInt(event['going_count']);
    final capacity = event['capacity'] == null ? null : _toInt(event['capacity']);
    final attended = _toInt(event['attended_count']);

    return _ActivityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 43,
                height: 46,
                decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(start == null ? '—' : _monthName(start.month), style: const TextStyle(color: BenTokens.cyan, fontSize: 8, fontWeight: FontWeight.w900)),
                    Text(start == null ? '–' : start.day.toString(), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event['title']?.toString() ?? 'Klan etkinliği', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(start == null ? 'Tarih belirlenmedi' : _formatDate(start) + ' · ' + _formatTime(start) + (end == null ? '' : '–' + _formatTime(end)), style: const TextStyle(color: Colors.white60, fontSize: 9, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              if (canCancel)
                IconButton(onPressed: onCancel, tooltip: 'Etkinliği iptal et', visualDensity: VisualDensity.compact, icon: const Icon(Icons.more_horiz_rounded, color: Colors.white54)),
            ],
          ),
          if ((event['description']?.toString() ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 9),
            Text(event['description'].toString(), style: const TextStyle(color: Colors.white70, fontSize: 10, height: 1.4)),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.place_outlined, color: BenTokens.cyan, size: 16),
              const SizedBox(width: 5),
              Expanded(child: Text(event['location_name']?.toString() ?? 'Buluşma noktası', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
              const Icon(Icons.map_outlined, color: BenTokens.cyan, size: 14),
              const SizedBox(width: 4),
              const Text('Konum kaydedildi', style: TextStyle(color: BenTokens.cyan, fontSize: 8, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              const Icon(Icons.people_alt_outlined, color: Colors.white54, size: 14),
              const SizedBox(width: 5),
              Text(capacity == null ? going.toString() + ' katılımcı' : going.toString() + ' / ' + capacity.toString() + ' kişi', style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
              const Spacer(),
              if (attended > 0) Text(attended.toString() + ' katılım onaylandı', style: const TextStyle(color: BenTokens.cyan, fontSize: 8, fontWeight: FontWeight.w800)),
            ],
          ),
          if (isManager && started) ...[
            const SizedBox(height: 9),
            const Divider(color: Colors.white12, height: 1),
            const SizedBox(height: 5),
            for (final person in attendees.where((row) => row['status'] == 'going'))
              Row(
                children: [
                  Expanded(child: Text('@' + (person['username']?.toString() ?? 'üye'), style: const TextStyle(color: Colors.white70, fontSize: 9))),
                  TextButton(
                    onPressed: () => onMarkAttended(_toInt(person['user_id'])),
                    child: const Text('Katıldı', style: TextStyle(color: BenTokens.cyan, fontSize: 9, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
          ],
          const SizedBox(height: 10),
          if (!started)
            Wrap(
              spacing: 7,
              children: [
                _ActionChip(label: 'Katılacağım', selected: status == 'going', onTap: () => onRsvp(status == 'going' ? 'cancel' : 'going')),
                _ActionChip(label: 'İlgileniyorum', selected: status == 'interested', onTap: () => onRsvp(status == 'interested' ? 'cancel' : 'interested')),
              ],
            )
          else
            Text(attended > 0 ? 'Etkinlik başladı · katılımlar yönetici tarafından onaylanabilir.' : 'Etkinlik başladı.', style: const TextStyle(color: Colors.white54, fontSize: 9)),
        ],
      ),
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({required this.mission, required this.isManager, required this.onContribute, required this.onCancel});
  final Map<String, dynamic> mission;
  final bool isManager;
  final VoidCallback onContribute;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final progress = _toInt(mission['progress_count']);
    final target = _toInt(mission['target_count']);
    final ratio = target <= 0 ? 0.0 : (progress / target).clamp(0.0, 1.0);
    final status = mission['status']?.toString() ?? 'active';
    final active = status == 'active';
    final contributed = mission['viewer_contributed'] == true;
    final location = mission['location_name']?.toString() ?? '';

    return _ActivityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.flag_outlined, color: BenTokens.cyan, size: 19),
              const SizedBox(width: 8),
              Expanded(child: Text(mission['title']?.toString() ?? 'Ortak görev', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900))),
              if (isManager && active) IconButton(onPressed: onCancel, tooltip: 'Görevi iptal et', visualDensity: VisualDensity.compact, icon: const Icon(Icons.more_horiz_rounded, color: Colors.white54)),
            ],
          ),
          if ((mission['description']?.toString() ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(mission['description'].toString(), style: const TextStyle(color: Colors.white70, fontSize: 10, height: 1.4)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: ratio, minHeight: 7, backgroundColor: Colors.white12, valueColor: const AlwaysStoppedAnimation<Color>(BenTokens.cyan)))),
              const SizedBox(width: 10),
              Text(progress.toString() + ' / ' + target.toString(), style: const TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, color: Colors.white54, size: 13),
              const SizedBox(width: 5),
              Expanded(child: Text('Son gün: ' + _formatDate(_parseDate(mission['ends_at']) ?? DateTime.now()), style: const TextStyle(color: Colors.white60, fontSize: 9))),
              Text(_missionStatus(status), style: TextStyle(color: status == 'completed' ? BenTokens.cyan : Colors.white54, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .7)),
            ],
          ),
          if (location.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.location_on_outlined, color: BenTokens.cyan, size: 14),
              const SizedBox(width: 5),
              Expanded(child: Text(location, style: const TextStyle(color: Colors.white70, fontSize: 9))),
              const Text('250 m hedef alanı', style: TextStyle(color: BenTokens.cyan, fontSize: 8, fontWeight: FontWeight.w800)),
            ]),
          ],
          if (active) ...[
            const SizedBox(height: 11),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: contributed ? null : onContribute,
                icon: Icon(contributed ? Icons.check_rounded : Icons.add_task_rounded, size: 15),
                label: Text(contributed ? 'Katkın kaydedildi' : 'Göreve katkı sağla', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
                style: FilledButton.styleFrom(
                  backgroundColor: contributed ? Colors.white10 : BenTokens.cyan.withValues(alpha: .16),
                  foregroundColor: contributed ? Colors.white54 : BenTokens.cyan,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11), side: BorderSide(color: contributed ? Colors.white12 : BenTokens.cyan.withValues(alpha: .25))),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? BenTokens.cyan.withValues(alpha: .16) : Colors.white.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? BenTokens.cyan.withValues(alpha: .4) : Colors.white12),
          ),
          child: Text(label, style: TextStyle(color: selected ? BenTokens.cyan : Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
        ),
      );
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: BenTokens.panel, borderRadius: BorderRadius.circular(17), border: Border.all(color: BenTokens.cyan.withValues(alpha: .14))),
        child: child,
      );
}

class _CreateEventSheet extends StatefulWidget {
  const _CreateEventSheet();

  @override
  State<_CreateEventSheet> createState() => _CreateEventSheetState();
}

class _CreateEventSheetState extends State<_CreateEventSheet> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();
  final _capacity = TextEditingController();
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  DateTime _end = DateTime.now().add(const Duration(days: 1, hours: 2));
  double? _lat;
  double? _lng;
  bool _locating = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _location.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final result = await LocationService().getCurrent(context);
      if (result.snapshot != null && mounted) {
        setState(() {
          _lat = result.snapshot!.latLng.latitude;
          _lng = result.snapshot!.latLng.longitude;
        });
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickStart() async {
    final value = await _pickDateTime(context, _start);
    if (value != null && mounted) {
      setState(() {
        _start = value;
        if (!_end.isAfter(value)) _end = value.add(const Duration(hours: 2));
      });
    }
  }

  Future<void> _pickEnd() async {
    final value = await _pickDateTime(context, _end);
    if (value != null && mounted) setState(() => _end = value);
  }

  void _submit() {
    final capacity = int.tryParse(_capacity.text.trim());
    if (_title.text.trim().runes.length < 3 ||
        _location.text.trim().runes.length < 2 ||
        _lat == null || _lng == null || !_end.isAfter(_start) ||
        (_capacity.text.trim().isNotEmpty && (capacity == null || capacity < 2 || capacity > 500))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Başlık, buluşma yeri, konum ve zamanı kontrol et.')));
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'location_name': _location.text.trim(),
      'latitude': _lat!,
      'longitude': _lng!,
      'starts_at': _start,
      'ends_at': _end,
      'capacity': capacity,
    });
  }

  @override
  Widget build(BuildContext context) => _ActivitySheet(
        title: 'Yeni klan etkinliği',
        subtitle: 'Buluşma noktasını kaydet; etkinlik katılımcıları burada buluşsun.',
        onSubmit: _submit,
        submitLabel: 'Etkinliği oluştur',
        children: [
          _FormField(controller: _title, label: 'Etkinlik adı', hint: 'Örn. Sahil fotoğraf yürüyüşü', maxLength: 70),
          _FormField(controller: _description, label: 'Açıklama', hint: 'Buluşma planı ve detayları', maxLength: 500, maxLines: 3),
          _FormField(controller: _location, label: 'Buluşma yeri', hint: 'Örn. Galata Kulesi önü', maxLength: 140),
          OutlinedButton.icon(
            onPressed: _locating ? null : _locate,
            icon: _locating ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded, size: 16),
            label: Text(_lat == null ? 'Mevcut konumumu ekle' : 'Konum eklendi · ' + _lat!.toStringAsFixed(4) + ', ' + _lng!.toStringAsFixed(4)),
            style: OutlinedButton.styleFrom(foregroundColor: BenTokens.cyan, side: BorderSide(color: BenTokens.cyan.withValues(alpha: .3))),
          ),
          _DateChoice(label: 'Başlangıç', value: _start, onTap: _pickStart),
          _DateChoice(label: 'Bitiş', value: _end, onTap: _pickEnd),
          _FormField(controller: _capacity, label: 'Katılımcı sınırı (isteğe bağlı)', hint: 'Boş bırak: sınırsız', keyboardType: TextInputType.number),
        ],
      );
}

class _CreateMissionSheet extends StatefulWidget {
  const _CreateMissionSheet();

  @override
  State<_CreateMissionSheet> createState() => _CreateMissionSheetState();
}

class _CreateMissionSheetState extends State<_CreateMissionSheet> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _target = TextEditingController(text: '3');
  final _location = TextEditingController();
  DateTime _end = DateTime.now().add(const Duration(days: 7));
  double? _lat;
  double? _lng;
  bool _locating = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _target.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final result = await LocationService().getCurrent(context);
      if (result.snapshot != null && mounted) {
        setState(() {
          _lat = result.snapshot!.latLng.latitude;
          _lng = result.snapshot!.latLng.longitude;
        });
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickEnd() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _end,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.dark(primary: BenTokens.cyan, surface: BenTokens.panel)),
        child: child!,
      ),
    );
    if (value != null && mounted) setState(() => _end = DateTime(value.year, value.month, value.day, 23, 59));
  }

  void _submit() {
    final target = int.tryParse(_target.text.trim());
    if (_title.text.trim().runes.length < 3 || target == null || target < 2 || target > 500 ||
        ((_lat == null) != _location.text.trim().isEmpty) ||
        (_lat != null && _location.text.trim().runes.length < 2)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev adı, üye hedefi ve konum bilgisini kontrol et.')));
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'target_count': target,
      'ends_at': _end,
      'location_name': _lat == null ? null : _location.text.trim(),
      'latitude': _lat,
      'longitude': _lng,
    });
  }

  @override
  Widget build(BuildContext context) => _ActivitySheet(
        title: 'Ortak görev oluştur',
        subtitle: 'Hedef, farklı üyelerin tekil katkılarıyla tamamlanır.',
        onSubmit: _submit,
        submitLabel: 'Görevi oluştur',
        children: [
          _FormField(controller: _title, label: 'Görev adı', hint: 'Örn. Birlikte yeni bir semt keşfet', maxLength: 70),
          _FormField(controller: _description, label: 'Görev açıklaması', hint: 'Klanın tamamlayacağı hedef', maxLength: 500, maxLines: 3),
          _FormField(controller: _target, label: 'Gerekli üye katkısı', hint: 'En az 2 üye', keyboardType: TextInputType.number),
          _DateChoice(label: 'Son katılım tarihi', value: _end, onTap: _pickEnd, dateOnly: true),
          _FormField(controller: _location, label: 'Konum hedefi (isteğe bağlı)', hint: 'Örn. Moda sahili', maxLength: 140),
          OutlinedButton.icon(
            onPressed: _locating ? null : _locate,
            icon: _locating ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded, size: 16),
            label: Text(_lat == null ? 'Mevcut konumu görev hedefi yap' : 'Konum hedefi eklendi'),
            style: OutlinedButton.styleFrom(foregroundColor: BenTokens.cyan, side: BorderSide(color: BenTokens.cyan.withValues(alpha: .3))),
          ),
          const Text('Konum hedefi eklenirse katkı için noktanın 250 metre yakınında olmalısın. Hassas koordinatın görev kaydında saklanmaz.', style: TextStyle(color: Colors.white54, fontSize: 9)),
        ],
      );
}

class _ActivitySheet extends StatelessWidget {
  const _ActivitySheet({required this.title, required this.subtitle, required this.children, required this.onSubmit, required this.submitLabel});
  final String title;
  final String subtitle;
  final List<Widget> children;
  final VoidCallback onSubmit;
  final String submitLabel;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: BenTokens.night,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(BenTokens.radiusLg),
          ),
          border: Border(
            top: BorderSide(color: BenTokens.cyan.withValues(alpha: .33)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(17, 16, 17, 18 + MediaQuery.viewInsetsOf(context).bottom),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
                  const SizedBox(height: 16),
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 10, height: 1.4)),
                  const SizedBox(height: 15),
                  ...children.expand((child) => [child, const SizedBox(height: 10)]),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onSubmit,
                      style: FilledButton.styleFrom(backgroundColor: BenTokens.cyan, foregroundColor: BenTokens.night, padding: const EdgeInsets.symmetric(vertical: 13)),
                      child: Text(submitLabel, style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _FormField extends StatelessWidget {
  const _FormField({required this.controller, required this.label, required this.hint, this.maxLength, this.maxLines = 1, this.keyboardType});
  final TextEditingController controller;
  final String label;
  final String hint;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          TextField(
            controller: controller,
            maxLength: maxLength,
            maxLines: maxLines,
            keyboardType: keyboardType,
            style: const TextStyle(color: Colors.white, fontSize: 12),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: Colors.white30, fontSize: 10),
              counterStyle: const TextStyle(color: Colors.white30, fontSize: 8),
              filled: true,
              fillColor: BenTokens.panel,
              contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: BenTokens.cyan.withValues(alpha: .12))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: BenTokens.cyan.withValues(alpha: .12))),
            ),
          ),
        ],
      );
}

class _DateChoice extends StatelessWidget {
  const _DateChoice({required this.label, required this.value, required this.onTap, this.dateOnly = false});
  final String label;
  final DateTime value;
  final VoidCallback onTap;
  final bool dateOnly;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
          decoration: BoxDecoration(color: BenTokens.panel, borderRadius: BorderRadius.circular(11), border: Border.all(color: BenTokens.cyan.withValues(alpha: .12))),
          child: Row(
            children: [
              const Icon(Icons.calendar_month_outlined, color: BenTokens.cyan, size: 16),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))),
              Text(dateOnly ? _formatDate(value) : _formatDate(value) + ' · ' + _formatTime(value), style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
              const Icon(Icons.chevron_right_rounded, color: Colors.white54, size: 16),
            ],
          ),
        ),
      );
}

class _ActivityError extends StatelessWidget {
  const _ActivityError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 65),
          const Icon(Icons.cloud_off_outlined, color: Colors.white38, size: 30),
          const SizedBox(height: 10),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 25), child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 10))),
          Center(child: TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('Tekrar dene'))),
        ],
      );
}

class _ActivityEmpty extends StatelessWidget {
  const _ActivityEmpty({required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(30, 48, 30, 26),
        children: [
          Icon(icon, color: BenTokens.cyan.withValues(alpha: .7), size: 36),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 10, height: 1.5)),
        ],
      );
}

Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: initial.isBefore(now) ? now : initial,
    firstDate: now,
    lastDate: now.add(const Duration(days: 180)),
    builder: (context, child) => Theme(
      data: Theme.of(context).copyWith(colorScheme: const ColorScheme.dark(primary: BenTokens.cyan, surface: BenTokens.panel)),
      child: child!,
    ),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
    builder: (context, child) => Theme(
      data: Theme.of(context).copyWith(colorScheme: const ColorScheme.dark(primary: BenTokens.cyan, surface: BenTokens.panel)),
      child: child!,
    ),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

List<Map<String, dynamic>> _asRows(dynamic value) => value is List
    ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
    : <Map<String, dynamic>>[];

DateTime? _parseDate(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  var raw = value.trim().replaceFirst(' ', 'T');
  if (!raw.endsWith('Z') && !RegExp(r'[+-]\d\d:?\d\d$').hasMatch(raw)) raw = raw + 'Z';
  return DateTime.tryParse(raw)?.toLocal();
}

String _formatDate(DateTime date) => date.day.toString().padLeft(2, '0') + '.' + date.month.toString().padLeft(2, '0') + '.' + date.year.toString();
String _formatTime(DateTime date) => date.hour.toString().padLeft(2, '0') + ':' + date.minute.toString().padLeft(2, '0');
String _monthName(int month) => const ['OCA', 'ŞUB', 'MAR', 'NİS', 'MAY', 'HAZ', 'TEM', 'AĞU', 'EYL', 'EKİ', 'KAS', 'ARA'][month - 1];
String _missionStatus(String status) => status == 'completed' ? 'TAMAMLANDI' : status == 'expired' ? 'SÜRESİ DOLDU' : status == 'cancelled' ? 'İPTAL' : 'AKTİF';
int _toInt(dynamic value) => value is int ? value : int.tryParse('$value') ?? 0;
String _activityError(Object error) {
  final text = error.toString().replaceFirst('Exception: ', '').trim();
  return text.length > 200 ? text.substring(0, 197) + '...' : text;
}
