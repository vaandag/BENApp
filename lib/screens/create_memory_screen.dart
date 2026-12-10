import 'dart:async';
import 'dart:io';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme/app_tokens.dart';
import '../widgets/ben_button.dart';
import '../models/memory.dart';
import '../services/location_service.dart';
import '../features/media/data/device_media_capture.dart';
import '../features/media/domain/media_capture_contract.dart';

class CreateMemoryScreen extends StatefulWidget {
  final MemoryActionType initialType;
  final String? initialPostType;
  final MediaCaptureContract? mediaCapture;

  const CreateMemoryScreen({
    super.key,
    this.initialType = MemoryActionType.text,
    this.initialPostType,
    this.mediaCapture,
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
  bool _locationLoading = false;
  String _privacy = 'Herkese açık';
  bool _busy = false;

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
    if (!mounted || _latLng != null) return;
    setState(() => _locationLoading = true);
    final result = await _location.getCurrent(context, showFeedback: false);
    if (!mounted) return;
    setState(() { _locationLoading = false; _latLng = result.snapshot?.latLng; _locationAccuracy = result.snapshot?.accuracy; });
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
    setState(() => _locationLoading = true);
    final result = await _location.getCurrent(context, showFeedback: true);
    if (!mounted) return;
    setState(() { _locationLoading = false; _latLng = result.snapshot?.latLng; _locationAccuracy = result.snapshot?.accuracy; });
  }

  Future<void> _publish() async {
    if (_type == MemoryActionType.text && _body.text.trim().isEmpty) {
      _snack('Anını yazmadan yayınlayamazsın.');
      return;
    }
    if ((_type == MemoryActionType.photo || _type == MemoryActionType.video || _type == MemoryActionType.music) && _file == null) {
      _snack('Önce bir medya seç.');
      return;
    }
    final tags = _tags.text
        .split(RegExp('[,\\\\s]+'))
        .map((tag) => tag.trim().replaceFirst(RegExp(r'^#+'), ''))
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList();
    // The API performs the authoritative Unicode/character validation.
    if (tags.length > 12 || tags.any((tag) => tag.length > 32)) {
      _snack('En fazla 12 etiket ekleyebilirsin. Etiketler 32 karakteri geçmemeli.');
      return;
    }
    final choice = widget.initialPostType ?? await _showPublishTypeChooser();
    if (!mounted || choice == null) return;
    setState(() => _busy = true);
    final title = _title.text.trim().isEmpty ? null : _title.text.trim();
    final description = _body.text.trim().isEmpty ? null : _body.text.trim();
    final isStory = choice == 'story';
    final expiresAt = isStory ? DateTime.now().add(const Duration(hours: 24)) : null;
    final privacy = _privacy == 'Takipçiler' ? 'followers' : _privacy == 'Sadece BEN' ? 'private' : 'public';
    final memory = switch (_type) {
      MemoryActionType.text => Memory.text(text: _body.text.trim(), location: _latLng, locationAccuracy: _locationAccuracy, title: title, description: description, privacy: privacy, tags: tags, postType: choice, expiresAt: expiresAt),
      MemoryActionType.photo => Memory.photo(photo: _file!, location: _latLng, locationAccuracy: _locationAccuracy, title: title, description: description, privacy: privacy, tags: tags, postType: choice, expiresAt: expiresAt),
      MemoryActionType.video => Memory.video(video: _file!, location: _latLng, locationAccuracy: _locationAccuracy, title: title, description: description, privacy: privacy, tags: tags, postType: choice, expiresAt: expiresAt),
      MemoryActionType.music => Memory.music(music: _file!.path, location: _latLng, locationAccuracy: _locationAccuracy, title: title, description: description, privacy: privacy, tags: tags, postType: choice, expiresAt: expiresAt),
      MemoryActionType.location => Memory.location(latitude: _latLng?.latitude ?? 0, longitude: _latLng?.longitude ?? 0, locationAccuracy: _locationAccuracy, title: title, description: description, privacy: privacy, tags: tags, postType: choice, expiresAt: expiresAt),
    };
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

  Widget _locationCard() {
    final has = _latLng != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)), color: BenTokens.cyan.withValues(alpha: .045)),
      child: Row(children: [
        Icon(has ? Icons.location_on_rounded : Icons.location_searching_rounded, color: BenTokens.cyan),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(has ? 'Konum hazır' : (_locationLoading ? 'Konum alınıyor…' : 'Konum eklenmedi'), style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(has ? 'Bu anı haritada gösterebiliriz${_locationAccuracy == null ? '' : ' • ±${_locationAccuracy!.round()} m'}' : 'Paylaşmadan önce konum ekleyebilirsin.', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .62))),
        ])),
        TextButton(onPressed: _locationLoading ? null : _addLocation, child: Text(has ? 'Yenile' : 'Ekle')),
      ]),
    );
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: dark ? BenTokens.night : BenTokens.paper,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 8,
        title: Text(
          widget.initialPostType == 'story'
              ? 'An paylaş'
              : widget.initialPostType == 'memory'
                  ? 'Anı oluştur'
                  : 'Yeni Paylaşım',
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
                        widget.initialPostType == 'story'
                            ? 'Yeni bir an paylaş'
                            : 'Anını oluştur',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.55,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.initialPostType == 'story'
                            ? '24 saat boyunca BEN dünyasında.'
                            : 'BEN dünyasına saklamak istediğin izi bırak.',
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
          _locationCard(),
          const SizedBox(height: 14),
          _typeSelector(),
          const SizedBox(height: 16),
          if (_type == MemoryActionType.photo || _type == MemoryActionType.video || _type == MemoryActionType.music) _mediaPreview(),
          if (_type == MemoryActionType.photo || _type == MemoryActionType.video) const SizedBox(height: 14),
          TextField(controller: _title, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Başlık', hintText: 'Bu ana bir isim ver')),
          const SizedBox(height: 12),
          TextField(controller: _body, minLines: 5, maxLines: 10, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: _type == MemoryActionType.location ? 'Not' : 'Anlat', hintText: 'Bu an hakkında ne söylemek istersin?')),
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
          _optionTile(Icons.location_on_rounded, 'Konum', _latLng == null ? 'Konum alınamadı — tekrar dene' : 'Otomatik konum hazır • ${_latLng!.latitude.toStringAsFixed(5)}, ${_latLng!.longitude.toStringAsFixed(5)}', _addLocation),
          const SizedBox(height: 10),
          _optionTile(Icons.lock_outline_rounded, 'Gizlilik', _privacy, _privacyPicker),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .08), borderRadius: BorderRadius.circular(20), border: Border.all(color: BenTokens.cyan.withValues(alpha: .22))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.auto_awesome_rounded, color: BenTokens.cyan),
              const SizedBox(width: 12),
              Expanded(child: Text(
                widget.initialPostType == 'story'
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
    if (_file == null) return OutlinedButton.icon(onPressed: _type == MemoryActionType.music ? _pickAudio : () => _pickMedia(video: _type == MemoryActionType.video), icon: Icon(_type == MemoryActionType.video ? Icons.video_library_rounded : _type == MemoryActionType.music ? Icons.audio_file_rounded : Icons.photo_library_rounded), label: Text(_type == MemoryActionType.video ? 'Video seç' : _type == MemoryActionType.music ? 'Ses dosyası seç' : 'Fotoğraf seç'));
    return ClipRRect(borderRadius: BorderRadius.circular(24), child: Stack(children: [
      if (_type == MemoryActionType.photo) Image.file(_file!, height: 250, width: double.infinity, fit: BoxFit.cover) else Container(height: 250, width: double.infinity, color: BenTokens.ink, child: const Center(child: Icon(Icons.play_circle_fill_rounded, size: 72, color: BenTokens.cyan))),
      Positioned(right: 12, top: 12, child: IconButton.filled(onPressed: _type == MemoryActionType.music ? _pickAudio : () => _pickMedia(video: _type == MemoryActionType.video), icon: const Icon(Icons.refresh_rounded))),
    ]));
  }

  Widget _optionTile(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), tileColor: Theme.of(context).colorScheme.surface.withValues(alpha: .8), leading: CircleAvatar(backgroundColor: BenTokens.cyan.withValues(alpha: .12), child: Icon(icon, color: BenTokens.cyan)), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)), subtitle: Text(subtitle), trailing: const Icon(Icons.chevron_right_rounded), onTap: onTap);

  Future<void> _privacyPicker() async {
    final value = await showModalBottomSheet<String>(context: context, builder: (sheet) => Column(mainAxisSize: MainAxisSize.min, children: ['Herkese açık', 'Takipçiler', 'Sadece BEN'].map((x) => ListTile(title: Text(x), trailing: x == _privacy ? const Icon(Icons.check_rounded, color: BenTokens.cyan) : null, onTap: () => Navigator.pop(sheet, x))).toList()));
    if (value != null && mounted) setState(() => _privacy = value);
  }
}
