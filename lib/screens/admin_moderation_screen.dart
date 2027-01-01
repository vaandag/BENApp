import 'dart:async';
import 'dart:convert';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../core/theme/app_tokens.dart';
import 'package:video_player/video_player.dart';

import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import 'admin_announcement_history_screen.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import 'admin_map_ads_screen.dart';

class AdminModerationScreen extends StatefulWidget {
  final TrustRepositoryContract trustRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldPlaceSearchRepositoryContract? placeSearchRepository;
  final bool showBenBottomNav;

  const AdminModerationScreen({
    super.key,
    required this.trustRepository,
    required this.connectRepository,
    this.placeSearchRepository,
    this.showBenBottomNav = true,
  });

  @override
  State<AdminModerationScreen> createState() => _AdminModerationScreenState();
}

class _AdminModerationScreenState extends State<AdminModerationScreen> {
  String _section = 'reports';
  String _status = 'open';
  String _mediaStatus = 'review';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  bool _sendingAnnouncement = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = _section == 'reports'
          ? await widget.trustRepository.listReports(status: _status)
          : await widget.trustRepository.listMediaModeration(status: _mediaStatus);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
        _items = [];
      });
    }
  }

  Future<void> _composeAnnouncement() async {
    final draft = await showDialog<_AnnouncementDraft>(
      context: context,
      builder: (_) => _AdminAnnouncementComposer(repository: widget.trustRepository),
    );
    if (draft == null || !mounted) return;

    final audienceLabel = draft.audience == 'all'
        ? 'Tüm kullanıcılar'
        : '@${draft.recipient?['username'] ?? 'seçilen kullanıcı'}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Duyuruyu onayla'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Alıcı: $audienceLabel',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(draft.title,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(draft.body),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Düzenle'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Gönder'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _sendingAnnouncement = true);
    try {
      final result = await widget.connectRepository.sendAdminAnnouncement(
        audience: draft.audience,
        targetUserId: draft.audience == 'user'
            ? int.tryParse('${draft.recipient?['id'] ?? ''}')
            : null,
        title: draft.title,
        body: draft.body,
      );
      final sent = int.tryParse('${result['recipient_count'] ?? 0}') ?? 0;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Duyuru $sent kullanıcıya gönderildi.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Duyuru gönderilemedi: $error')),
      );
    } finally {
      if (mounted) setState(() => _sendingAnnouncement = false);
    }
  }

  Future<void> _resolve(int id, String status) async {
    try {
      await widget.trustRepository.resolveReport(reportId: id, status: status);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Şikâyet güncellenemedi: $error')),
      );
    }
  }

  Future<void> _resolveMediaReview(String filename, String status) async {
    try {
      await widget.trustRepository.resolveMediaModeration(
        filename: filename,
        status: status,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'Medya onaylandı. Kullanıcı aynı paylaşımı tekrar yükleyebilir.'
                : 'Medya reddedildi ve karantinadan silindi.',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Medya incelemesi güncellenemedi: $error')),
      );
    }
  }

  Widget _buildMediaReviewCard(Map<String, dynamic> item) {
    final filename = '${item['filename'] ?? ''}';
    final username = '${item['username'] ?? 'Silinmiş kullanıcı'}';
    final mime = '${item['mime'] ?? ''}';
    final categories = () {
      final raw = item['categories'];
      if (raw is List) return raw.map((value) => '$value').toList();
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) return decoded.map((value) => '$value').toList();
        } catch (_) {
          return <String>[];
        }
      }
      return <String>[];
    }();
    final preview = _mediaStatus == 'review' && filename.isNotEmpty
        ? widget.trustRepository.resolveMediaModerationPreview(filename)
        : null;
    final isVideo = mime.startsWith('video/');
    final canResolve = _mediaStatus == 'review' && filename.isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isVideo ? 'Video incelemesi' : 'Fotoğraf incelemesi',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                Text('@$username'),
              ],
            ),
            const SizedBox(height: 10),
            if (preview != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: isVideo
                    ? _AdminModerationVideoPreview(
                        uri: preview.uri,
                        headers: preview.headers,
                      )
                    : Image.network(
                        preview.uri.toString(),
                        headers: preview.headers,
                        width: double.infinity,
                        height: 220,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const SizedBox(
                          height: 140,
                          child: Center(
                            child: Text('Güvenli medya önizlemesi yüklenemedi.'),
                          ),
                        ),
                      ),
              ),
            const SizedBox(height: 10),
            Text('Dosya türü: $mime'),
            if (categories.isNotEmpty)
              Text('İşaretlenen alan: ${categories.join(', ')}'),
            if ('${item['provider'] ?? ''}'.isNotEmpty)
              Text('Kontrol: ${item['provider']}'),
            if (item['moderated_at'] != null)
              Text(
                'İnceleme zamanı: ${item['moderated_at']}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (canResolve) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => _resolveMediaReview(filename, 'approved'),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Onayla ve yayınlanabilir yap'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _resolveMediaReview(filename, 'rejected'),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reddet'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _targetLabel(Map<String, dynamic> report) {
    final type = '${report['target_type'] ?? ''}';
    final id = '${report['target_id'] ?? ''}';
    final label = switch (type) {
      'user' => 'Kullanıcı',
      'memory' => 'Anı',
      'comment' => 'Yorum',
      'live' => 'Canlı yayın',
      'world_event' => 'BEN WORLD etkinliği',
      'world_event_chat_message' => 'Etkinlik sohbet mesajı',
      _ => 'İçerik',
    };
    return '$label #$id';
  }

  String _reasonLabel(String reason) => switch (reason) {
        'spam' => 'Spam',
        'harassment' => 'Taciz / zorbalık',
        'hate' => 'Nefret söylemi',
        'nudity' => 'Çıplaklık / cinsel içerik',
        'violence' => 'Şiddet',
        'self_harm' => 'Kendine zarar verme',
        'false_information' => 'Yanlış bilgi',
        'copyright' => 'Telif hakkı',
        _ => 'Diğer',
      };

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      showBottomNavigation: widget.showBenBottomNav,
      bottomNavigationBar: widget.showBenBottomNav ? const BENSecondaryBottomNav() : null,
      appBar: BENAppBar(
        title: const Text('İçerik moderasyonu',
            style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          if (widget.showBenBottomNav)
            IconButton(
              tooltip: 'Harita reklamları',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AdminMapAdsScreen(
                    repository: widget.connectRepository,
                    placeSearchRepository: widget.placeSearchRepository,
                  ),
                ),
              ),
              icon: const Icon(Icons.place_rounded),
            ),
          if (widget.showBenBottomNav)
            IconButton(
              tooltip: 'Duyuru geçmişi',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AdminAnnouncementHistoryScreen(
                    repository: widget.connectRepository,
                  ),
                ),
              ),
              icon: const Icon(Icons.history_rounded),
            ),
          IconButton(
            tooltip: 'Duyuru gönder',
            onPressed: _sendingAnnouncement ? null : _composeAnnouncement,
            icon: const Icon(Icons.campaign_outlined),
          ),
          IconButton(
            tooltip: 'Yenile',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'reports', label: Text('Şikâyetler')),
                ButtonSegment(value: 'media', label: Text('Görsel / video')),
              ],
              selected: {_section},
              onSelectionChanged: (values) {
                setState(() {
                  _section = values.first;
                  _status = 'open';
                  _mediaStatus = 'review';
                });
                _load();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<String>(
              segments: _section == 'reports'
                  ? const [
                      ButtonSegment(value: 'open', label: Text('Açık')),
                      ButtonSegment(value: 'resolved', label: Text('Çözüldü')),
                      ButtonSegment(value: 'rejected', label: Text('Reddedildi')),
                    ]
                  : const [
                      ButtonSegment(value: 'review', label: Text('İnceleme bekliyor')),
                      ButtonSegment(value: 'approved', label: Text('Onaylandı')),
                      ButtonSegment(value: 'rejected', label: Text('Reddedildi')),
                    ],
              selected: {_section == 'reports' ? _status : _mediaStatus},
              onSelectionChanged: (values) {
                setState(() {
                  if (_section == 'reports') {
                    _status = values.first;
                  } else {
                    _mediaStatus = values.first;
                  }
                });
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_outline, size: 36),
                              const SizedBox(height: 10),
                              Text(
                                _section == 'reports'
                                    ? 'Şikâyet kayıtları yüklenemedi.'
                                    : 'Medya inceleme kuyruğu yüklenemedi.',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 6),
                              Text(_error!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Tekrar dene'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _items.isEmpty
                        ? Center(
                            child: Text(
                              _section == 'reports'
                                  ? (_status == 'open' ? 'Bekleyen şikâyet yok.' : 'Bu bölümde kayıt yok.')
                                  : (_mediaStatus == 'review' ? 'İnceleme bekleyen medya yok.' : 'Bu bölümde medya kaydı yok.'),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                              itemCount: _items.length,
                              itemBuilder: (context, index) {
                                final report = _items[index];
                                if (_section == 'media') {
                                  return _buildMediaReviewCard(report);
                                }
                                final id = int.tryParse('${report['id']}') ?? 0;
                                final reporter =
                                    '${report['reporter_username'] ?? 'Silinmiş kullanıcı'}';
                                final reason = _reasonLabel(
                                    '${report['reason'] ?? 'other'}');
                                final details =
                                    '${report['details'] ?? ''}'.trim();
                                final targetAuthor =
                                    '${report['target_author_username'] ?? ''}'.trim();
                                final targetPreview =
                                    '${report['target_preview'] ?? ''}'.trim();
                                final parentEventTitle =
                                    '${report['target_event_title'] ?? ''}'.trim();
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _targetLabel(report),
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                            Text('#$id'),
                                          ],
                                        ),
                                        const SizedBox(height: 7),
                                        Text('Bildiren: @$reporter'),
                                        if (targetAuthor.isNotEmpty)
                                          Text('İçerik sahibi: @$targetAuthor'),
                                        if (parentEventTitle.isNotEmpty)
                                          Text('Bağlı etkinlik: $parentEventTitle'),
                                        Text('Neden: $reason'),
                                        if (targetPreview.isNotEmpty) ...[
                                          const SizedBox(height: 9),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(11),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerHighest
                                                  .withValues(alpha: .45),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              targetPreview,
                                              maxLines: 5,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                        if (details.isNotEmpty) ...[
                                          const SizedBox(height: 7),
                                          Text(details),
                                        ],
                                        if (report['created_at'] != null) ...[
                                          const SizedBox(height: 7),
                                          Text(
                                            '${report['created_at']}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                        if (_section == 'reports' && _status == 'open') ...[
                                          const SizedBox(height: 12),
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              FilledButton.icon(
                                                onPressed: id > 0
                                                    ? () => _resolve(id, 'resolved')
                                                    : null,
                                                icon: const Icon(Icons.check_rounded),
                                                label: const Text('Çözüldü'),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: id > 0
                                                    ? () => _resolve(id, 'rejected')
                                                    : null,
                                                icon: const Icon(Icons.close_rounded),
                                                label: const Text('Reddet'),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _AdminModerationVideoPreview extends StatefulWidget {
  const _AdminModerationVideoPreview({
    required this.uri,
    required this.headers,
  });

  final Uri uri;
  final Map<String, String> headers;

  @override
  State<_AdminModerationVideoPreview> createState() =>
      _AdminModerationVideoPreviewState();
}

class _AdminModerationVideoPreviewState
    extends State<_AdminModerationVideoPreview> {
  late final VideoPlayerController _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(
      widget.uri,
      httpHeaders: widget.headers,
    );
    _controller.initialize().then((_) {
      if (mounted) setState(() {});
    }).catchError((Object error) {
      if (mounted) setState(() => _error = error);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const SizedBox(
        height: 150,
        child: Center(child: Text('Video önizlemesi yüklenemedi.')),
      );
    }
    if (!_controller.value.isInitialized) {
      return const SizedBox(
        height: 150,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      children: [
        AspectRatio(
          aspectRatio: _controller.value.aspectRatio > 0
              ? _controller.value.aspectRatio
              : 16 / 9,
          child: VideoPlayer(_controller),
        ),
        Align(
          alignment: Alignment.center,
          child: IconButton.filledTonal(
            tooltip: _controller.value.isPlaying ? 'Duraklat' : 'Oynat',
            onPressed: () {
              setState(() {
                _controller.value.isPlaying
                    ? _controller.pause()
                    : _controller.play();
              });
            },
            icon: Icon(
              _controller.value.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
            ),
          ),
        ),
      ],
    );
  }
}



class _AnnouncementDraft {
  final String audience;
  final String title;
  final String body;
  final Map<String, dynamic>? recipient;

  const _AnnouncementDraft({
    required this.audience,
    required this.title,
    required this.body,
    this.recipient,
  });
}

class _AdminAnnouncementComposer extends StatefulWidget {
  const _AdminAnnouncementComposer({required this.repository});

  final TrustRepositoryContract repository;

  @override
  State<_AdminAnnouncementComposer> createState() =>
      _AdminAnnouncementComposerState();
}

class _AdminAnnouncementComposerState
    extends State<_AdminAnnouncementComposer> {
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  String _audience = 'all';
  Map<String, dynamic>? _recipient;

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _chooseRecipient() async {
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AdminUserPickerDialog(repository: widget.repository),
    );
    if (selected != null && mounted) {
      setState(() => _recipient = selected);
    }
  }

  void _submit() {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Başlık ve mesaj alanlarını doldur.')),
      );
      return;
    }
    if (_audience == 'user' && _recipient == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önce bir kullanıcı seç.')),
      );
      return;
    }
    Navigator.pop(
      context,
      _AnnouncementDraft(
        audience: _audience,
        title: title,
        body: body,
        recipient: _recipient,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Yeni BEN duyurusu'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Alıcılar',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'all',
                    icon: Icon(Icons.campaign_outlined),
                    label: Text('Herkes'),
                  ),
                  ButtonSegment(
                    value: 'user',
                    icon: Icon(Icons.person_outline_rounded),
                    label: Text('Tek kişi'),
                  ),
                ],
                selected: {_audience},
                onSelectionChanged: (values) => setState(() {
                  _audience = values.first;
                  if (_audience == 'all') _recipient = null;
                }),
              ),
              if (_audience == 'user') ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _chooseRecipient,
                  icon: const Icon(Icons.person_search_rounded),
                  label: Text(_recipient == null
                      ? 'Kullanıcı seç'
                      : '@${_recipient!['username']}  ·  #${_recipient!['id']}'),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _titleController,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Duyuru başlığı',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bodyController,
                minLines: 3,
                maxLines: 6,
                maxLength: 3000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Duyuru mesajı',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const Text(
                'Göndermeden önce alıcı ve mesaj önizlemesi gösterilir.',
                style: TextStyle(fontSize: 12, color: BenTokens.muted),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.send_rounded),
          label: const Text('Önizle'),
        ),
      ],
    );
  }
}

