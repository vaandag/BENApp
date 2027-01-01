import 'dart:async';
import 'dart:io';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:video_player/video_player.dart';

import '../models/memory.dart';
import '../services/memory_repository.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../core/navigation/ben_routes.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';

class MemoryMapDetailScreen extends StatefulWidget {
  final Memory memory;
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final SocialRepositoryContract socialRepository;
  final TrustRepositoryContract trustRepository;

  const MemoryMapDetailScreen({
    super.key,
    required this.memory,
    required this.memories,
    required this.mediaRepository,
    required this.socialRepository,
    required this.trustRepository,
  });

  @override
  State<MemoryMapDetailScreen> createState() =>
      _MemoryMapDetailScreenState();
}

class _MemoryMapDetailScreenState
    extends State<MemoryMapDetailScreen> {
  final MapController _mapController =
      MapController();

  final MemoryRepository _repository =
      MemoryRepository();

  late Memory _memory;

  VideoPlayerController? _videoController;
  bool _videoLoading = false;
  bool _videoFailed = false;


  @override
  void initState() {
    super.initState();

    _memory = widget.memory;

    _prepareVideo();
  }

  VideoPlayerController _networkVideoController(String storedUrl) {
    final request = widget.mediaRepository.resolveProtectedMedia(storedUrl);
    return VideoPlayerController.networkUrl(
      request.uri,
      httpHeaders: request.headers,
    );
  }

  Future<void> _prepareVideo() async {
    if (_videoLoading) return;
    final videoPath = (_memory.video ?? _memory.mediaUrl)?.trim();
    if (_memory.type != MemoryType.video ||
        videoPath == null ||
        videoPath.isEmpty) {
      return;
    }

    setState(() {
      _videoLoading = true;
      _videoFailed = false;
    });
    VideoPlayerController? createdController;
    try {
      final file = File(videoPath);
      final controller = await file.exists()
          ? VideoPlayerController.file(file)
          : _networkVideoController(videoPath);
      createdController = controller;

      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) {
        await controller.dispose();
        return;
      }

      final previous = _videoController;
      setState(() {
        _videoController = controller;
        _videoLoading = false;
        _videoFailed = false;
      });
      await previous?.dispose();

      // Wait until the preview is rendered before starting native playback.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !identical(_videoController, controller)) return;
      await controller.play();
    } catch (_) {
      await createdController?.dispose();
      if (mounted) {
        setState(() {
          _videoController = null;
          _videoLoading = false;
          _videoFailed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _toggleFavorite() async {
    await _repository.toggleFavorite(
      _memory.id,
    );

    final updated =
        await _repository.getById(
      _memory.id,
    );

    if (!mounted ||
        updated == null) {
      return;
    }

    setState(() {
      _memory = updated;
    });
  }

  Future<void> _togglePinned() async {
    await _repository.togglePinned(
      _memory.id,
    );

    final updated =
        await _repository.getById(
      _memory.id,
    );

    if (!mounted ||
        updated == null) {
      return;
    }

    setState(() {
      _memory = updated;
    });
  }

  void _flyToMemory(
    Memory memory,
  ) {
    if (!memory.hasLocation) {
      return;
    }

    _mapController.move(
      LatLng(
        memory.latitude!,
        memory.longitude!,
      ),
      17.5,
    );

    final previousVideoPath = _memory.video ?? _memory.mediaUrl;
    final nextVideoPath = memory.video ?? memory.mediaUrl;
    final videoChanged = previousVideoPath != nextVideoPath;
    final previousController = _videoController;
    setState(() {
      _memory = memory;
      if (videoChanged) {
        _videoController = null;
        _videoLoading = false;
        _videoFailed = false;
      }
    });
    if (videoChanged) {
      unawaited(previousController?.dispose());
      if (memory.type == MemoryType.video) {
        unawaited(_prepareVideo());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_memory.hasLocation) {
      return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
        appBar: BENAppBar(
          title: const Text('Anı'),
        ),
        body: const Center(
          child: Text(
            'Bu anının kayıtlı bir konumu yok.',
          ),
        ),
      );
    }

    final center = LatLng(
      _memory.latitude!,
      _memory.longitude!,
    );

    final locatedMemories =
        widget.memories
            .where(
              (memory) =>
                  memory.hasLocation,
            )
            .toList();

    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor:
          const Color(0xFF07110F),
      body: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController:
                  _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 17.5,
                minZoom: 3,
                maxZoom: 19,
                interactionOptions:
                    const InteractionOptions(
                  flags:
                      InteractiveFlag.all,
                ),
              ),
              children: [
                TileLayer(
                  // BEN harita deneyiminde konum detayı da ana harita ile
                  // aynı koyu görsel dilde kalır. Açık OSM katmanına düşmez.
                  urlTemplate:
                      'https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}@2x.png',
                  userAgentPackageName:
                      'com.benapp.mobile',
                ),

                // Haritaya hafif bir "derinlik"
                // hissi veren gölge katmanı.
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution(
                      '© OpenStreetMap contributors © CARTO',
                    ),
                  ],
                ),

                MarkerLayer(
                  markers:
                      locatedMemories.map(
                    (memory) {
                      final selected =
                          memory.id ==
                              _memory.id;

                      return Marker(
                        point: LatLng(
                          memory.latitude!,
                          memory.longitude!,
                        ),
                        width: selected
                            ? 110
                            : 64,
                        height: selected
                            ? 110
                            : 64,
                        child:
                            GestureDetector(
                          onTap: () =>
                              _flyToMemory(
                            memory,
                          ),
                          child:
                              _MemoryMapMarker(
                            memory: memory,
                            selected:
                                selected,
                          ),
                        ),
                      );
                    },
                  ).toList(),
                ),
              ],
            ),
          ),

          // Üst gradient / geri butonu
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.all(
                  14,
                ),
                child: Row(
                  children: [
                    _GlassButton(
                      icon: Icons
                          .arrow_back_rounded,
                      onTap: () =>
                          Navigator.pop(
                        context,
                      ),
                    ),
                    const SizedBox(
                      width: 10,
                    ),
                    const Expanded(
                      child: Text(
                        'Anının konumu',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight:
                              FontWeight.w800,
                          shadows: [
                            Shadow(
                              blurRadius: 8,
                              color:
                                  Colors.black54,
                            ),
                          ],
                        ),
                      ),
                    ),
                    _GlassButton(
                      icon: Icons
                          .my_location_rounded,
                      onTap: () =>
                          _flyToMemory(
                        _memory,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Alt anı paneli
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: _MemoryBottomSheet(
                memory: _memory,
                videoController: _videoController,
                videoLoading: _videoLoading,
                videoFailed: _videoFailed,
                onRetryVideo: _prepareVideo,
                onFavorite:
                    _toggleFavorite,
                onPinned:
                    _togglePinned,
                onComments: () {
                  BenRoutes.openComments(
                    context,
                    memoryId: int.tryParse(_memory.id),
                    memoryKey: _memory.id,
                    repository: widget.socialRepository,
                    trustRepository: widget.trustRepository,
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

class _MemoryMapMarker
    extends StatelessWidget {
  final Memory memory;
  final bool selected;

  const _MemoryMapMarker({
    required this.memory,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: selected ? 1 : .82,
      duration:
          const Duration(milliseconds: 220),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: selected ? 76 : 48,
            height: selected ? 76 : 48,
            padding:
                const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(
                color:
                    const Color(0xFF142D28),
                width: selected ? 3 : 2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: ClipOval(
              child: memory.photo != null
                  ? Image.file(
                      memory.photo!,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      color:
                          const Color(
                        0xFF142D28,
                      ),
                      child: Icon(
                        _typeIcon(
                          memory.type,
                        ),
                        color: Colors.white,
                        size: selected
                            ? 30
                            : 22,
                      ),
                    ),
            ),
          ),
          if (selected)
            Container(
              width: 3,
              height: 18,
              color:
                  const Color(0xFF142D28),
            ),
          if (selected)
            Container(
              width: 9,
              height: 9,
              decoration:
                  const BoxDecoration(
                color:
                    Color(0xFF142D28),
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }

  IconData _typeIcon(
    MemoryType type,
  ) {
    switch (type) {
      case MemoryType.photo:
        return Icons.photo_rounded;
      case MemoryType.text:
        return Icons.edit_rounded;
      case MemoryType.video:
        return Icons.videocam_rounded;
      case MemoryType.music:
        return Icons.music_note_rounded;
      case MemoryType.location:
        return Icons.location_on_rounded;
    }
  }
}

class _MemoryBottomSheet
    extends StatelessWidget {
  final Memory memory;
  final VideoPlayerController? videoController;
  final bool videoLoading;
  final bool videoFailed;
  final VoidCallback onRetryVideo;
  final VoidCallback onFavorite;
  final VoidCallback onPinned;
  final VoidCallback onComments;

  const _MemoryBottomSheet({
    required this.memory,
    required this.videoController,
    required this.videoLoading,
    required this.videoFailed,
    required this.onRetryVideo,
    required this.onFavorite,
    required this.onPinned,
    required this.onComments,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:
          const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(
          alpha: .97,
        ),
        borderRadius:
            BorderRadius.circular(26),
        border: Border.all(
          color:
              Colors.grey.shade200,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Preview(
            memory: memory,
            videoController: videoController,
            videoLoading: videoLoading,
            videoFailed: videoFailed,
            onRetryVideo: onRetryVideo,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  memory.title ??
                      _typeTitle(
                        memory.type,
                      ),
                  maxLines: 1,
                  overflow:
                      TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight:
                        FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${memory.createdAt.day.toString().padLeft(2, '0')}.'
                '${memory.createdAt.month.toString().padLeft(2, '0')}.'
                '${memory.createdAt.year}',
                style: TextStyle(
                  fontSize: 11,
                  color:
                      Colors.grey.shade500,
                ),
              ),
            ],
          ),
          if (memory.hasText) ...[
            const SizedBox(height: 7),
            Align(
              alignment:
                  Alignment.centerLeft,
              child: Text(
                memory.text!,
                maxLines: 3,
                overflow:
                    TextOverflow.ellipsis,
                style: const TextStyle(
                  height: 1.35,
                  fontSize: 13,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              _ActionButton(
                icon: memory.isFavorite
                    ? Icons
                        .favorite_rounded
                    : Icons
                        .favorite_border_rounded,
                label: 'Beğen',
                active:
                    memory.isFavorite,
                onTap: onFavorite,
              ),
              const SizedBox(width: 8),
              _ActionButton(
                icon: Icons
                    .chat_bubble_outline_rounded,
                label: 'Yorum',
                onTap: onComments,
              ),
              const SizedBox(width: 8),
              _ActionButton(
                icon: memory.isPinned
                    ? Icons
                        .push_pin_rounded
                    : Icons
                        .push_pin_outlined,
                label: 'Sabitle',
                active:
                    memory.isPinned,
                onTap: onPinned,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _typeTitle(
    MemoryType type,
  ) {
    switch (type) {
      case MemoryType.photo:
        return 'Fotoğraf anısı';
      case MemoryType.text:
        return 'Yazı anısı';
      case MemoryType.video:
        return 'Video anısı';
      case MemoryType.music:
        return 'Müzik anısı';
      case MemoryType.location:
        return 'Konum anısı';
    }
  }
}

class _Preview
    extends StatelessWidget {
  final Memory memory;
  final VideoPlayerController? videoController;
  final bool videoLoading;
  final bool videoFailed;
  final VoidCallback onRetryVideo;

  const _Preview({
    required this.memory,
    required this.videoController,
    required this.videoLoading,
    required this.videoFailed,
    required this.onRetryVideo,
  });

  @override
  Widget build(BuildContext context) {
    if (memory.photo != null) {
      return ClipRRect(
        borderRadius:
            BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 2.2,
          child: Image.file(
            memory.photo!,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    if (videoController != null &&
        videoController!.value.isInitialized) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: videoController!.value.aspectRatio > 0
              ? videoController!.value.aspectRatio
              : 16 / 9,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(videoController!),
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: videoController!,
                builder: (context, value, _) {
                  if (value.hasError) {
                    return _VideoPreviewMessage(
                      message: 'Video oynatılamadı.',
                      actionLabel: 'Tekrar dene',
                      onTap: onRetryVideo,
                    );
                  }
                  if (value.isBuffering) {
                    return const CircularProgressIndicator(
                      color: Color(0xFF087F70),
                    );
                  }
                  return IconButton.filled(
                    onPressed: () async {
                      if (value.isPlaying) {
                        await videoController!.pause();
                      } else {
                        await videoController!.play();
                      }
                    },
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      height: 120,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F6F3),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Center(
        child: videoFailed
            ? _VideoPreviewMessage(
                message: 'Video yüklenemedi.',
                actionLabel: 'Tekrar dene',
                onTap: onRetryVideo,
              )
            : videoLoading
                ? const CircularProgressIndicator(
                    color: Color(0xFF087F70),
                  )
                : Icon(
                    _typeIcon(memory.type),
                    size: 34,
                    color: const Color(0xFF142D28),
                  ),
      ),
    );
  }

  IconData _typeIcon(
    MemoryType type,
  ) {
    switch (type) {
      case MemoryType.photo:
        return Icons.photo_rounded;
      case MemoryType.text:
        return Icons.edit_rounded;
      case MemoryType.video:
        return Icons.videocam_rounded;
      case MemoryType.music:
        return Icons.music_note_rounded;
      case MemoryType.location:
        return Icons.location_on_rounded;
    }
  }
}

class _VideoPreviewMessage extends StatelessWidget {
  final String message;
  final String actionLabel;
  final VoidCallback onTap;

  const _VideoPreviewMessage({
    required this.message,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Container(
        color: Colors.black54,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
            TextButton(
              onPressed: onTap,
              child: Text(actionLabel),
            ),
          ],
        ),
      );
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ActionButton({required this.icon, required this.label, this.active = false, required this.onTap});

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
                Icon(icon, size: 19, color: active ? const Color(0xFF087F70) : const Color(0xFF142D28)),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: active ? const Color(0xFF087F70) : const Color(0xFF142D28),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _GlassButton
    extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _GlassButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(
        alpha: .38,
      ),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder:
            const CircleBorder(),
        child: Padding(
          padding:
              const EdgeInsets.all(12),
          child: Icon(
            icon,
            color: Colors.white,
            size: 21,
          ),
        ),
      ),
    );
  }
}
