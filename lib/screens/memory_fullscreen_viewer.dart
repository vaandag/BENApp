import 'dart:io';
import 'dart:ui' as ui;

import 'package:cross_file/cross_file.dart';
import 'package:flutter/rendering.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:just_audio/just_audio.dart';

import '../core/navigation/ben_routes.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../core/theme/app_tokens.dart';
import '../models/memory.dart';
import '../features/memories/domain/memory_content_spec.dart';
import '../services/auth_service.dart';
import '../services/memory_repository.dart';
import '../services/trust_safety_actions.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import 'edit_memory_screen.dart';
import '../features/messages/presentation/messages_screen.dart';

/// A single, immersive viewer for every memory type.
/// Media is presented edge-to-edge with contain semantics so the original
/// image/video is never cropped by the UI chrome.
class MemoryFullscreenViewer extends StatefulWidget {
  final Memory memory;
  final List<Memory> memories;
  final Future<bool> Function(Memory memory)? onDelete;
  final Future<void> Function()? onRefresh;
  final bool openCommentsOnStart;
  final int? initialCommentId;
  final SocialRepositoryContract socialRepository;
  final MediaRepositoryContract mediaRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const MemoryFullscreenViewer({
    super.key,
    required this.memory,
    required this.memories,
    this.onDelete,
    this.onRefresh,
    this.openCommentsOnStart = false,
    this.initialCommentId,
    required this.socialRepository,
    required this.mediaRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  State<MemoryFullscreenViewer> createState() => _MemoryFullscreenViewerState();
}

class _MemoryFullscreenViewerState extends State<MemoryFullscreenViewer> {
  final MemoryRepository _repository = MemoryRepository();
  late final MediaRepositoryContract _mediaRepository = widget.mediaRepository;
  late final MemoryRepositoryContract _memoryRepository = widget.memoryRepository;
  late final SocialRepositoryContract _socialRepository = widget.socialRepository;
  late Memory _memory;
  late bool _liked;
  late bool _pinned;
  bool _actionBusy = false;
  VideoPlayerController? _video;
  bool _videoReady = false;
  bool _videoLoading = false;
  bool _videoFailed = false;
  final AudioPlayer _audioPlayer = AudioPlayer();
  final GlobalKey _textCardKey = GlobalKey();
  bool _audioReady = false;
  bool _audioLoading = false;
  bool _audioFailed = false;

  @override
  void initState() {
    super.initState();
    _memory = widget.memory;
    _liked = _memory.isFavorite;
    _pinned = _memory.isPinned;
    if (widget.openCommentsOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openComments();
      });
    }
    if (_memory.type == MemoryType.music) { _prepareAudio(); } else { _prepareVideo(); }
  }