class _AdminUserPickerDialog extends StatefulWidget {
  const _AdminUserPickerDialog({required this.repository});

  final TrustRepositoryContract repository;

  @override
  State<_AdminUserPickerDialog> createState() => _AdminUserPickerDialogState();
}

class _AdminUserPickerDialogState extends State<_AdminUserPickerDialog> {
  final _queryController = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _users = [];
  bool _loading = false;
  String? _error;
  int _requestVersion = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        _users = [];
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _search(query);
    });
  }

  Future<void> _search(String query) async {
    final version = ++_requestVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.searchAdminUsers(query);
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _users = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _error = error.toString();
        _users = [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Kullanıcı seç'),
      content: SizedBox(
        width: 420,
        height: 380,
        child: Column(
          children: [
            TextField(
              controller: _queryController,
              autofocus: true,
              onChanged: _onQueryChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Kullanıcı adında ara (en az 2 harf)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, textAlign: TextAlign.center))
                      : _users.isEmpty
                          ? const Center(
                              child: Text('Eşleşen kullanıcı yok.'),
                            )
                          : ListView.separated(
                              itemCount: _users.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final user = _users[index];
                                return ListTile(
                                  dense: true,
                                  leading: const CircleAvatar(
                                    child: Icon(Icons.person_outline_rounded),
                                  ),
                                  title: Text('@${user['username']}'),
                                  subtitle: Text('Kullanıcı #${user['id']}'),
                                  onTap: () => Navigator.pop(context, user),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kapat'),
        ),
      ],
    );
  }
}
