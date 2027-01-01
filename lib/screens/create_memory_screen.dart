import 'dart:async';
import 'dart:io';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme/app_tokens.dart';
import '../services/auth_service.dart';
import '../widgets/ben_button.dart';
import '../widgets/ben_text_card_frame.dart';
import '../models/memory.dart';
import '../features/memories/domain/memory_content_spec.dart';
import '../features/memories/domain/text_card_style.dart';
import '../services/location_service.dart';
import '../features/media/data/device_media_capture.dart';
import '../features/media/domain/media_capture_contract.dart';

class CreateMemoryScreen extends StatefulWidget {
  final MemoryActionType initialType;
  final String? initialPostType;
  final MediaCaptureContract? mediaCapture;
  final bool journalMode;

  const CreateMemoryScreen({
    super.key,
    this.initialType = MemoryActionType.text,
    this.initialPostType,
    this.mediaCapture,
    this.journalMode = false,
  });

  @override
  State<CreateMemoryScreen> createState() => _CreateMemoryScreenState();
}

enum MemoryActionType { text, photo, video, music, location }

class _CreateMemoryScreenState extends State<CreateMemoryScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _tags = TextEditingController();
  late final MediaCaptureContract _media;
  final _location = LocationService();
  late MemoryActionType _type;
  File? _file;
  LatLng? _latLng;
  double? _locationAccuracy;
  DateTime? _locationCapturedAt;
  bool _locationLoading = false;
  String _privacy = 'Herkese açık';
  String _textCardStyle = 'paper';
  bool _busy = false;

  MemoryContentSpec get _contentSpec =>
      MemoryContentSpec.forType(MemoryType.values.byName(_type.name));

  bool get _hasValidLocation {
    final point = _latLng;
    final accuracy = _locationAccuracy;
    final capturedAt = _locationCapturedAt;
    if (point == null ||
        accuracy == null ||
        capturedAt == null ||
        !point.latitude.isFinite ||
        !point.longitude.isFinite ||
        point.latitude < -90 ||
        point.latitude > 90 ||
        point.longitude < -180 ||
        point.longitude > 180 ||
        !accuracy.isFinite ||
        accuracy < 0 ||
        accuracy > LocationService.worldShareMaximumAccuracyMeters) {
      return false;
    }
    final age = DateTime.now().toUtc().difference(capturedAt.toUtc());
    return age <= LocationService.worldShareMaximumAge &&
        age >= const Duration(seconds: -15);
  }

  @override
  void initState() {
    super.initState();
    _media = widget.mediaCapture ?? DeviceMediaCapture();
    _type = widget.initialType;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_recoverLostMedia());
      unawaited(_autoAttachLocation());
    });
  }

  Future<void> _recoverLostMedia() async {
    if (widget.journalMode) return;
    try {
      final recovered = await _media.retrieveLostMedia();
      if (!mounted || recovered == null || _file != null) return;
      setState(() {
        _file = recovered.file;
        _type = recovered.isVideo
            ? MemoryActionType.video
            : MemoryActionType.photo;
      });
      _snack('Önceki medya seçimin kurtarıldı.');
    } catch (error) {
      if (mounted) _snack(_mediaFailureMessage(error));
    }
  }

  String _mediaFailureMessage(Object error) {
    final detail = error.toString().toLowerCase();
    if (detail.contains('permission') || detail.contains('denied')) {
      return 'Kamera veya galeri izni verilmedi. Telefon ayarlarından BEN için izin ver.';
    }
    if (detail.contains('camera')) {
      return 'Kamera açılamadı. Tekrar dene veya galeriden seçim yap.';
    }
    return 'Medya seçilemedi. Tekrar deneyebilirsin.';
  }

  Future<void> _autoAttachLocation() async {
    if (widget.journalMode || !mounted || _latLng != null) return;
    setState(() => _locationLoading = true);
    final result = await _location.getCurrent(
      context,
      showFeedback: false,
      requireFresh: true,
    );
    if (!mounted) return;
    setState(() {
      _locationLoading = false;
      _latLng = result.snapshot?.latLng;
      _locationAccuracy = result.snapshot?.accuracy;
      _locationCapturedAt = result.snapshot?.timestamp.toUtc();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _tags.dispose();
    super.dispose();
  }

  Future<void> _pickMedia({required bool video}) async {
    try {
      final source = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheet) => SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 42, height: 5, decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(99))),
              const SizedBox(height: 18),
              Text(video ? 'Video ekle' : 'Fotoğraf ekle', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              ListTile(leading: const Icon(Icons.camera_alt_rounded), title: const Text('Kamera'), onTap: () => Navigator.pop(sheet, false)),
              ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Galeriden seç'), onTap: () => Navigator.pop(sheet, true)),
            ]),
          ),
        ),
      );
      if (!mounted || source == null) return;

      final file = video
          ? (source ? await _media.pickVideoFromGallery() : await _media.recordVideo())
          : (source ? await _media.pickPhotoFromGallery() : await _media.takePhoto());
      if (!mounted || file == null) return;
      setState(() => _file = file);
    } catch (error) {
      if (mounted) _snack(_mediaFailureMessage(error));
    }
  }

  Future<void> _pickAudio() async {
    try {
      final file = await _media.pickAudioFromDevice();
      if (!mounted || file == null) return;
      setState(() => _file = file);
    } catch (error) {
      if (mounted) _snack(_mediaFailureMessage(error));
    }
  }

  Future<void> _addLocation() async {
    if (_locationLoading || _busy) return;
    setState(() => _locationLoading = true);
    final result = await _location.getCurrent(
      context,
      showFeedback: true,
      requireFresh: true,
    );
    if (!mounted) return;
    setState(() {
      _locationLoading = false;
      _latLng = result.snapshot?.latLng;
      _locationAccuracy = result.snapshot?.accuracy;
      _locationCapturedAt = result.snapshot?.timestamp.toUtc();
    });
  }

  Future<void> _publish() async {
    if (_busy) return;

    // Validate media/text first. The map location is refreshed after the
    // user chooses Story/Kalıcı Anı and immediately before the payload is built.
    final contentValidation = _contentSpec.validate(
      body: _body.text,
      hasMedia: _file != null,
      hasLocation: true,
    );
    if (contentValidation != null) {
      _snack(contentValidation);
      return;
    }

    final tags = _tags.text
        .split(RegExp('[,\\\\s]+'))
        .map((tag) => tag.trim().replaceFirst(RegExp(r'^#+'), ''))
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList();
    if (tags.length > 12 || tags.any((tag) => tag.length > 32)) {
      _snack('En fazla 12 etiket ekleyebilirsin. Etiketler 32 karakteri geçmemeli.');
      return;
    }

    final choice = widget.journalMode
        ? 'memory'
        : widget.initialPostType ?? await _showPublishTypeChooser();
    if (!mounted || choice == null) return;

    setState(() => _busy = true);

    LocationSnapshot? worldLocation;
    if (!widget.journalMode) {
      LocationResult locationResult;
      try {
        locationResult = await _location.getCurrent(
          context,
          showFeedback: false,
          requireFresh: true,
        );
      } catch (_) {
        if (!mounted) return;
        setState(() => _busy = false);
        _snack('Güncel konum alınamadı. Konum iznini ve GPS ayarını kontrol et.');
        return;
      }

      if (!mounted) return;
      final currentLocation = locationResult.snapshot;
      if (currentLocation == null) {
        setState(() => _busy = false);
        _snack(
          locationResult.message ??
              'Paylaşım yapabilmek için bulunduğun konum doğrulanmalı.',
        );
        return;
      }
      worldLocation = currentLocation;

      setState(() {
        _latLng = currentLocation.latLng;
        _locationAccuracy = currentLocation.accuracy;
        _locationCapturedAt = currentLocation.timestamp.toUtc();
      });
    }

    final validationMessage = _contentSpec.validate(
      body: _body.text,
      hasMedia: _file != null,
      hasLocation: widget.journalMode || worldLocation != null,
    );
    if (validationMessage != null) {
      setState(() => _busy = false);
      _snack(validationMessage);
      return;
    }

    final tagsForMemory = List<String>.unmodifiable(tags);
    final title = _title.text.trim().isEmpty ? null : _title.text.trim();
    final description = _body.text.trim().isEmpty ? null : _body.text.trim();
    final isStory = choice == 'story';
    final expiresAt = isStory ? DateTime.now().add(const Duration(hours: 24)) : null;
    final privacy = widget.journalMode
        ? 'private'
        : _privacy == 'Takipçiler'
            ? 'followers'
            : _privacy == 'Sadece BEN'
                ? 'private'
                : 'public';

    final shareLocation = widget.journalMode ? null : worldLocation!.latLng;
    final shareAccuracy = widget.journalMode ? null : worldLocation!.accuracy;
    final shareCapturedAt = widget.journalMode
        ? null
        : worldLocation!.timestamp.toUtc();

    final baseMemory = switch (_type) {
      MemoryActionType.text => Memory.text(
          text: _body.text.trim(),
          location: shareLocation,
          locationAccuracy: shareAccuracy,
          title: title,
          description: description,
          privacy: privacy,
          tags: tagsForMemory,
          postType: choice,
          expiresAt: expiresAt,
          textCardStyle: _textCardStyle,
          entryFormat: widget.journalMode ? 'journal' : 'post',
        ),
      MemoryActionType.photo => Memory.photo(
          photo: _file!,
          location: shareLocation,
          locationAccuracy: shareAccuracy,
          title: title,
          description: description,
          privacy: privacy,
          tags: tagsForMemory,
          postType: choice,
          expiresAt: expiresAt,
        ),
      MemoryActionType.video => Memory.video(
          video: _file!,
          location: shareLocation,
          locationAccuracy: shareAccuracy,
          title: title,
          description: description,
          privacy: privacy,
          tags: tagsForMemory,
          postType: choice,
          expiresAt: expiresAt,
        ),
      MemoryActionType.music => Memory.music(
          music: _file!.path,
          location: shareLocation,
          locationAccuracy: shareAccuracy,
          title: title,
          description: description,
          privacy: privacy,
          tags: tagsForMemory,
          postType: choice,
          expiresAt: expiresAt,
        ),
      MemoryActionType.location => Memory.location(
          latitude: shareLocation!.latitude,
          longitude: shareLocation.longitude,
          locationAccuracy: shareAccuracy,
          title: title,
          description: description,
          privacy: privacy,
          tags: tagsForMemory,
          postType: choice,
          expiresAt: expiresAt,
        ),
    };
    final memory = baseMemory.copyWith(
      locationCapturedAt: shareCapturedAt,
    );

    if (!mounted) return;
    Navigator.pop(context, memory);
  }

  Future<String?> _showPublishTypeChooser() {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        final dark = Theme.of(sheet).brightness == Brightness.dark;
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            decoration: BoxDecoration(
              color: dark ? BenTokens.panel : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .16)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(99))),
              const SizedBox(height: 18),
              const Text('Bunu nasıl paylaşmak istersin?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('Paylaşmadan önce seçebilirsin.', style: TextStyle(color: Theme.of(sheet).colorScheme.onSurface.withValues(alpha: .62))),
              const SizedBox(height: 18),
              _publishChoice(
                sheet,
                icon: Icons.auto_stories_rounded,
                title: 'Story',
                subtitle: '24 saat görünür, sonra otomatik kaybolur.',
                chip: '24 SAAT',
                value: 'story',
              ),
              const SizedBox(height: 10),
              _publishChoice(
                sheet,
                icon: Icons.bookmark_rounded,
                title: 'Kalıcı Anı',
                subtitle: 'Profilinde ve konumunda kalır.',
                chip: 'KALICI',
                value: 'memory',
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _publishChoice(BuildContext sheet, {required IconData icon, required String title, required String subtitle, required String chip, required String value}) {
    final scheme = Theme.of(sheet).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => Navigator.pop(sheet, value),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: BenTokens.cyan.withValues(alpha: .055),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: BenTokens.cyan.withValues(alpha: .16)),
        ),
        child: Row(children: [
          Container(width: 52, height: 52, decoration: BoxDecoration(shape: BoxShape.circle, color: BenTokens.cyan.withValues(alpha: .12)), child: Icon(icon, color: BenTokens.cyan)),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)), const SizedBox(width: 8), Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: BenTokens.gold.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)), child: Text(chip, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: BenTokens.gold))) ]),
            const SizedBox(height: 4), Text(subtitle, style: TextStyle(fontSize: 12, color: scheme.onSurface.withValues(alpha: .66))),
          ])),
          const Icon(Icons.arrow_forward_ios_rounded, size: 16),
        ]),
      ),
    );
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      appBar: BENAppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: dark ? BenTokens.night : BenTokens.paper,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 8,
        title: Text(
          widget.journalMode ? 'Yeni günlük kaydı' : widget.initialPostType == 'story'
              ? 'Story · ${_contentSpec.name}'
              : widget.initialPostType == 'memory'
                  ? '${_contentSpec.name} anısı'
                  : _contentSpec.composerHeading,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -.35,
          ),
        ),
        actions: [
          Padding(
  padding: const EdgeInsets.only(right: 10),
  child: BenButton(
    label: 'Yayınla',
    onPressed: _busy ? null : _publish,
    loading: _busy,
  ),
),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 18),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: BenTokens.cyan.withValues(alpha: .12),
                    border: Border.all(
                      color: BenTokens.cyan.withValues(alpha: .22),
                    ),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: BenTokens.cyanBright,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.journalMode ? 'BEN Günlük' : _contentSpec.composerHeading,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.55,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.journalMode ? 'Yalnızca senin görebileceğin uzun yazılı anı.' : _contentSpec.composerDescription,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: .62),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!widget.journalMode) _typeSelector(),
          const SizedBox(height: 16),
          if (_contentSpec.requiresMedia) ...[
            _mediaPreview(),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) { if (mounted) setState(() {}); },
            decoration: InputDecoration(
              labelText: 'Başlık',
              hintText: _contentSpec.titleHint,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            minLines: widget.journalMode ? 10 : _type == MemoryActionType.text ? 6 : 3,
            maxLines: widget.journalMode ? 20 : 10,
            maxLength: widget.journalMode ? 10000 : null,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (mounted) setState(() {});
            },
            decoration: InputDecoration(
              labelText: _contentSpec.bodyLabel,
              hintText: _contentSpec.bodyHint,
            ),
          ),
          if (_type == MemoryActionType.text && !widget.journalMode) ...[
            const SizedBox(height: 14),
            _textCardStylePicker(),
            const SizedBox(height: 10),
            _textCardPreview(),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _tags,
            textCapitalization: TextCapitalization.none,
            decoration: const InputDecoration(
              labelText: 'Etiketler',
              hintText: '#istanbul, #sahil, #anı',
              prefixIcon: Icon(Icons.tag_rounded),
              helperText: 'Virgülle ayır • En fazla 12 etiket',
            ),
          ),
          const SizedBox(height: 16),
          if (!widget.journalMode) _optionTile(
            Icons.location_on_rounded,
            'Konum (zorunlu)',
            _locationLoading
                ? 'Güncel konum alınıyor…'
                : _hasValidLocation
                    ? 'Konum hazır • yayınlarken yeniden doğrulanacak'
                    : 'BEN World paylaşımı için bulunduğun konum doğrulanmalı.',
            _addLocation,
          ),
          if (!widget.journalMode) ...[
            const SizedBox(height: 10),
            _optionTile(Icons.lock_outline_rounded, 'Gizlilik', _privacy, _privacyPicker),
          ] else ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .09), borderRadius: BorderRadius.circular(18), border: Border.all(color: BenTokens.cyan.withValues(alpha: .22))),
              child: const Row(children: [Icon(Icons.lock_rounded, color: BenTokens.cyan), SizedBox(width: 10), Expanded(child: Text('Bu kayıt yalnızca senin Günlük alanında saklanır; akışta ve haritada paylaşılmaz.', style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700)))]),
            ),
          ],
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .08), borderRadius: BorderRadius.circular(20), border: Border.all(color: BenTokens.cyan.withValues(alpha: .22))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.auto_awesome_rounded, color: BenTokens.cyan),
              const SizedBox(width: 12),
              Expanded(child: Text(
                widget.journalMode
                    ? 'Günlük kayıtları paylaşım değildir. Yalnızca senin hesabında saklanır.'
                    : widget.initialPostType == 'story'
                    ? 'Bu An 24 saat boyunca görünür, sonra otomatik kaybolur.'
                    : widget.initialPostType == 'memory'
                        ? 'Bu Anı profilinde ve konumunda kalıcı olarak saklanır.'
                        : 'Yayınlamadan önce An veya Anı türünü seçebilirsin.',
                style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4),
              )),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _textCardStylePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Kart teması', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final style in MemoryTextCardStyle.values)
              ChoiceChip(
                label: Text(style.label),
                selected: _textCardStyle == style.key,
                onSelected: _busy ? null : (_) => setState(() => _textCardStyle = style.key),
                selectedColor: BenTokens.cyan.withValues(alpha: .22),
                backgroundColor: style.background,
                side: BorderSide(color: _textCardStyle == style.key ? BenTokens.cyan : style.divider),
                labelStyle: TextStyle(color: _textCardStyle == style.key ? BenTokens.cyanBright : style.foreground, fontWeight: FontWeight.w800, fontSize: 11),
              ),
          ],
        ),
      ],
    );
  }

  Widget _textCardPreview() {
    final title = _title.text.trim();
    final body = _body.text.trim();
    final style = MemoryTextCardStyle.fromKey(_textCardStyle);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF05090C),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.auto_awesome_rounded, color: BenTokens.cyan, size: 17),
            SizedBox(width: 7),
            Text('YAZI KARTI ÖNİZLEMESİ', style: TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
          ]),
          const SizedBox(height: 12),
          BENTextCardFrame(
            backgroundColor: style.background,
            authorLabel: AuthService.currentUser?.username ?? 'kullanıcı_adı',
            padding: const EdgeInsets.fromLTRB(19, 16, 19, 82),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) ...[
                  Text(title, style: TextStyle(color: style.foreground, fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                ],
                Text(
                  body.isEmpty ? 'Yazdığın metin burada kart olarak görünecek.' : body,
                  style: TextStyle(color: body.isEmpty ? style.foreground.withValues(alpha: .45) : style.foreground, fontSize: 16, height: 1.4, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Text('Yayınlandığında Story veya Kalıcı Anı olarak bu kart görünümünde açılır.', style: TextStyle(color: Colors.white60, fontSize: 10, height: 1.35)),
        ],
      ),
    );
  }

  Widget _typeSelector() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _typeChip(MemoryActionType.text, Icons.edit_rounded, 'Yazı'),
            _typeChip(MemoryActionType.photo, Icons.photo_camera_rounded, 'Fotoğraf'),
            _typeChip(MemoryActionType.video, Icons.videocam_rounded, 'Video'),
            _typeChip(MemoryActionType.music, Icons.music_note_rounded, 'Müzik'),
            _typeChip(MemoryActionType.location, Icons.place_rounded, 'Konum'),
          ],
        ),
      );

  Widget _typeChip(MemoryActionType type, IconData icon, String label) {
    final active = _type == type;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: active
            ? BenTokens.cyan.withValues(alpha: .13)
            : BenTokens.panel2.withValues(alpha: .48),
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () async {
            setState(() {
              _type = type;
              _file = null;
            });
            if (type == MemoryActionType.photo ||
                type == MemoryActionType.video) {
              await _pickMedia(video: type == MemoryActionType.video);
            }
            if (type == MemoryActionType.music) await _pickAudio();
            if (type == MemoryActionType.location && _latLng == null) {
              await _addLocation();
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: active
                    ? BenTokens.cyan.withValues(alpha: .48)
                    : BenTokens.line.withValues(alpha: .56),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: active ? BenTokens.cyanBright : BenTokens.muted,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: active
                        ? BenTokens.cyanSoft
                        : Theme.of(context).colorScheme.onSurface.withValues(alpha: .78),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mediaPreview() {
    if (_file == null) {
      return OutlinedButton.icon(
        onPressed: _type == MemoryActionType.music
            ? _pickAudio
            : () => _pickMedia(video: _type == MemoryActionType.video),
        icon: Icon(
          _type == MemoryActionType.video
              ? Icons.video_library_rounded
              : _type == MemoryActionType.music
                  ? Icons.audio_file_rounded
                  : Icons.photo_library_rounded,
        ),
        label: Text('${_contentSpec.mediaPrompt} seç'),
      );
    }

    final fileName = _file!.path.split(Platform.pathSeparator).last;
    final mediaContent = _type == MemoryActionType.photo
        ? Image.file(
            _file!,
            height: 250,
            width: double.infinity,
            fit: BoxFit.cover,
          )
        : Container(
            width: double.infinity,
            height: 164,
            color: BenTokens.ink,
            padding: const EdgeInsets.fromLTRB(54, 24, 54, 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _type == MemoryActionType.music
                      ? Icons.music_note_rounded
                      : Icons.play_circle_fill_rounded,
                  size: 52,
                  color: BenTokens.cyan,
                ),
                const SizedBox(height: 9),
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _type == MemoryActionType.music
                      ? 'Ses dosyası hazır'
                      : 'Video hazır',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        children: [
          mediaContent,
          Positioned(
            right: 12,
            top: 12,
            child: IconButton.filled(
              onPressed: _type == MemoryActionType.music
                  ? _pickAudio
                  : () => _pickMedia(video: _type == MemoryActionType.video),
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Dosyayı değiştir',
            ),
          ),
        ],
      ),
    );
  }

  Widget _optionTile(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), tileColor: Theme.of(context).colorScheme.surface.withValues(alpha: .8), leading: CircleAvatar(backgroundColor: BenTokens.cyan.withValues(alpha: .12), child: Icon(icon, color: BenTokens.cyan)), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)), subtitle: Text(subtitle), trailing: const Icon(Icons.chevron_right_rounded), onTap: onTap);

  Future<void> _privacyPicker() async {
    final value = await showModalBottomSheet<String>(context: context, builder: (sheet) => Column(mainAxisSize: MainAxisSize.min, children: ['Herkese açık', 'Takipçiler', 'Sadece BEN'].map((x) => ListTile(title: Text(x), trailing: x == _privacy ? const Icon(Icons.check_rounded, color: BenTokens.cyan) : null, onTap: () => Navigator.pop(sheet, x))).toList()));
    if (value != null && mounted) setState(() => _privacy = value);
  }
}