  Future<void> _prepareVideo() async {
    if (_videoLoading) return;
    final source = (_memory.video ?? _memory.mediaUrl)?.trim();
    if (source == null || source.isEmpty) {
      if (mounted) setState(() => _videoFailed = true);
      return;
    }

    if (mounted) {
      setState(() {
        _videoLoading = true;
        _videoFailed = false;
      });
    }

    VideoPlayerController? createdController;
    try {
      late final VideoPlayerController nextController;
      final file = File(source);
      if (await file.exists()) {
        nextController = VideoPlayerController.file(file);
      } else {
        final request = _mediaRepository.resolveProtectedMedia(source);
        nextController = VideoPlayerController.networkUrl(
          request.uri,
          httpHeaders: request.headers,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      }

      createdController = nextController;
      await nextController.initialize();
      await nextController.setLooping(true);
      if (!mounted) {
        await nextController.dispose();
        return;
      }

      final previous = _video;
      setState(() {
        _video = nextController;
        _videoReady = true;
        _videoLoading = false;
        _videoFailed = false;
      });
      await previous?.dispose();

      // Wait for the first rendered frame before starting native playback.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !identical(_video, nextController)) return;
      await nextController.play();
      if (mounted) setState(() {});
    } catch (_) {
      await createdController?.dispose();
      if (mounted) {
        setState(() {
          _video = null;
          _videoReady = false;
          _videoLoading = false;
          _videoFailed = true;
        });
      }
    }
  }

  Future<void> _prepareAudio() async {
    final source = _memory.music ?? _memory.mediaUrl;
    if (source == null || source.isEmpty) { if (mounted) setState(() => _audioFailed = true); return; }
    if (mounted) setState(() { _audioLoading = true; _audioFailed = false; });
    try {
      final file = File(source);
      if (file.existsSync()) { await _audioPlayer.setFilePath(source); }
      else { await _audioPlayer.setUrl(_mediaRepository.resolveProtectedMedia(source).uri.toString(), headers: _mediaRepository.resolveProtectedMedia(source).headers); }
      if (mounted) setState(() { _audioReady = true; _audioLoading = false; });
    } catch (_) { if (mounted) setState(() { _audioReady = false; _audioLoading = false; _audioFailed = true; }); }
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _video?.dispose();
    super.dispose();
  }

  bool get _isServerMemory =>
      _memory.ownerId != null && int.tryParse(_memory.id) != null;

  bool get _canManageMemory {
    final userId = AuthService.currentUser?.id;
    return _memory.ownerId == null ||
        (userId != null && userId > 0 && _memory.ownerId == userId);
  }

  void _showActionMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleLike() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      if (_isServerMemory) {
        final memoryId = int.parse(_memory.id);
        final active = await _memoryRepository.toggleLike(memoryId);
        if (!mounted) return;
        setState(() {
          _liked = active;
          _memory = _memory.copyWith(
            isFavorite: active,
            likesCount: (_memory.likesCount + (active ? 1 : -1)).clamp(0, 0x7fffffff).toInt(),
          );
        });
      } else {
        await _repository.toggleFavorite(_memory.id);
        if (!mounted) return;
        setState(() {
          _liked = !_liked;
          _memory = _memory.copyWith(isFavorite: _liked);
        });
      }
      try {
        await widget.onRefresh?.call();
      } catch (_) {
        // The action already succeeded; retain local viewer state if refresh fails.
      }
    } catch (error) {
      _showActionMessage(error.toString().replaceFirst('ApiException: ', 'Beğeni kaydedilemedi: '));
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _togglePin() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      if (_isServerMemory) {
        final memoryId = int.parse(_memory.id);
        final active = await _memoryRepository.toggleSave(memoryId);
        if (!mounted) return;
        setState(() {
          _pinned = active;
          _memory = _memory.copyWith(
            isPinned: active,
            savesCount: (_memory.savesCount + (active ? 1 : -1)).clamp(0, 0x7fffffff).toInt(),
          );
        });
      } else {
        await _repository.togglePinned(_memory.id);
        if (!mounted) return;
        setState(() {
          _pinned = !_pinned;
          _memory = _memory.copyWith(isPinned: _pinned);
        });
      }
      try {
        await widget.onRefresh?.call();
      } catch (_) {
        // The action already succeeded; retain local viewer state if refresh fails.
      }
    } catch (error) {
      _showActionMessage(error.toString().replaceFirst('ApiException: ', 'Kaydetme işlemi başarısız: '));
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _openComments() async {
    await BenRoutes.openComments(
      context,
      memoryId: int.tryParse(_memory.id),
      memoryKey: _memory.id,
      initialCount: _memory.commentsCount,
      initialCommentId: widget.initialCommentId,
      repository: _socialRepository,
      trustRepository: widget.trustRepository,
    );
    final id = int.tryParse(_memory.id);
    if (id == null || !mounted) return;
    try {
      final rows = await _socialRepository.listMemoryComments(id);
      if (mounted) {
        setState(() => _memory = _memory.copyWith(commentsCount: rows.length));
      }
    } catch (_) {
      // The comment screen retains its own last confirmed view on offline use.
    }
    try {
      await widget.onRefresh?.call();
    } catch (_) {
      // Keep the comment experience responsive if the feed refresh fails.
    }
  }

  Future<void> _editMemory() async {
    final updated = await Navigator.of(context).push<Memory>(
      MaterialPageRoute(
        builder: (_) => EditMemoryScreen(
          memory: _memory,
          memoryRepository: _memoryRepository,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _memory = updated;
      _liked = updated.isFavorite;
      _pinned = updated.isPinned;
    });
    await widget.onRefresh?.call();
  }

  Future<void> _deleteMemory() async {
    if (_actionBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Anı silinsin mi?'),
        content: const Text('Bu işlem anıyı ve ona bağlı yorumları kaldırır. Geri alınamaz.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: BenTokens.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Anıyı sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _actionBusy = true);
    try {
      final bool deleted;
      if (widget.onDelete != null) {
        deleted = await widget.onDelete!(_memory);
      } else {
        if (_isServerMemory) {
          await _memoryRepository.deleteById(int.parse(_memory.id));
        } else {
          await _repository.remove(_memory.id);
        }
        deleted = true;
      }
      if (!mounted) return;
      if (!deleted) {
        _showActionMessage('Anı silinemedi. Tekrar deneyebilirsin.');
        return;
      }
      Navigator.of(context).pop(true);
    } catch (error) {
      _showActionMessage(error.toString().replaceFirst('ApiException: ', 'Anı silinemedi: '));
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _share() async {
    final memory = _memory;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: BenTokens.night,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Align(alignment: Alignment.centerLeft, child: Text('Anıyı paylaş', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900))),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.people_alt_rounded, color: BenTokens.cyan),
              title: const Text('BEN’de gönder', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: const Text('Bağlarından birini seç', style: TextStyle(color: Colors.white54)),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => MessagesScreen(
                  repository: widget.connectRepository,
                  memoryToShare: memory,
                )));
              },
            ),
            if (memory.type == MemoryType.text)
              ListTile(
                leading: const Icon(Icons.image_rounded, color: BenTokens.cyan),
                title: const Text('Yazı kartını görsel olarak paylaş', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                subtitle: const Text('Kartı PNG görseli olarak dışa aktar', style: TextStyle(color: Colors.white54)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _shareTextCardAsImage();
                },
              ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded, color: BenTokens.gold),
              title: const Text('Diğer uygulamalar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: const Text('WhatsApp ve cihazındaki diğer uygulamalar', style: TextStyle(color: Colors.white54)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await SharePlus.instance.share(
                  ShareParams(text: 'BEN’de bir anı paylaşıldı: ${memory.title ?? memory.text ?? 'Bir anı'}'),
                );
              },
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _shareTextCardAsImage() async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _textCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        _showActionMessage('Yazı kartı henüz hazır değil. Tekrar dene.');
        return;
      }
      final ui.Image image = await boundary.toImage(pixelRatio: 3);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          _showActionMessage('Yazı kartı görseli oluşturulamadı.');
          return;
        }
        final file = XFile.fromData(
          byteData.buffer.asUint8List(),
          mimeType: 'image/png',
          name: 'BEN-yazi-karti.png',
        );
        await SharePlus.instance.share(
          ShareParams(
            files: [file],
            subject: _memory.title?.trim().isNotEmpty == true
                ? _memory.title!.trim()
                : 'BEN yazı kartı',
          ),
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      _showActionMessage('Yazı kartı paylaşılırken bir sorun oluştu.');
    }
  }

  Widget _media() {
    final memory = _memory;
    if (memory.type == MemoryType.location) {
      return _locationMemory();
    }
    if (memory.photo != null && memory.photo!.existsSync()) {
      return InteractiveViewer(
        minScale: .75,
        maxScale: 4,
        child: Image.file(
          memory.photo!,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => _mediaFailure('Fotoğraf açılamadı.'),
        ),
      );
    }
    if (memory.type == MemoryType.photo &&
        memory.mediaUrl?.contains('/media/') == true) {
      return InteractiveViewer(
        minScale: .75,
        maxScale: 4,
        child: Image.network(
          _mediaRepository.resolveProtectedMedia(memory.mediaUrl!).uri.toString(),
          headers: _mediaRepository.resolveProtectedMedia(memory.mediaUrl!).headers,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _mediaLoading();
          },
          errorBuilder: (_, __, ___) => _mediaFailure('Fotoğraf yüklenemedi.'),
        ),
      );
    }
    if (memory.type == MemoryType.music) {
      if (_audioLoading) return _mediaLoading();
      if (_audioFailed) return _mediaFailure('Ses dosyası yüklenemedi.', onRetry: _prepareAudio);
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.music_note_rounded, color: BenTokens.cyan, size: 88),
        Text(memory.title ?? 'Müzik anısı', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 20),
        StreamBuilder<PlayerState>(stream: _audioPlayer.playerStateStream, builder: (context, snapshot) { final playing = snapshot.data?.playing ?? false; return IconButton.filledTonal(onPressed: !_audioReady ? null : () => playing ? _audioPlayer.pause() : _audioPlayer.play(), iconSize: 44, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)); }),
        SizedBox(width: 280, child: StreamBuilder<Duration?>(stream: _audioPlayer.durationStream, builder: (context, ds) { final duration = ds.data ?? Duration.zero; return StreamBuilder<Duration>(stream: _audioPlayer.positionStream, builder: (context, ps) { final pos = ps.data ?? Duration.zero; return Column(children: [Slider(min: 0, max: duration.inMilliseconds <= 0 ? 1 : duration.inMilliseconds.toDouble(), value: pos.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble(), onChanged: !_audioReady ? null : (value) => _audioPlayer.seek(Duration(milliseconds: value.round()))), Text('${_formatAudioTime(pos)} / ${_formatAudioTime(duration)}', style: const TextStyle(color: Colors.white70))]); }); })),
      ]));
    }
    if (_videoReady && _video != null) {
      final controller = _video!;
      return Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio > 0
              ? controller.value.aspectRatio
              : 16 / 9,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(controller),
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  if (value.hasError) {
                    return _mediaFailure(
                      'Video oynatılamadı. Bağlantını kontrol edip tekrar dene.',
                      onRetry: _prepareVideo,
                    );
                  }
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      if (value.isBuffering)
                        const CircularProgressIndicator(
                          color: BenTokens.cyan,
                        ),
                      if (!value.isBuffering)
                        IconButton.filled(
                          onPressed: () async {
                            try {
                              if (value.isPlaying) {
                                await controller.pause();
                              } else {
                                await controller.play();
                              }
                            } catch (_) {
                              if (mounted) {
                                setState(() => _videoFailed = true);
                              }
                            }
                          },
                          iconSize: 54,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                            foregroundColor: Colors.white,
                          ),
                          icon: Icon(
                            value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 8,
                        child: VideoProgressIndicator(
                          controller,
                          allowScrubbing: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          colors: VideoProgressColors(
                            playedColor: BenTokens.cyan,
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    }
    if (memory.type == MemoryType.video || memory.hasVideo) {
      if (_videoLoading) return _mediaLoading();
      if (_videoFailed) {
        return _mediaFailure('Video yüklenemedi.', onRetry: _prepareVideo);
      }
      return _mediaLoading();
    }
    return _textMemory();
  }

  String _formatAudioTime(Duration d) => '${d.inMinutes.remainder(60).toString().padLeft(2,'0')}:${d.inSeconds.remainder(60).toString().padLeft(2,'0')}';

  Widget _mediaLoading() {
    return const Center(
      child: CircularProgressIndicator(color: BenTokens.cyan),
    );
  }

  Widget _mediaFailure(String message, {VoidCallback? onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, color: BenTokens.cyan, size: 42),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: _videoLoading ? null : onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tekrar dene'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _locationMemory() {
    final memory = _memory;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 110, 28, 190),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
          decoration: BoxDecoration(
            color: const Color(0xE90A171D),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .28),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 28,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BenTokens.cyan.withValues(alpha: .12),
                  border: Border.all(
                    color: BenTokens.cyan.withValues(alpha: .30),
                  ),
                ),
                child: const Icon(
                  Icons.location_on_rounded,
                  color: BenTokens.cyan,
                  size: 48,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'KAYDEDİLEN KONUM',
                style: TextStyle(
                  color: BenTokens.cyan,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                memory.title?.trim().isNotEmpty == true
                    ? memory.title!.trim()
                    : 'Konum anısı',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (memory.hasLocation) ...[
                const SizedBox(height: 14),
                Text(
                  '${memory.latitude!.toStringAsFixed(5)}, ${memory.longitude!.toStringAsFixed(5)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .35,
                  ),
                ),
              ],
              if (memory.locationAccuracy != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Konum doğruluğu ±${memory.locationAccuracy!.round()} m',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 10,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _textMemory() {
    final title = _memory.title?.trim() ?? '';
    final text = _memory.text ?? _memory.description ?? 'Bu anıda medya yok.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 100, 24, 180),
        child: RepaintBoundary(
          key: _textCardKey,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(
            color: const Color(0xFFF8F8F6),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 32,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      color: Color(0xFF12343B),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.bubble_chart_rounded,
                      color: BenTokens.cyan,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _memory.ownerUsername ?? 'BEN',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF263238),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Icon(Icons.auto_awesome_rounded, color: Color(0xFF52656B)),
                ],
              ),
              if (title.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF172126),
                    fontSize: 21,
                    height: 1.2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SelectableText(
                text,
                style: const TextStyle(
                  color: Color(0xFF20292D),
                  fontSize: 19,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 22),
              const Divider(height: 1, color: Color(0xFFE2E6E5)),
              const SizedBox(height: 12),
              const Row(
                children: [
                  Icon(Icons.favorite_border_rounded, color: Color(0xFF59666B), size: 19),
                  SizedBox(width: 20),
                  Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF59666B), size: 19),
                  SizedBox(width: 20),
                  Icon(Icons.ios_share_rounded, color: Color(0xFF59666B), size: 19),
                ],
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memory = _memory;
    return Scaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _media(),
          IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: .55), Colors.transparent, Colors.black.withValues(alpha: .82)])))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Column(children: [
                Row(children: [
                  _GlassAction(icon: Icons.close_rounded, onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(memory.ownerUsername ?? AuthService.currentUser?.username ?? 'BEN', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                     Text(
                       MemoryContentSpec.forType(memory.type).name.toUpperCase(),
                       style: const TextStyle(
                         color: BenTokens.cyan,
                         fontSize: 8,
                         fontWeight: FontWeight.w900,
                         letterSpacing: .9,
                       ),
                     ),
                    if (memory.title?.isNotEmpty == true) Text(memory.title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
                  ])),
                  if (_canManageMemory || int.tryParse(memory.id) != null)
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                      color: BenTokens.panel,
                      onSelected: (value) {
                        switch (value) {
                          case 'edit':
                            _editMemory();
                            break;
                          case 'delete':
                            _deleteMemory();
                            break;
                          case 'report':
                            TrustSafetyActions.report(
                              context,
                              targetType: 'memory',
                              targetId: int.parse(memory.id),
                              repository: widget.trustRepository,
                            );
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        if (_canManageMemory)
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Anıyı düzenle', style: TextStyle(color: Colors.white)),
                          ),
                        if (_canManageMemory)
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Anıyı sil', style: TextStyle(color: Colors.redAccent)),
                          ),
                        if (!_canManageMemory && int.tryParse(memory.id) != null)
                          const PopupMenuItem(
                            value: 'report',
                            child: Text('Anıyı şikâyet et', style: TextStyle(color: Colors.white)),
                          ),
                      ],
                    ),
                  _GlassAction(icon: Icons.ios_share_rounded, onTap: _share),
                ]),
                const Spacer(),
                if (memory.hasLocation)
                  Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white12)), child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.location_on_rounded, color: BenTokens.gold, size: 16), SizedBox(width: 5), Text('Konumlu anı', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))]))),
                const SizedBox(height: 12),
                if (memory.hasText && (memory.type != MemoryType.text || memory.photo != null || memory.hasVideo))
                  Align(alignment: Alignment.centerLeft, child: Text(memory.text!, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, height: 1.2))),
                const SizedBox(height: 14),
                Row(children: [
                  _BottomAction(icon: _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, label: 'Beğen', active: _liked, onTap: _toggleLike),
                  const SizedBox(width: 8),
                  _BottomAction(icon: Icons.chat_bubble_outline_rounded, label: 'Yorum', onTap: _openComments),
                  const SizedBox(width: 8),
                  _BottomAction(icon: _pinned ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, label: 'Kaydet', active: _pinned, onTap: _togglePin),
                  const SizedBox(width: 8),
                  _BottomAction(icon: Icons.ios_share_rounded, label: 'Paylaş', onTap: _share),
                ]),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _GlassAction({required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(color: Colors.black54, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white))));
}

class _BottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _BottomAction({required this.icon, required this.label, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: active ? BenTokens.cyan : Colors.white.withValues(alpha: .82), size: 20),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? BenTokens.cyan : Colors.white.withValues(alpha: .82),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
