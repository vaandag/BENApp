import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../core/theme/app_tokens.dart';
import '../widgets/ben_social_icons.dart';
import '../models/memory.dart';
import '../features/world/domain/world_memory_projection.dart';
import '../features/world/domain/world_location.dart';
import '../features/world/domain/map_cluster_projection.dart';
import '../features/world/domain/world_map_cluster_projection.dart';
import '../features/world/domain/world_map_projection_batch.dart';
import '../features/world/domain/world_map_projection_policy.dart';
import '../features/world/domain/world_map_viewport_cache.dart';
import '../features/world/domain/world_map_zoom_level_policy.dart';
import '../features/world/presentation/widgets/world_map_mixed_cluster_badge.dart';
import '../features/world/domain/map_overlay_layout.dart';
import '../features/world/domain/world_place.dart';
import '../features/world/domain/world_place_context_policy.dart';
import '../features/world/domain/world_place_navigation_policy.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../features/world/domain/world_region_resolver.dart';
import '../features/world/domain/world_repository_contract.dart';
import '../features/world/domain/world_map_ads_repository_contract.dart';
import '../features/world/domain/world_map_featured_places_repository_contract.dart';
import '../features/world/domain/world_map_events_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/memories/domain/memory_map_query.dart';
import '../features/memories/domain/memory_map_density.dart';
import '../features/memories/domain/memory_map_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/trust_safety_actions.dart';
import 'memory_fullscreen_viewer.dart';
import 'clan_hub_screen.dart';
import 'world_event_chat_screen.dart';

/// BEN WORLD V191 — Premium spatial memory explorer.
///
/// This is BEN's primary and only map experience. It uses MapLibre vector-tile
/// building/road data with a pitched camera; memory pins remain projections
/// of canonical Memory records and the same map surface is reused in Profile.
class Ben3DMapScreen extends StatefulWidget {
  final List<Memory> memories;
  final WorldRepositoryContract worldRepository;
  final SocialRepositoryContract socialRepository;
  final MediaRepositoryContract mediaRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;
  final bool embedded;
  final bool profilePreview;
  final Memory? focusMemory;
  final int focusRequestId;
  final ValueChanged<Uint8List>? onPreviewImage;
  final Future<bool> Function(Memory memory)? onDelete;
  final Future<void> Function()? onRefresh;

  const Ben3DMapScreen({
    super.key,
    required this.memories,
    required this.worldRepository,
    required this.socialRepository,
    required this.mediaRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
    this.embedded = false,
    this.profilePreview = false,
    this.focusMemory,
    this.focusRequestId = 0,
    this.onPreviewImage,
    this.onDelete,
    this.onRefresh,
  });

  @override
  State<Ben3DMapScreen> createState() => Ben3DMapScreenState();
}

class Ben3DMapScreenState extends State<Ben3DMapScreen>
    with SingleTickerProviderStateMixin {
  static const _style = 'https://tiles.openfreemap.org/styles/dark';
  static const _buildingsLayer = 'ben-3d-buildings';

  late final MemoryRepositoryContract _memoryRepository = widget.memoryRepository;
  MapLibreMapController? _controller;
  bool _loading3D = false;
  bool _styleReady = false;
  bool _styleLoading = false;
  Future<void> _annotationQueue = Future<void>.value();
  Timer? _previewSnapshotTimer;
  bool _previewSnapshotRunning = false;
  Timer? _worldTileTimer;
  bool _worldTileProjectionRunning = false;
  bool _worldTileProjectionPending = false;
  int _worldTileProjectionRequest = 0;
  bool _viewportQueryRunning = false;
  bool _viewportQueryPending = false;
  int _viewportQueryRequest = 0;
  String _viewportQuerySignature = '';
  DateTime? _viewportQueryAt;
  String _viewportQueryPostType = 'all';
  String _viewportQueryMediaType = 'all';
  List<Memory> _viewportMemories = const <Memory>[];
  int _viewportMemoryCount = 0;
  bool _viewportQuerySucceeded = false;
  List<Memory> _profileOwnMemories = const <Memory>[];
  int _profileOwnMemoriesRequestId = 0;
  int _densityRequestId = 0;
  int _memoryDensityFadeStep = -1;
  bool _densityQueryRunning = false;
  bool _densityQueryPending = false;
  bool _densityProjectionRunning = false;
  bool _densityProjectionPending = false;
  bool _densityQuerySucceeded = false;
  String _densityQuerySignature = '';
  DateTime? _densityQueryAt;
  List<MemoryMapDensityCell> _densityCells = const <MemoryMapDensityCell>[];
  List<_MemoryDensityPosition> _densityPositions = const <_MemoryDensityPosition>[];
  List<_WorldTilePosition> _worldTilePositions = const <_WorldTilePosition>[];
  List<_MapAdPosition> _mapAdPositions = const <_MapAdPosition>[];
  List<Map<String, dynamic>> _mapAdsData = const <Map<String, dynamic>>[];
  int _mapAdsRequestId = 0;
  String _mapAdsQuerySignature = '';
  DateTime? _mapAdsQueryAt;
  List<_FeaturedPlaceMapPosition> _featuredPlacePositions = const <_FeaturedPlaceMapPosition>[];
  List<Map<String, dynamic>> _featuredPlacesData = const <Map<String, dynamic>>[];
  int _featuredPlacesRequestId = 0;
  String _featuredPlacesQuerySignature = '';
  DateTime? _featuredPlacesQueryAt;
  List<_ClanEventMapGroup> _clanEventGroups = const <_ClanEventMapGroup>[];
  List<Map<String, dynamic>> _clanEventData = const <Map<String, dynamic>>[];
  int _clanEventRequestId = 0;
  String _clanEventQuerySignature = '';
  DateTime? _clanEventQueryAt;
  List<Map<String, dynamic>> _worldEventData = const <Map<String, dynamic>>[];
  String _worldEventQuerySignature = '';
  DateTime? _worldEventQueryAt;
  Timer? _mapViewportRefreshTimer;
  bool _mapViewportRefreshRunning = false;
  bool _mapViewportRefreshPending = false;
  int _cameraMoveRevision = 0;
  bool _cameraIsMoving = false;
  Timer? _externalOverlayProjectionTimer;
  bool _externalOverlayProjectionRunning = false;
  bool _externalOverlayProjectionPending = false;
  int _externalOverlayProjectionRequest = 0;
  bool _worldGalleryOpen = false;
  List<Memory> _worldGalleryMemories = const <Memory>[];
  String _worldGalleryTitle = 'BEN WORLD / ANI KEŞFİ';
  bool _worldGalleryOpening = false;
  bool _worldGalleryLoadingMore = false;
  bool _worldGalleryHasMore = false;
  int _worldGalleryTotalCount = 0;
  int? _worldGalleryNextCursor;
  MemoryMapBounds? _worldGalleryBounds;
  String _worldGalleryPostType = 'all';
  String _worldGalleryMediaType = 'all';
  int _worldGalleryRequestId = 0;
  bool _showMemoryLayer = true;
  bool _showSponsoredLayer = true;
  bool _showFeaturedPlaceLayer = true;
  bool _showCommunityEventLayer = true;
  final bool _cinematic = true;
  bool _streetMode = false;
  _MapContentFilter _contentFilter = _MapContentFilter.all;
  _MapMediaFilter _mediaFilter = _MapMediaFilter.all;
  Memory? _selectedMemory;
  LatLng? _initialCenter;
  bool _initialCenterReady = false;
  final LocationService _locationService = LocationService();
  late final WorldRegionResolver _regionResolver;
  String? _currentRegionLabel;
  WorldRegion? _currentWorldRegion;
  WorldPlace? _activeWorldPlace;
  final TextEditingController _placeSearchController = TextEditingController();
  List<WorldPlace> _placeSearchResults = const <WorldPlace>[];
  WorldPlaceBounds? _selectedPlaceBounds;
  String? _selectedPlaceName;
  bool _placeSearchRunning = false;
  bool _placeSearchExpanded = false;
  bool _placeSearchPerformed = false;
  String? _placeSearchNotice;
  int _placeSearchRequestId = 0;
  int _placeSelectionRequestId = 0;

  double _zoom = 15.2;
  List<Memory> _visibleDiscoveryMemories = const <Memory>[];
  int _visibleDiscoveryCount = 0;
  String _visibleDiscoverySignature = '';
  int _discoveryRequestId = 0;
  double _bearing = 22;
  double _tilt = 58;
  LatLng _target = const LatLng(41.0082, 28.9784);

  late final AnimationController _pulseController;

  List<Memory> get _mapMemorySource {
    final viewerId = AuthService.currentUser?.id;
    List<Memory> source;

    if (widget.profilePreview) {
      // Profile is a personal memory world; it never inherits public discovery filters.
      final byId = <String, Memory>{
        for (final memory in _profileOwnMemories)
          if (!memory.isExpired &&
              (memory.ownerId == null || memory.ownerId == viewerId))
            memory.id: memory,
      };
      for (final memory in widget.memories) {
        if (!memory.isExpired &&
            (memory.ownerId == null || memory.ownerId == viewerId)) {
          byId.putIfAbsent(memory.id, () => memory);
        }
      }
      source = byId.values.toList(growable: false);
    } else if (!_viewportQuerySucceeded ||
        _viewportQueryPostType != _currentMapPostType ||
        _viewportQueryMediaType != _currentMapMediaType) {
      // Local feed remains a responsive fallback while the filtered request refreshes.
      source = widget.memories;
    } else {
      final byId = <String, Memory>{
        for (final memory in _viewportMemories) memory.id: memory,
      };
      if (viewerId != null) {
        // Keep this account's unsynced drafts without importing another user's
        // stale feed rows into the server-authorized viewport.
        for (final memory in widget.memories) {
          if (memory.ownerId == viewerId) {
            byId.putIfAbsent(memory.id, () => memory);
          }
        }
      }
      source = byId.values.toList(growable: false);
    }

    if (widget.profilePreview || _mediaFilter == _MapMediaFilter.all) {
      return source;
    }
    return source
        .where((memory) => memory.type.name == _currentMapMediaType)
        .toList(growable: false);
  }

  List<Memory> get _locatedMemories =>
      WorldMemoryProjection.locatedMemories(_mapMemorySource);

  String get _currentMapPostType => switch (_contentFilter) {
        _MapContentFilter.all => 'all',
        _MapContentFilter.stories => 'story',
        _MapContentFilter.memories => 'memory',
      };

  String get _currentMapMediaType => switch (_mediaFilter) {
        _MapMediaFilter.all => 'all',
        _MapMediaFilter.photo => 'photo',
        _MapMediaFilter.video => 'video',
        _MapMediaFilter.music => 'music',
        _MapMediaFilter.location => 'location',
        _MapMediaFilter.text => 'text',
      };

  String get toolbarContentFilter => switch (_contentFilter) {
        _MapContentFilter.all => 'Tümü',
        _MapContentFilter.stories => 'Story',
        _MapContentFilter.memories => 'Kalıcı',
      };

  String get toolbarMediaFilter => switch (_mediaFilter) {
        _MapMediaFilter.all => 'Tür',
        _MapMediaFilter.photo => 'Fotoğraf',
        _MapMediaFilter.video => 'Video',
        _MapMediaFilter.music => 'Müzik',
        _MapMediaFilter.location => 'Konum',
        _MapMediaFilter.text => 'Yazı',
      };

  String? get toolbarLocationLabel =>
      _selectedPlaceName?.trim().isNotEmpty == true
          ? _selectedPlaceName
          : _currentRegionLabel;

  bool get toolbarStreetMode => _streetMode;

  bool get toolbarLayersCustomized =>
      !_showMemoryLayer ||
      !_showSponsoredLayer ||
      !_showFeaturedPlaceLayer ||
      !_showCommunityEventLayer;

  void setToolbarContentFilter(String value) {
    final filter = switch (value) {
      'story' => _MapContentFilter.stories,
      'memory' => _MapContentFilter.memories,
      _ => _MapContentFilter.all,
    };
    _setContentFilter(filter);
  }

  void setToolbarMediaFilter(String value) {
    final filter = switch (value) {
      'photo' => _MapMediaFilter.photo,
      'video' => _MapMediaFilter.video,
      'music' => _MapMediaFilter.music,
      'location' => _MapMediaFilter.location,
      'text' => _MapMediaFilter.text,
      _ => _MapMediaFilter.all,
    };
    _setMediaFilter(filter);
  }

  void openMapLayersFromToolbar() => _showMapLayersSheet();

  void openLocationOverviewFromToolbar() {
    if (_selectedPlaceName?.trim().isNotEmpty == true) {
      unawaited(_openSelectedPlaceOverview());
    } else {
      unawaited(_openCityOverview());
    }
  }

  Future<void> toggleStreetModeFromToolbar() => _toggleStreetMode();

  Future<void> locateUserFromToolbar() => _locateUser();

  List<Memory> get _mapMemories => widget.profilePreview
      ? _locatedMemories
      : switch (_contentFilter) {
          _MapContentFilter.all => _locatedMemories,
          _MapContentFilter.stories =>
            _locatedMemories.where((memory) => memory.isStory).toList(growable: false),
          _MapContentFilter.memories =>
            _locatedMemories.where((memory) => !memory.isStory).toList(growable: false),
        };

  void _setContentFilter(_MapContentFilter filter) {
    if (_contentFilter == filter || !mounted) return;
    setState(() {
      _contentFilter = filter;
      _selectedMemory = null;
      _worldGalleryRequestId++;
      _worldGalleryOpen = false;
      _worldGalleryOpening = false;
      _worldGalleryLoadingMore = false;
      _worldGalleryHasMore = false;
      _worldTilePositions = const <_WorldTilePosition>[];
      _densityPositions = const <_MemoryDensityPosition>[];
      _densityCells = const <MemoryMapDensityCell>[];
      _densityQuerySignature = '';
      _densityQueryAt = null;
      _densityQuerySucceeded = false;
    });
    _worldTileProjectionRequest++;
    _densityRequestId++;
    _densityQueryPending = false;
    if (widget.profilePreview) {
      unawaited(_refreshMemoryDensity());
      unawaited(_refreshWorldTilePositions());
    } else {
      _scheduleMapViewportRefresh();
    }
  }

  void _setMediaFilter(_MapMediaFilter filter) {
    if (_mediaFilter == filter || !mounted) return;
    setState(() {
      _mediaFilter = filter;
      _selectedMemory = null;
      _worldGalleryRequestId++;
      _worldGalleryOpen = false;
      _worldGalleryOpening = false;
      _worldGalleryLoadingMore = false;
      _worldGalleryHasMore = false;
      _worldGalleryNextCursor = null;
      _worldTilePositions = const <_WorldTilePosition>[];
      _viewportQuerySignature = '';
      _viewportQueryAt = null;
      _densityQuerySignature = '';
      _densityQueryAt = null;
      _densityPositions = const <_MemoryDensityPosition>[];
      _densityCells = const <MemoryMapDensityCell>[];
      _densityQuerySucceeded = false;
    });
    _worldTileProjectionRequest++;
    _densityRequestId++;
    _densityQueryPending = false;
    if (widget.profilePreview) {
      unawaited(_refreshMemoryDensity());
      unawaited(_refreshWorldTilePositions());
    } else {
      _scheduleMapViewportRefresh();
    }
  }

  void _setMemoryLayerVisible(bool visible) {
    if (_showMemoryLayer == visible || !mounted) return;
    setState(() {
      _showMemoryLayer = visible;
      if (!visible) {
        _worldTilePositions = const <_WorldTilePosition>[];
        _densityPositions = const <_MemoryDensityPosition>[];
        _densityCells = const <MemoryMapDensityCell>[];
        _densityQuerySucceeded = false;
        _densityQuerySignature = '';
        _densityQueryAt = null;
      }
    });
    _worldTileProjectionRequest++;
    _densityRequestId++;
    _viewportQueryRequest++;
    if (visible) {
      // Re-enabling the memory layer must rebuild screen pins even when its
      // last server response is still within the viewport cache TTL.
      _viewportQueryAt = null;
      _densityQueryAt = null;
      _densityQuerySignature = '';
      _densityQuerySucceeded = false;
    }
    if (!visible) {
      _worldTileTimer?.cancel();
      _worldTileTimer = null;
      _worldTileProjectionPending = false;
    }
    if (visible && widget.profilePreview) {
      unawaited(_refreshMemoryDensity());
      unawaited(_refreshWorldTilePositions());
    } else if (!widget.profilePreview) {
      if (!visible) _clearVisibleDiscoveries();
      _scheduleMapViewportRefresh();
    } else {
      _clearVisibleDiscoveries();
    }
  }

  void _setSponsoredLayerVisible(bool visible) {
    if (_showSponsoredLayer == visible || !mounted) return;
    setState(() {
      _showSponsoredLayer = visible;
      if (!visible) {
        _mapAdPositions = const <_MapAdPosition>[];
      }
    });
    _mapAdsRequestId++;
    _externalOverlayProjectionRequest++;
    _scheduleMapViewportRefresh();
  }

  void _setFeaturedPlaceLayerVisible(bool visible) {
    if (_showFeaturedPlaceLayer == visible || !mounted) return;
    setState(() {
      _showFeaturedPlaceLayer = visible;
      if (!visible) {
        _featuredPlacePositions = const <_FeaturedPlaceMapPosition>[];
      }
    });
    _featuredPlacesRequestId++;
    _externalOverlayProjectionRequest++;
    _scheduleMapViewportRefresh();
  }

  void _setCommunityEventLayerVisible(bool visible) {
    if (_showCommunityEventLayer == visible || !mounted) return;
    setState(() {
      _showCommunityEventLayer = visible;
      if (!visible) {
        _clanEventGroups = const <_ClanEventMapGroup>[];
      }
    });
    _clanEventRequestId++;
    _externalOverlayProjectionRequest++;
    _scheduleMapViewportRefresh();
  }

  void _showMapLayersSheet() {
    if (!mounted || widget.profilePreview) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: false,
      builder: (sheetContext) => _WorldMapLayerSheet(
        showMemories: _showMemoryLayer,
        showSponsored: _showSponsoredLayer,
        showCommunityEvents: _showCommunityEventLayer,
        showFeaturedPlaces: _showFeaturedPlaceLayer,
        onMemoriesChanged: _setMemoryLayerVisible,
        onSponsoredChanged: _setSponsoredLayerVisible,
        onCommunityEventsChanged: _setCommunityEventLayerVisible,
        onFeaturedPlacesChanged: _setFeaturedPlaceLayerVisible,
      ),
    );
  }

  Future<void> _refreshViewportMemories({
    LatLngBounds? visibleBounds,
    int? cameraRevision,
  }) async {
    final activeCameraRevision = cameraRevision ?? _cameraMoveRevision;
    if (widget.profilePreview ||
        !_showMemoryLayer ||
        !_styleReady ||
        !mounted) {
      return;
    }
    final controller = _controller;
    if (controller == null ||
        !_isUsableController(controller) ||
        _memoryRepository is! MemoryMapRepositoryContract) {
      return;
    }
    // Keep the optional map capability explicitly typed after the guard so
    // Dart's analyzer does not lose the interface promotion across awaits.
    final mapRepository =
        _memoryRepository as MemoryMapRepositoryContract;

    if (_viewportQueryRunning) {
      // Discard the in-flight viewport response; after it settles, immediately
      // query the latest camera/filter state instead of flashing stale pins.
      _viewportQueryRequest++;
      _viewportQueryPending = true;
      return;
    }

    _viewportQueryRunning = true;
    final requestId = ++_viewportQueryRequest;
    try {
      final visible = visibleBounds ?? await controller.getVisibleRegion();
      if (!_isUsableController(controller) ||
          activeCameraRevision != _cameraMoveRevision ||
          requestId != _viewportQueryRequest ||
          !_showMemoryLayer ||
          !mounted) {
        return;
      }

      final bounds = MemoryMapBounds(
        south: math.min(
          visible.southwest.latitude,
          visible.northeast.latitude,
        ).toDouble(),
        west: visible.southwest.longitude,
        north: math.max(
          visible.southwest.latitude,
          visible.northeast.latitude,
        ).toDouble(),
        east: visible.northeast.longitude,
      );
      final postType = _currentMapPostType;
      final mediaType = _currentMapMediaType;
      final signature =
          '${WorldMapViewportSignature.create(
            south: bounds.south,
            west: bounds.west,
            north: bounds.north,
            east: bounds.east,
          )}:$postType:$mediaType';
      if (WorldMapViewportQueryCache.canReuse(
        requestedSignature: signature,
        cachedSignature: _viewportQuerySignature,
        cachedAt: _viewportQueryAt,
        now: DateTime.now(),
      )) {
        unawaited(_refreshVisibleDiscoveries(
          visibleBounds: visible,
          cameraRevision: activeCameraRevision,
        ));
        return;
      }

      const maxViewportMemories = 300;
      final byId = <String, Memory>{};
      int? beforeId;
      var hasMore = true;
      var totalCount = 0;

      while (hasMore && byId.length < maxViewportMemories) {
        final page = await mapRepository.listMapPage(
          bounds: bounds,
          postType: postType,
          mediaType: mediaType,
          limit: 100,
          beforeId: beforeId,
        );
        if (!mounted ||
            !_isUsableController(controller) ||
            activeCameraRevision != _cameraMoveRevision ||
            requestId != _viewportQueryRequest ||
            !_showMemoryLayer) {
          return;
        }

        totalCount = page.totalCount;
        for (final memory in page.items) {
          byId[memory.id] = memory;
        }

        final nextCursor = page.nextCursor;
        if (!page.hasMore ||
            page.items.isEmpty ||
            nextCursor <= 0 ||
            nextCursor == beforeId) {
          hasMore = false;
        } else {
          beforeId = nextCursor;
        }
      }

      if (!mounted ||
          !_isUsableController(controller) ||
          activeCameraRevision != _cameraMoveRevision ||
          requestId != _viewportQueryRequest ||
          !_showMemoryLayer) {
        return;
      }

      setState(() {
        _viewportMemories = byId.values.toList(growable: false);
        _viewportMemoryCount = totalCount;
        _viewportQueryPostType = postType;
        _viewportQueryMediaType = mediaType;
        _viewportQuerySignature = signature;
        _viewportQueryAt = DateTime.now();
        _viewportQuerySucceeded = true;
      });
      if (!widget.profilePreview) {
        final cellSize = (0.025 * math.pow(2, (12 - _zoom) / 2))
            .clamp(0.006, 1.0)
            .toDouble();
        final densitySignature =
            '${WorldMapViewportSignature.create(
              south: math.min(
                visible.southwest.latitude,
                visible.northeast.latitude,
              ).toDouble(),
              west: visible.southwest.longitude,
              north: math.max(
                visible.southwest.latitude,
                visible.northeast.latitude,
              ).toDouble(),
              east: visible.northeast.longitude,
            )}:$postType:$mediaType:${cellSize.toStringAsFixed(4)}';
        if (densitySignature != _densityQuerySignature) {
          // Keep a local, authorized preview of the newly loaded viewport
          // ready even while density is hidden at street zoom.
          final fallbackCells = _buildViewportDensityCells(
            cellSize,
            visibleBounds: visible,
          );
          setState(() {
            _densityCells = fallbackCells;
            _densityPositions = const <_MemoryDensityPosition>[];
            _densityQuerySucceeded = false;
          });
          if (WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom) &&
              fallbackCells.isNotEmpty) {
            unawaited(_projectMemoryDensity(
              controller,
              _densityRequestId,
              cameraRevision: activeCameraRevision,
            ));
          }
        }
      }
      _worldTileProjectionRequest++;
      // The shared discovery-shelf refresh may have started against the last
      // viewport records while this request was in flight. Reconcile it once
      // the new memory page has been committed, reusing the same camera bounds.
      unawaited(_refreshVisibleDiscoveries(
        visibleBounds: visible,
        cameraRevision: activeCameraRevision,
      ));
      if (visibleBounds == null) {
        unawaited(_refreshMemoryDensity());
      }
    } catch (error) {
      debugPrint('BEN World viewport query failed: $error');
      // Keep the last good viewport data (or the local feed fallback) during
      // temporary network/API failures. Camera movement must remain responsive.
    } finally {
      _viewportQueryRunning = false;
      if (_viewportQueryPending && mounted && _showMemoryLayer) {
        _viewportQueryPending = false;
        _scheduleMapViewportRefresh();
      } else {
        _viewportQueryPending = false;
      }
    }
  }


  List<MemoryMapDensityCell> _buildPersonalDensityCells(double cellSize) =>
      MemoryMapDensityFallbackBuilder.build(
        _profileOwnMemories,
        cellSize: cellSize,
      );

  List<MemoryMapDensityCell> _buildViewportDensityCells(
    double cellSize, {
    LatLngBounds? visibleBounds,
  }) {
    final memories = visibleBounds == null
        ? _mapMemories
        : _mapMemories.where(
            (memory) => _isInsideVisibleRegion(memory, visibleBounds),
          );
    return MemoryMapDensityFallbackBuilder.build(
      memories,
      cellSize: cellSize,
    );
  }

  Future<void> _refreshMemoryDensity({
    LatLngBounds? visibleBounds,
    int? cameraRevision,
  }) async {
    final activeCameraRevision = cameraRevision ?? _cameraMoveRevision;
    if (!_showMemoryLayer || !_styleReady || !mounted) {
      _densityRequestId++;
      _densityQueryPending = false;
      if (!_showMemoryLayer &&
          (_densityPositions.isNotEmpty || _densityCells.isNotEmpty)) {
        setState(() {
          _densityPositions = const <_MemoryDensityPosition>[];
          _densityCells = const <MemoryMapDensityCell>[];
          _densityQuerySucceeded = false;
          _densityQuerySignature = '';
          _densityQueryAt = null;
        });
      }
      return;
    }

    if (!WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
      // The density layer is only visually faded out at street zoom. Keep its
      // last authorized cells so zooming back out never exposes an empty gap.
      _densityRequestId++;
      _densityQueryPending = false;
      return;
    }

    final controller = _controller;
    if (controller == null ||
        !_isUsableController(controller) ||
        (!widget.profilePreview &&
            _memoryRepository is! MemoryMapRepositoryContract)) {
      return;
    }
    if (_densityQueryRunning) {
      _densityRequestId++;
      _densityQueryPending = true;
      _densityQuerySucceeded = false;
      return;
    }

    _densityQueryRunning = true;
    final requestId = ++_densityRequestId;
    try {
      if (widget.profilePreview) {
        final cellSize = (0.025 * math.pow(2, (12 - _zoom) / 2))
            .clamp(0.006, 1.0)
            .toDouble();
        final signature = 'personal:' +
            _profileOwnMemories
                .map((memory) => '${memory.id}:${memory.latitude}:${memory.longitude}')
                .join('|') +
            ':' +
            cellSize.toStringAsFixed(4);
        if (_densityQuerySucceeded && signature == _densityQuerySignature) {
          await _projectMemoryDensity(
            controller,
            requestId,
            cameraRevision: activeCameraRevision,
          );
          return;
        }
        if (!mounted ||
            !_isUsableController(controller) ||
            requestId != _densityRequestId ||
            !_showMemoryLayer ||
            !WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
          return;
        }
        setState(() {
          _densityCells = _buildPersonalDensityCells(cellSize);
          _densityQuerySignature = signature;
          _densityQuerySucceeded = true;
        });
        await _projectMemoryDensity(
            controller,
            requestId,
            cameraRevision: activeCameraRevision,
          );
        return;
      }

      final visible = visibleBounds ?? await controller.getVisibleRegion();
      if (!mounted ||
          !_isUsableController(controller) ||
          activeCameraRevision != _cameraMoveRevision ||
          requestId != _densityRequestId ||
          !_showMemoryLayer ||
          !WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
        return;
      }

      final bounds = MemoryMapBounds(
        south: math.min(
          visible.southwest.latitude,
          visible.northeast.latitude,
        ).toDouble(),
        west: visible.southwest.longitude,
        north: math.max(
          visible.southwest.latitude,
          visible.northeast.latitude,
        ).toDouble(),
        east: visible.northeast.longitude,
      );
      final postType = _currentMapPostType;
      final mediaType = _currentMapMediaType;
      final cellSize = (0.025 * math.pow(2, (12 - _zoom) / 2))
          .clamp(0.006, 1.0)
          .toDouble();
      final signature =
          '${WorldMapViewportSignature.create(
            south: bounds.south,
            west: bounds.west,
            north: bounds.north,
            east: bounds.east,
          )}:$postType:$mediaType:${cellSize.toStringAsFixed(4)}';
      if (WorldMapViewportQueryCache.canReuse(
        requestedSignature: signature,
        cachedSignature: _densityQuerySignature,
        cachedAt: _densityQueryAt,
        now: DateTime.now(),
      )) {
        await _projectMemoryDensity(
            controller,
            requestId,
            cameraRevision: activeCameraRevision,
          );
        return;
      }

      _densityQuerySucceeded = false;
      final fallbackCells = _buildViewportDensityCells(
        cellSize,
        visibleBounds: visible,
      );
      if (fallbackCells.isNotEmpty) {
        setState(() => _densityCells = fallbackCells);
        // Do not wait for the network aggregate before showing known memories.
        unawaited(_projectMemoryDensity(
          controller,
          requestId,
          cameraRevision: activeCameraRevision,
        ));
      }

      final mapRepository =
          _memoryRepository as MemoryMapRepositoryContract;
      final density = await mapRepository.listDensity(
        bounds: bounds,
        postType: postType,
        mediaType: mediaType,
        cellSize: cellSize,
        limit: 240,
      );
      if (!mounted ||
          !_isUsableController(controller) ||
          activeCameraRevision != _cameraMoveRevision ||
          requestId != _densityRequestId ||
          !_showMemoryLayer ||
          !WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
        return;
      }

      setState(() {
        _densityCells = density.cells.isNotEmpty
            ? density.cells
            : _buildViewportDensityCells(
                cellSize,
                visibleBounds: visible,
              );
        _densityQuerySignature = signature;
        _densityQueryAt = DateTime.now();
        _densityQuerySucceeded = true;
      });
      await _projectMemoryDensity(
            controller,
            requestId,
            cameraRevision: activeCameraRevision,
          );
    } catch (error) {
      debugPrint('BEN World density query failed: $error');
      // Density is supplemental and never blocks the 3D map.
    } finally {
      _densityQueryRunning = false;
      if (_densityQueryPending && mounted && _showMemoryLayer && WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
        _densityQueryPending = false;
        if (widget.profilePreview) {
          unawaited(_refreshMemoryDensity());
        } else {
          _scheduleMapViewportRefresh();
        }
      } else {
        _densityQueryPending = false;
      }
    }
  }

  Future<void> _reprojectCachedMemoryDensity() async {
    final controller = _controller;
    if (!_showMemoryLayer ||
        !_styleReady ||
        !mounted ||
        !WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom) ||
        controller == null ||
        !_isUsableController(controller)) {
      _densityProjectionPending = false;
      return;
    }

    if (_densityProjectionRunning) {
      _densityProjectionPending = true;
      return;
    }

    _densityProjectionRunning = true;
    try {
      if (_densityCells.isEmpty && !widget.profilePreview) {
        final visible = await controller.getVisibleRegion();
        if (!mounted ||
            !_isUsableController(controller) ||
            !WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
          return;
        }
        final cellSize = (0.025 * math.pow(2, (12 - _zoom) / 2))
            .clamp(0.006, 1.0)
            .toDouble();
        final fallbackCells = _buildViewportDensityCells(
          cellSize,
          visibleBounds: visible,
        );
        if (fallbackCells.isNotEmpty) {
          setState(() {
            _densityCells = fallbackCells;
            _densityQuerySucceeded = false;
          });
        }
      }
      if (_densityCells.isEmpty) return;
      await _projectMemoryDensity(
        controller,
        _densityRequestId,
        cameraRevision: _cameraMoveRevision,
      );
    } finally {
      _densityProjectionRunning = false;
      if (_densityProjectionPending && mounted) {
        _densityProjectionPending = false;
        // A camera-idle refresh may have arrived while the final gesture
        // projection was running. Run one settled pass instead of dropping it.
        if (_cameraIsMoving || _worldTileTimer == null) {
          unawaited(_reprojectCachedMemoryDensity());
        }
      } else {
        _densityProjectionPending = false;
      }
    }
  }

  Future<void> _projectMemoryDensity(
    MapLibreMapController controller,
    int requestId, {
    int? cameraRevision,
  }) async {
    final projectionZoom = _zoom;
    final points = await WorldMapProjectionBatch.project(
      _densityCells.take(240),
      (cell) async {
        try {
          final point = await controller.toScreenLocation(
            LatLng(cell.latitude, cell.longitude),
          );
          return _MemoryDensityPosition(
            cell: cell,
            center: Offset(point.x.toDouble(), point.y.toDouble()),
            diameter: MemoryMapDensityVisualPolicy.diameterFor(
              count: cell.count,
              zoom: projectionZoom,
            ),
          );
        } catch (_) {
          return null;
        }
      },
    );
    if (!mounted ||
        !_isUsableController(controller) ||
        (cameraRevision != null &&
            cameraRevision != _cameraMoveRevision &&
            !_cameraIsMoving) ||
        requestId != _densityRequestId) {
      return;
    }
    _memoryDensityFadeStep =
        (WorldMapZoomLevelPolicy.memoryDensityOpacity(projectionZoom) * 20)
            .round();
    setState(() {
      _densityPositions = points
          .whereType<_MemoryDensityPosition>()
          .where((point) =>
              point.center.dx.isFinite &&
              point.center.dy.isFinite &&
              point.center.dx >= -120 &&
              point.center.dy >= -120)
          .toList(growable: false);
    });
  }

  /// The shared BEN top bar edits the same controller used by World search.
  TextEditingController get placeSearchController => _placeSearchController;

  /// Opens the compact place search from the shared BEN top bar.
  void openPlaceSearch() {
    if (!mounted || widget.profilePreview) return;
    setState(() => _placeSearchExpanded = true);
  }

  /// Runs a search submitted from the shared BEN top bar.
  void submitPlaceSearch() {
    if (!mounted || widget.profilePreview) return;
    unawaited(_searchPlaces());
  }

  /// Closes the place-search results layer from the shared BEN top bar.
  void closePlaceSearch() {
    if (!mounted) return;
    _closePlaceSearch();
  }

  void _closePlaceSearch() {
    FocusManager.instance.primaryFocus?.unfocus();
    _placeSearchRequestId++;
    _placeSearchController.clear();
    setState(() {
      _placeSearchExpanded = false;
      _placeSearchRunning = false;
      _placeSearchResults = const <WorldPlace>[];
      _placeSearchNotice = null;
      _placeSearchPerformed = false;
    });
  }

  Future<void> _searchPlaces() async {
    final query = _placeSearchController.text.trim();
    if (query.length < 3) {
      // Invalidate any older network response so it cannot replace this
      // short-query notice after the user has already changed the input.
      _placeSearchRequestId++;
      _discoveryRequestId++;
      setState(() {
        _selectedPlaceBounds = null;
        _selectedPlaceName = null;
        _placeSearchNotice = 'Arama için en az 3 karakter yaz.';
        _placeSearchResults = const <WorldPlace>[];
        _placeSearchRunning = false;
        _placeSearchPerformed = true;
        _visibleDiscoveryMemories = const <Memory>[];
        _visibleDiscoveryCount = 0;
        _visibleDiscoverySignature = '';
      });
      unawaited(_refreshVisibleDiscoveries());
      return;
    }
    if (widget.worldRepository is! WorldPlaceSearchRepositoryContract) {
      _placeSearchRequestId++;
      _discoveryRequestId++;
      setState(() {
        _selectedPlaceBounds = null;
        _selectedPlaceName = null;
        _placeSearchNotice = 'Yer arama bu sunucuda etkin değil.';
        _placeSearchResults = const <WorldPlace>[];
        _placeSearchRunning = false;
        _visibleDiscoveryMemories = const <Memory>[];
        _visibleDiscoveryCount = 0;
        _visibleDiscoverySignature = '';
      });
      unawaited(_refreshVisibleDiscoveries());
      return;
    }

    final repository =
        widget.worldRepository as WorldPlaceSearchRepositoryContract;
    final requestId = ++_placeSearchRequestId;
    FocusManager.instance.primaryFocus?.unfocus();
    _discoveryRequestId++;
    setState(() {
      _selectedPlaceBounds = null;
      _selectedPlaceName = null;
      _placeSearchRunning = true;
      _placeSearchPerformed = true;
      _placeSearchNotice = null;
      _placeSearchResults = const <WorldPlace>[];
      _visibleDiscoveryMemories = const <Memory>[];
      _visibleDiscoveryCount = 0;
      _visibleDiscoverySignature = '';
    });
    unawaited(_refreshVisibleDiscoveries());
    try {
      final places = await repository.searchPlaces(query, limit: 6);
      if (!mounted || requestId != _placeSearchRequestId) return;
      setState(() {
        _placeSearchResults = places;
        _placeSearchNotice =
            places.isEmpty ? 'Bu aramayla eşleşen yer bulunamadı.' : null;
      });
    } catch (_) {
      if (!mounted || requestId != _placeSearchRequestId) return;
      setState(() {
        _placeSearchResults = const <WorldPlace>[];
        _placeSearchNotice =
            'Yer arama şu anda kullanılamıyor. Biraz sonra tekrar dene.';
      });
    } finally {
      if (mounted && requestId == _placeSearchRequestId) {
        setState(() => _placeSearchRunning = false);
      }
    }
  }

  double _placeDiscoveryZoom(WorldPlace place) =>
      WorldPlaceNavigationPolicy.zoomForCategory(place.category);

  Future<void> _selectPlace(WorldPlace place) async {
    final selectionRequestId = ++_placeSelectionRequestId;
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final point = LatLng(place.latitude, place.longitude);
    final targetZoom = _placeDiscoveryZoom(place);
    final targetTilt = WorldPlaceNavigationPolicy.tiltForZoom(
      targetZoom,
      currentTilt: _tilt,
    );
    _discoveryRequestId++;
    _worldGalleryRequestId++;
    setState(() {
      _placeSearchExpanded = false;
      _selectedMemory = null;
      _selectedPlaceBounds = WorldPlaceNavigationPolicy.shouldFitBounds(place.bounds)
          ? place.bounds
          : null;
      _selectedPlaceName = place.name;
      _activeWorldPlace = place;
      _visibleDiscoveryMemories = const <Memory>[];
      _visibleDiscoveryCount = 0;
      _visibleDiscoverySignature = '';
      _worldGalleryOpen = false;
      _worldGalleryOpening = false;
      _worldGalleryLoadingMore = false;
      _worldGalleryHasMore = false;
      _worldGalleryMemories = const <Memory>[];
      _placeSearchResults = const <WorldPlace>[];
      _placeSearchNotice = null;
      _placeSearchPerformed = false;
    });
    FocusManager.instance.primaryFocus?.unfocus();

    try {
      final placeBounds = place.bounds;
      if (WorldPlaceNavigationPolicy.shouldFitBounds(placeBounds)) {
        final bounds = LatLngBounds(
          southwest: LatLng(placeBounds!.south, placeBounds.west),
          northeast: LatLng(placeBounds.north, placeBounds.east),
        );

        // Fit the real provider boundary into the usable map canvas, leaving
        // room for the top search/filter controls and the lower discovery shelf.
        await controller.animateCamera(
          CameraUpdate.newLatLngBounds(
            bounds,
            left: 44,
            top: widget.embedded ? 132 : 218,
            right: 44,
            bottom: 176,
          ),
          duration: const Duration(milliseconds: 950),
        );
        if (!mounted || !_isUsableController(controller)) return;

        // newLatLngBounds computes the best fit but resets pitch and bearing.
        // Reapply BEN's 3D camera presentation immediately after reading the fit.
        final fittedCamera = await controller.queryCameraPosition();
        if (fittedCamera != null && _isUsableController(controller)) {
          final fittedTilt = WorldPlaceNavigationPolicy.tiltForZoom(
            fittedCamera.zoom,
            currentTilt: _tilt,
          );
          await controller.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: fittedCamera.target,
                zoom: fittedCamera.zoom,
                tilt: fittedTilt,
                bearing: _bearing,
              ),
            ),
            duration: const Duration(milliseconds: 360),
          );
        } else {
          // A native camera read can be unavailable during style transitions.
          // Preserve navigation and 3D even if the provider bounds cannot be
          // queried back after fitting.
          await controller.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: point,
                zoom: targetZoom,
                tilt: targetTilt,
                bearing: _bearing,
              ),
            ),
            duration: const Duration(milliseconds: 500),
          );
        }
      } else {
        // A result without meaningful bounds is a point (for example a venue).
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: point,
              zoom: targetZoom,
              tilt: targetTilt,
              bearing: _bearing,
            ),
          ),
          duration: const Duration(milliseconds: 950),
        );
      }

      if (!mounted || !_isUsableController(controller)) return;
      // Place discovery and its gallery use the selected place's full provider
      // boundary when present; the visible map pins remain viewport-scoped.
      if (selectionRequestId != _placeSelectionRequestId) return;
      unawaited(_refreshVisibleDiscoveries());
      _showSearchedPlaceContext(place);
    } catch (_) {
      if (!mounted || !_isUsableController(controller)) return;
      try {
        // Keep navigation available if a provider supplies a malformed or
        // unsupported camera extent on a particular platform.
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: point,
              zoom: targetZoom,
              tilt: targetTilt,
              bearing: _bearing,
            ),
          ),
          duration: const Duration(milliseconds: 700),
        );
        if (mounted && selectionRequestId == _placeSelectionRequestId) {
          unawaited(_refreshVisibleDiscoveries());
          _showSearchedPlaceContext(place);
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Seçilen konuma gidilemedi.')),
        );
      }
    }
  }

  void _showSearchedPlaceContext(WorldPlace place) {
    final memoryMapRepository = _memoryRepository is MemoryMapRepositoryContract
        ? _memoryRepository as MemoryMapRepositoryContract
        : null;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _WorldPlaceContextSheet(
        place: place,
        memoryMapRepository: memoryMapRepository,
        socialRepository: widget.socialRepository,
        worldEventsRepository: widget.worldRepository is WorldMapEventsRepositoryContract
            ? widget.worldRepository as WorldMapEventsRepositoryContract
            : null,
        postType: _currentMapPostType,
        mediaType: _currentMapMediaType,
        showMemories: _showMemoryLayer,
        showCommunityEvents: _showCommunityEventLayer,
        onMemorySelected: (memory) {
          Navigator.of(sheetContext).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _selectMemory(memory.id, fallbackMemory: memory);
          });
        },
        onEventSelected: (event) {
          Navigator.of(sheetContext).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showMapEventDetails(event);
          });
        },
      ),
    );
  }

  Future<void> _zoomToDensity(_MemoryDensityPosition density) async {
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(density.cell.latitude, density.cell.longitude),
          zoom: math.min(16.5, _zoom + 2.6).toDouble(),
          tilt: math.max(_tilt, 52),
          bearing: _bearing,
        ),
      ),
      duration: const Duration(milliseconds: 650),
    );
  }

  Future<void> _handleWorldTileTap(_WorldTilePosition tile) async {
    if (widget.profilePreview) {
      _openWorldGallery(
        tile.memories,
        title: tile.isCluster
            ? 'AĞACIM / KÜME ANILARI'
            : 'AĞACIM / KİŞİSEL ANI',
      );
      return;
    }
    if (!tile.isCluster) {
      _openWorldGallery(tile.memories);
      return;
    }

    final target = _clusterCameraTarget(tile);
    final shouldZoom = MapMemoryClusterInteractionPolicy.shouldZoomOnTap(
      isCluster: tile.isCluster,
      isProfilePreview: widget.profilePreview,
      hasDistinctLocations:
          target != null && !target.isEffectivelySameLocation,
    );
    if (shouldZoom && await _zoomToWorldTileCluster(tile, target: target)) {
      return;
    }

    // Co-located clusters cannot be separated by zoom. Open their complete
    // gallery instead; if a camera transition fails, keep discovery available.
    _openWorldTileClusterGallery(tile);
  }

  MapClusterCameraTarget? _clusterCameraTarget(_WorldTilePosition tile) {
    if (!tile.isCluster) return null;
    return MapClusterCameraTarget.fromCoordinates(
      tile.memories.map((memory) => MapClusterCoordinate(
        latitude: memory.latitude!,
        longitude: memory.longitude!,
      )),
    );
  }

  void _openWorldTileClusterGallery(_WorldTilePosition tile) {
    if (widget.profilePreview) {
      _openWorldGallery(tile.memories, title: 'AĞACIM / KÜME ANILARI');
      return;
    }
    _openWorldGallery(tile.memories, title: 'BEN WORLD / KÜME KEŞFİ');

    final target = _clusterCameraTarget(tile);
    if (target == null) return;

    final bounds = target.paddedBounds;
    unawaited(_openViewportGallery(
      boundsOverride: MemoryMapBounds(
        south: bounds.south,
        west: bounds.west,
        north: bounds.north,
        east: bounds.east,
      ),
      title: 'BEN WORLD / KÜME KEŞFİ',
      fallbackMemories: tile.memories,
    ));
  }

  Future<bool> _zoomToWorldTileCluster(
    _WorldTilePosition tile, {
    MapClusterCameraTarget? target,
  }) async {
    if (!tile.isCluster) return false;
    final cameraTarget = target ?? _clusterCameraTarget(tile);
    if (cameraTarget == null || cameraTarget.isEffectivelySameLocation) {
      return false;
    }

    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return false;
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(cameraTarget.latitude, cameraTarget.longitude),
            zoom: math.min(20, _zoom + 2.4).toDouble(),
            tilt: math.max(_tilt, 58).toDouble(),
            bearing: _bearing,
          ),
        ),
        duration: const Duration(milliseconds: 700),
      );
      return mounted && _isUsableController(controller);
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _regionResolver = WorldRegionResolver(
      repository: widget.worldRepository,
      onResolved: (region) {
        if (!mounted) return;
        final label = region.region.trim();
        final changed = label != _currentRegionLabel ||
            region.country != _currentWorldRegion?.country;
        if (changed) {
          setState(() {
            _currentWorldRegion = region;
            _currentRegionLabel = label.isNotEmpty ? label : null;
          });
        } else {
          _currentWorldRegion = region;
        }
      },
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _prepareInitialCamera();
    if (widget.profilePreview) {
      unawaited(_loadProfileOwnMemories());
    }
  }

  Future<void> _loadProfileOwnMemories() async {
    final requestId = ++_profileOwnMemoriesRequestId;
    final userId = AuthService.currentUser?.id;
    if (userId == null || userId <= 0) {
      if (!mounted || !widget.profilePreview) return;
      setState(() {
        _profileOwnMemories = widget.memories
            .where((memory) =>
                !memory.isExpired &&
                (memory.ownerId == null || memory.ownerId == userId))
            .toList(growable: false);
      });
      _worldTileProjectionRequest++;
      unawaited(_refreshWorldTilePositions());
      unawaited(_refreshMemoryDensity());
      return;
    }

    try {
      final memories = await _memoryRepository.list(
        scope: 'discover',
        userId: userId,
        limit: 100,
      );
      if (!mounted ||
          !widget.profilePreview ||
          requestId != _profileOwnMemoriesRequestId) {
        return;
      }

      final byId = <String, Memory>{
        for (final memory in memories)
          if (!memory.isExpired &&
              (memory.ownerId == null || memory.ownerId == userId))
            memory.id: memory,
      };
      for (final memory in widget.memories) {
        if (!memory.isExpired &&
            (memory.ownerId == null || memory.ownerId == userId)) {
          byId.putIfAbsent(memory.id, () => memory);
        }
      }

      setState(() {
        _profileOwnMemories = byId.values.toList(growable: false)
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      });
      _worldTileProjectionRequest++;
      unawaited(_refreshWorldTilePositions());
      unawaited(_refreshMemoryDensity());
    } catch (_) {
      if (!mounted ||
          !widget.profilePreview ||
          requestId != _profileOwnMemoriesRequestId) {
        return;
      }
      setState(() {
        _profileOwnMemories = widget.memories
            .where((memory) =>
                !memory.isExpired &&
                (memory.ownerId == null || memory.ownerId == userId))
            .toList(growable: false);
      });
      _worldTileProjectionRequest++;
      unawaited(_refreshWorldTilePositions());
      unawaited(_refreshMemoryDensity());
    }
  }

  Future<void> _prepareInitialCamera() async {
    final focused = widget.focusMemory;
    if (focused?.hasLocation == true) {
      _initialCenter = LatLng(focused!.latitude!, focused.longitude!);
      _initialCenterReady = true;
      if (mounted) setState(() {});
      return;
    }

    // Do not create the native map over an arbitrary/sea coordinate.
    // Resolve the best available location first, then create MapLibre once.
    try {
      final result = await _locationService.getCurrent(context, showFeedback: false);
      if (result.snapshot != null) {
        final point = LatLng(
          result.snapshot!.latLng.latitude,
          result.snapshot!.latLng.longitude,
        );
        _initialCenter = point;
      }
    } catch (_) {}

    if (_initialCenter == null) {
      final first = _locatedMemories.firstOrNull;
      _initialCenter = first == null
          ? const LatLng(41.0082, 28.9784)
          : LatLng(first.latitude!, first.longitude!);
    }

    _initialCenterReady = true;
    if (mounted) setState(() {});
  }

  bool _isUsableController(MapLibreMapController controller) =>
      mounted && identical(_controller, controller) && !controller.isDisposed;

  Future<void> _enqueueAnnotationUpdate(
    MapLibreMapController controller,
    Future<void> Function() update,
  ) {
    final scheduled = _annotationQueue.then((_) async {
      if (!_isUsableController(controller) || !_styleReady) return;
      await update();
    });
    _annotationQueue = scheduled.catchError((Object _) {});
    return scheduled;
  }

  String _markerSignature(List<Memory> memories) =>
      WorldMemoryProjection.locatedMemories(memories)
          .map((memory) =>
              '${memory.id}:${memory.latitude}:${memory.longitude}')
          .join('|');

  @override
  void didUpdateWidget(covariant Ben3DMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.profilePreview != oldWidget.profilePreview) {
      _mapViewportRefreshTimer?.cancel();
      _mapViewportRefreshTimer = null;
      _mapViewportRefreshPending = false;
      _cameraMoveRevision++;
      _externalOverlayProjectionTimer?.cancel();
      _externalOverlayProjectionTimer = null;
      _externalOverlayProjectionRequest++;
      _clanEventRequestId++;
      _mapAdsRequestId++;
      _clanEventQuerySignature = '';
      _clanEventQueryAt = null;
      _clanEventData = const <Map<String, dynamic>>[];
      _clanEventGroups = const <_ClanEventMapGroup>[];
      _worldEventData = const <Map<String, dynamic>>[];
      _worldEventQuerySignature = '';
      _worldEventQueryAt = null;
      _mapAdsQuerySignature = '';
      _mapAdsQueryAt = null;
      _mapAdsData = const <Map<String, dynamic>>[];
      _mapAdPositions = const <_MapAdPosition>[];
      _featuredPlacesQuerySignature = '';
      _featuredPlacesQueryAt = null;
      _featuredPlacesData = const <Map<String, dynamic>>[];
      _featuredPlacePositions = const <_FeaturedPlaceMapPosition>[];
      _featuredPlacesRequestId++;
      _viewportQueryRequest++;
      _densityRequestId++;
      _discoveryRequestId++;
      _viewportQueryPending = false;
      _densityQueryPending = false;
      _visibleDiscoveryMemories = const <Memory>[];
      _visibleDiscoveryCount = 0;
      _visibleDiscoverySignature = '';
      if (widget.profilePreview) {
        _worldTilePositions = const <_WorldTilePosition>[];
        _densityPositions = const <_MemoryDensityPosition>[];
        _densityCells = const <MemoryMapDensityCell>[];
        unawaited(_loadProfileOwnMemories());
      } else {
        _profileOwnMemoriesRequestId++;
        _viewportQuerySignature = '';
        _densityQuerySignature = '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.profilePreview || !_styleReady) return;
          _scheduleMapViewportRefresh();
        });
      }
    }

    final selectedId = _selectedMemory?.id;
    if (selectedId != null) {
      Memory? refreshedSelection;
      for (final memory in _mapMemorySource) {
        if (memory.id == selectedId && !memory.isExpired) {
          refreshedSelection = memory;
          break;
        }
      }
      // Keep the selected info card in sync after editing, or close it when
      // the selected memory was deleted from the server.
      _selectedMemory = refreshedSelection;
    }

    final next = widget.focusMemory;
    final focusRequestChanged =
        widget.focusRequestId != oldWidget.focusRequestId ||
        next?.id != oldWidget.focusMemory?.id;
    if (focusRequestChanged &&
        next != null &&
        next.hasLocation &&
        !next.isExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusRequestedMemory();
      });
    }

    // MainScreen refreshes memories while this native map can remain mounted.
    // Reconcile annotations when the server adds, removes or relocates a pin.
    if (_markerSignature(oldWidget.memories) != _markerSignature(widget.memories) &&
        _styleReady && _showMemoryLayer) {
      if (widget.profilePreview) {
        // Refresh the owner's server-backed list too, so deleted or newly
        // created personal memories cannot leave stale pins on the profile.
        _worldTilePositions = const <_WorldTilePosition>[];
        unawaited(_loadProfileOwnMemories());
      } else {
        _viewportQuerySignature = '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final controller = _controller;
          if (controller == null) return;
          _scheduleMapViewportRefresh();
          unawaited(
            _enqueueAnnotationUpdate(
              controller,
              () => _addBenMemoryLayer(controller),
            ).then((_) {
              _scheduleMapViewportRefresh();
              _schedulePreviewSnapshot(controller);
            }).catchError((Object _) {}),
          );
        });
      }
    }
  }

  @override
  void dispose() {
    _previewSnapshotTimer?.cancel();
    _worldTileTimer?.cancel();
    _regionResolver.dispose();
    _worldTileProjectionRequest++;
    _viewportQueryRequest++;
    _pulseController.dispose();
    _placeSearchRequestId++;
    _densityRequestId++;
    _clanEventRequestId++;
    _featuredPlacesRequestId++;
    _mapViewportRefreshTimer?.cancel();
    _externalOverlayProjectionTimer?.cancel();
    _externalOverlayProjectionRequest++;
    _placeSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final center = _initialCenter ?? const LatLng(41.0082, 28.9784);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (!_initialCenterReady)
            const Center(
              child: CircularProgressIndicator(color: BenTokens.cyan),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                // iOS MapLibre can abort during camera interaction if its
                // native view is initialized before the first non-zero layout.
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                if (!width.isFinite ||
                    !height.isFinite ||
                    width < 2 ||
                    height < 2) {
                  return const SizedBox.shrink();
                }
                return MapLibreMap(
                  key: const ValueKey('ben-world-maplibre-native'),
                  initialCameraPosition: CameraPosition(
                    target: center,
                    zoom: _zoom,
                    tilt: _tilt,
                    bearing: _bearing,
                  ),
                  styleString: _style,
                  compassEnabled: false,
                  trackCameraPosition: true,
                  annotationOrder: const [
                    AnnotationType.line,
                    AnnotationType.circle,
                    AnnotationType.symbol,
                    AnnotationType.fill,
                  ],
                  rotateGesturesEnabled: true,
                  tiltGesturesEnabled: true,
                  scrollGesturesEnabled: true,
                  zoomGesturesEnabled: true,
                  // BEN World shows memories only, never the viewer's live location dot.
                  myLocationEnabled: false,
                  myLocationTrackingMode: MyLocationTrackingMode.none,
                  onMapCreated: (controller) {
                    _controller = controller;
                    _styleReady = false;
                    _styleLoading = false;
                  },
                  onStyleLoadedCallback: _onStyleLoaded,
                  onCameraMove: (position) {
                    _cameraMoveRevision++;
                    _cameraIsMoving = true;
                    _zoom = position.zoom;
                    _syncMemoryDensityFade(position.zoom);
                    _bearing = position.bearing;
                    _tilt = position.tilt;
                    _target = position.target;
                    _scheduleWorldTileProjection();
                    _scheduleExternalOverlayProjection();
                  },
                  onCameraIdle: _onCameraIdle,
                );
              },
            ),
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _cinematic ? 1 : 0,
              duration: const Duration(milliseconds: 280),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xC6000000),
                      Color(0x00000000),
                      Color(0x16000000),
                      Color(0xE3000000),
                    ],
                    stops: [0, .18, .62, 1],
                  ),
                ),
              ),
            ),
          ),
          if (_showMemoryLayer ||
              _mapAdPositions.isNotEmpty ||
              _featuredPlacePositions.isNotEmpty ||
              (!widget.profilePreview && _clanEventGroups.isNotEmpty))
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final height = constraints.maxHeight;
                  final safeTop = widget.embedded ? 116.0 : 212.0;
                  final safeBottom = 154.0;
                  if (width < 40 || height - safeBottom <= safeTop) {
                    return const SizedBox.shrink();
                  }

                  bool nearViewport(Offset center) =>
                      center.dx >= -120 &&
                      center.dx <= width + 120 &&
                      center.dy >= safeTop - 120 &&
                      center.dy <= height - safeBottom + 120;

                  final pinScale = WorldMapPinScalePolicy.scaleForZoom(_zoom);
                  final candidates = <WorldMapOverlayCandidate<Object>>[];

                  if (_showMemoryLayer) {
                    final densityOpacity =
                        WorldMapZoomLevelPolicy.memoryDensityOpacity(_zoom);
                    for (final density in _densityPositions) {
                      if (densityOpacity <= 0 || !nearViewport(density.center)) continue;
                      candidates.add(WorldMapOverlayCandidate<Object>(
                        key: 'density:${density.cell.latitude.toStringAsFixed(4)}:${density.cell.longitude.toStringAsFixed(4)}',
                        kind: WorldMapOverlayKind.density,
                        value: density,
                        anchorX: density.center.dx,
                        anchorY: density.center.dy,
                        width: density.diameter,
                        height: density.diameter,
                        priority: 15,
                        maxDisplacement: 144,
                      ));
                    }
                    for (final tile in _worldTilePositions) {
                      if (!nearViewport(tile.center)) continue;
                      candidates.add(WorldMapOverlayCandidate<Object>(
                        key: WorldMapOverlayIdentity.stableKey(
                          'memory',
                          tile.memories.map((memory) => memory.id.toString()),
                        ),
                        kind: WorldMapOverlayKind.memory,
                        value: tile,
                        anchorX: tile.center.dx,
                        anchorY: tile.center.dy,
                        width: (tile.isCluster
                                ? tile.clusterDiameter
                                : WorldMapOverlayGeometry.memoryPinWidth) *
                            pinScale,
                        height: (tile.isCluster
                                ? tile.clusterDiameter
                                : WorldMapOverlayGeometry.memoryPinHeight) *
                            pinScale,
                        priority: 100,
                        anchor: tile.isCluster
                            ? WorldMapOverlayAnchor.center
                            : WorldMapOverlayAnchor.bottomCenter,
                        maxDisplacement: 220,
                      ));
                    }
                  }

                  for (final place in _featuredPlacePositions) {
                    if (!nearViewport(place.center)) continue;
                    final placeId = place.data['id']?.toString() ??
                        place.data['title']?.toString() ??
                        'featured-place';
                    candidates.add(WorldMapOverlayCandidate<Object>(
                      key: 'place:$placeId',
                      kind: WorldMapOverlayKind.place,
                      value: place,
                      anchorX: place.center.dx,
                      anchorY: place.center.dy,
                      width:
                          WorldMapOverlayGeometry.featuredPlacePinWidth * pinScale,
                      height:
                          WorldMapOverlayGeometry.featuredPlacePinHeight * pinScale,
                      priority: 84,
                      anchor: WorldMapOverlayAnchor.bottomCenter,
                      maxDisplacement: 138,
                    ));
                  }

                  for (final ad in _mapAdPositions) {
                    if (!nearViewport(ad.center)) continue;
                    final adId = ad.data['id']?.toString() ??
                        ad.data['business_name']?.toString() ??
                        'sponsored';
                    candidates.add(WorldMapOverlayCandidate<Object>(
                      key: 'sponsored:$adId',
                      kind: WorldMapOverlayKind.sponsored,
                      value: ad,
                      anchorX: ad.center.dx,
                      anchorY: ad.center.dy,
                      width:
                          WorldMapOverlayGeometry.sponsoredPinWidth * pinScale,
                      height:
                          WorldMapOverlayGeometry.sponsoredPinHeight * pinScale,
                      priority: 90,
                      anchor: WorldMapOverlayAnchor.bottomCenter,
                      maxDisplacement: 144,
                    ));
                  }

                  if (!widget.profilePreview && !_worldGalleryOpen) {
                    for (final group in _clanEventGroups) {
                      if (!nearViewport(group.center)) continue;
                      final eventIds = WorldMapOverlayIdentity.stableEventKey(
                        group.events.map(
                          (event) => (
                            event.data['event_source']?.toString() ?? 'clan',
                            event.data['event_id']?.toString() ?? '',
                          ),
                        ),
                      );
                      candidates.add(WorldMapOverlayCandidate<Object>(
                        key: eventIds,
                        kind: WorldMapOverlayKind.communityEvent,
                        value: group,
                        anchorX: group.center.dx,
                        anchorY: group.center.dy,
                        width:
                            WorldMapOverlayGeometry.communityEventPinWidth * pinScale,
                        height:
                            WorldMapOverlayGeometry.communityEventPinHeight * pinScale,
                        priority: 72,
                        anchor: WorldMapOverlayAnchor.bottomCenter,
                        maxDisplacement: 120,
                      ));
                    }
                  }

                  // First group nearby actionable map items across content types.
                  // Density glows remain their own low-priority background layer.
                  final densityCandidates = candidates
                      .where((candidate) =>
                          candidate.kind == WorldMapOverlayKind.density)
                      .toList(growable: false);
                  final pointCandidates=candidates.where((candidate)=>WorldMapClusterLayerPolicy.canCluster(candidate.kind)).toList(growable:false);
                  final independentCandidates=candidates.where((candidate)=>candidate.kind!=WorldMapOverlayKind.density&&!WorldMapClusterLayerPolicy.canCluster(candidate.kind)).toList(growable:false);
                  final unifiedClusters =
                      WorldMapClusterProjection.cluster<WorldMapOverlayCandidate<Object>>(
                    pointCandidates.map((candidate) =>
                        WorldMapClusterPoint<WorldMapOverlayCandidate<Object>>(
                          key: candidate.key,
                          kind: candidate.kind,
                          value: candidate,
                          x: candidate.anchorX,
                          y: candidate.anchorY,
                          itemCount: _mapOverlayItemCount(candidate.value),
                        )),
                    radius: WorldMapPinScalePolicy.clusterRadiusForFootprint(
                      zoomRadius: MapClusterProjection.radiusForZoom(_zoom),
                      markerWidth:
                          WorldMapOverlayGeometry.memoryPinWidth * pinScale,
                      markerHeight:
                          WorldMapOverlayGeometry.memoryPinHeight * pinScale,
                      spacing: 9,
                    ),
                  );
                  final unifiedCandidates=<WorldMapOverlayCandidate<Object>>[...densityCandidates,...independentCandidates];
                  for (final cluster in unifiedClusters) {
                    if (!cluster.isCluster) {
                      unifiedCandidates.add(cluster.points.single.value);
                      continue;
                    }
                    final members = cluster.points
                        .map((point) => point.value)
                        .toList(growable: false);
                    final priority = members
                        .map((candidate) => candidate.priority)
                        .reduce((a, b) => a > b ? a : b);
                    final displacement = members
                        .map((candidate) => candidate.maxDisplacement)
                        .reduce((a, b) => a > b ? a : b);
                    final group = _WorldMapMixedClusterGroup(
                      members: members,
                      composition: cluster.composition,
                    );
                    unifiedCandidates.add(WorldMapOverlayCandidate<Object>(
                      key: WorldMapOverlayIdentity.stableKey(
                        'mixed',
                        cluster.points.map((point) => point.key),
                      ),
                      kind: WorldMapOverlayKind.custom,
                      value: group,
                      anchorX: cluster.centerX,
                      anchorY: cluster.centerY,
                      width: 74 * pinScale,
                      height: 84 * pinScale,
                      priority: priority,
                      maxDisplacement: displacement,
                    ));
                  }

                  final placements = WorldMapOverlayLayout.layout<Object>(
                    unifiedCandidates,
                    viewport: WorldMapOverlayViewport(
                      left: 0,
                      top: safeTop,
                      right: width,
                      bottom: height - safeBottom,
                    ),
                    spacing: 9,
                  );
                  final connectors = placements
                      .where((placement) => placement.isDisplaced)
                      .toList(growable: false);

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _MapOverlayConnectorPainter(connectors),
                          ),
                        ),
                      ),
                      for (final placement in placements.reversed)
                        AnimatedPositioned(
                          key: ValueKey<String>(placement.candidate.key),
                          duration: const Duration(milliseconds: 190),
                          curve: Curves.easeOutCubic,
                          left: placement.centerX - placement.width / 2,
                          top: placement.centerY - placement.height / 2,
                          width: placement.width,
                          height: placement.height,
                          child: FittedBox(
                            fit: BoxFit.contain,
                            alignment: placement.candidate.anchor ==
                                    WorldMapOverlayAnchor.bottomCenter
                                ? Alignment.bottomCenter
                                : Alignment.center,
                            child: _buildMapOverlayWidget(placement),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          if (_worldGalleryOpen)
            Positioned.fill(
              child: PopScope<Object?>(
                canPop: false,
                onPopInvokedWithResult: (didPop, result) {
                  if (!didPop && mounted) {
                    _closeWorldGallery();
                  }
                },
                child: _WorldMemoryGalleryOverlay(
                  mediaRepository: widget.mediaRepository,
                  memories: _worldGalleryMemories,
                  title: _worldGalleryTitle,
                  totalCount: _worldGalleryTotalCount,
                  hasMore: _worldGalleryHasMore,
                  loadingMore: _worldGalleryLoadingMore,
                  onLoadMore: _loadMoreWorldGalleryMemories,
                  onClose: _closeWorldGallery,
                  onOpen: _openFullMemory,
                ),
              ),
            ),
          if (!widget.embedded)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Row(
                    children: [
                      _GlassButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Haritadan geri dön',
                        onTap: () => Navigator.pop(context),
                      ),
                      const Spacer(),
                      _GlassButton(
                        icon: _streetMode
                            ? Icons.explore_rounded
                            : Icons.directions_walk_rounded,
                        tooltip: _streetMode
                            ? 'Sokak keşif modunu kapat'
                            : 'Sokak keşif modunu aç',
                        active: _streetMode,
                        onTap: _toggleStreetMode,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.profilePreview)
            Positioned(
              top: 140,
              right: 14,
              child: SafeArea(
                top: false,
                child: _GlassButton(
                  icon: Icons.my_location_rounded,
                  tooltip: 'Konumuma git',
                  onTap: _locateUser,
                ),
              ),
            )
          else if (!widget.embedded)
            Positioned(
              top: 76,
              right: 14,
              child: SafeArea(
                top: false,
                child: _GlassButton(
                  icon: Icons.my_location_rounded,
                  tooltip: 'Konumuma git',
                  onTap: _locateUser,
                ),
              ),
            ),
          if (!widget.profilePreview && !widget.embedded)
            Positioned(
              top: 130,
              right: 14,
              child: SafeArea(
                top: false,
                child: _GlassButton(
                  icon: Icons.layers_rounded,
                  tooltip: 'Harita katmanlarını düzenle',
                  active: !_showMemoryLayer ||
                      !_showSponsoredLayer ||
                      !_showFeaturedPlaceLayer ||
                      !_showCommunityEventLayer,
                  onTap: _showMapLayersSheet,
                ),
              ),
            ),
          if (!widget.profilePreview && !widget.embedded && !_placeSearchExpanded)
            Positioned(
              left: 14,
              right: 68,
              top: widget.embedded ? 8 : 166,
              child: SafeArea(
                bottom: false,
                child: _MapContentFilterBar(
                  selected: _contentFilter,
                  onSelected: _setContentFilter,
                  mediaSelected: _mediaFilter,
                  onMediaSelected: _setMediaFilter,
                  locationLabel: _selectedPlaceName ?? _currentRegionLabel,
                  onLocationTap: _selectedPlaceName?.trim().isNotEmpty == true
                      ? _openSelectedPlaceOverview
                      : _openCityOverview,
                ),
              ),
            ),
          if (!widget.profilePreview &&
              (!widget.embedded || _placeSearchExpanded))
            Positioned(
              left: 14,
              right: 68,
              top: widget.embedded ? 8 : 118,
              child: SafeArea(
                bottom: false,
                child: _WorldPlaceSearchPanel(
                  controller: _placeSearchController,
                  showInput: !widget.embedded,
                  busy: _placeSearchRunning,
                  performed: _placeSearchPerformed,
                  notice: _placeSearchNotice,
                  results: _placeSearchResults,
                  onSearch: _searchPlaces,
                  onSelect: _selectPlace,
                  onClose: widget.embedded ? _closePlaceSearch : null,
                ),
              ),
            ),
          if (_streetMode)
            Positioned(
              left: 16,
              bottom: 168,
              child: SafeArea(
                top: false,
                child: _WalkPad(
                  onForward: () => _walk(1),
                  onBack: () => _walk(-1),
                  onLeft: () => _turn(-22),
                  onRight: () => _turn(22),
                ),
              ),
            ),
          if (!widget.profilePreview)
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: SafeArea(
                top: false,
                child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: (_worldGalleryOpen || _worldGalleryOpening)
                    ? const SizedBox.shrink(
                        key: ValueKey('world-discovery-hidden'),
                      )
                    : _selectedMemory == null
                        ? (_visibleDiscoveryMemories.isEmpty
                            ? _WorldHint(
                                key: const ValueKey('world-hint'),
                                onTap: _flyToNearestMemory,
                                onExploreAll: _openViewportGallery,
                                count: _visibleDiscoveryCount,
                              )
                            : _NearbyMemoriesShelf(
                                key: const ValueKey('nearby-memory-shelf'),
                                memories: _visibleDiscoveryMemories,
                                mediaRepository: widget.mediaRepository,
                                count: _visibleDiscoveryCount,
                                openingAll: _worldGalleryOpening,
                                placeName: _selectedPlaceName ?? _currentRegionLabel,
                                onOpenAll: _openViewportGallery,
                                onSelect: (memory) => _selectMemory(
                                  memory.id,
                                  fallbackMemory: memory,
                                ),
                              ))
                        : _Memory3DCard(
                        key: ValueKey(_selectedMemory!.id),
                        mediaRepository: widget.mediaRepository,
                        memory: _selectedMemory!,
                        onOpen: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => MemoryFullscreenViewer(
                              memory: _selectedMemory!,
                              memories: _mapMemorySource,
                              onDelete: widget.onDelete,
                              onRefresh: widget.onRefresh,
                              socialRepository: widget.socialRepository,
                              mediaRepository: widget.mediaRepository,
                              memoryRepository: _memoryRepository,
                              connectRepository: widget.connectRepository,
                              trustRepository: widget.trustRepository,
                            ),
                          ),
                        ),
                        onClose: _clearSelectedMemory,
                      ),
              ),
            ),
          ),
          if (_loading3D)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  int _mapOverlayItemCount(Object value) {
    if (value is _WorldTilePosition) return value.memories.length;
    if (value is _ClanEventMapGroup) return value.events.length;
    return 1;
  }

  void _openMapOverlayCandidate(
    WorldMapOverlayCandidate<Object> candidate,
  ) {
    final value = candidate.value;
    if (value is _MemoryDensityPosition) {
      _zoomToDensity(value);
    } else if (value is _FeaturedPlaceMapPosition) {
      _showFeaturedPlaceDetails(value.data);
    } else if (value is _MapAdPosition) {
      _showMapAdDetails(value.data);
    } else if (value is _WorldTilePosition) {
      _handleWorldTileTap(value);
    } else if (value is _ClanEventMapGroup) {
      _showClanEventGroup(value);
    }
  }

  void _showWorldMapMixedClusterDetails(_WorldMapMixedClusterGroup group) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _WorldMapClusterDetailsSheet(
        group: group,
        onSelect: (candidate) {
          Navigator.of(sheetContext).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openMapOverlayCandidate(candidate);
          });
        },
      ),
    );
  }
  double _mixedClusterScreenSpread(_WorldMapMixedClusterGroup group) =>
      WorldMapClusterNavigationPolicy.screenSpread(
        group.members.map((member) => (member.anchorX, member.anchorY)),
      );

  Future<void> _handleClanEventGroupTap(_ClanEventMapGroup group) async {
    if (group.events.length == 1) {
      _showClanEventGroup(group);
      return;
    }

    final screenSpread = WorldMapClusterNavigationPolicy.screenSpread(
      group.events.map((event) => (event.center.dx, event.center.dy)),
    );
    final target = MapClusterCameraTarget.fromCoordinates(
      group.events.map((event) => MapClusterCoordinate(
        latitude: double.tryParse('${event.data['latitude'] ?? ''}') ??
            double.nan,
        longitude: double.tryParse('${event.data['longitude'] ?? ''}') ??
            double.nan,
      )),
    );
    final controller = _controller;
    if (WorldMapClusterNavigationPolicy.shouldZoomIn(
          currentZoom: _zoom,
          screenSpread: screenSpread,
        ) &&
        target != null &&
        !target.isEffectivelySameLocation &&
        controller != null &&
        _isUsableController(controller)) {
      try {
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(target.latitude, target.longitude),
              zoom: WorldMapClusterNavigationPolicy.targetZoom(
                currentZoom: _zoom,
                screenSpread: screenSpread,
              ),
              tilt: math.max(_tilt, 54).clamp(0.0, 76.0).toDouble(),
              bearing: _bearing,
            ),
          ),
          duration: const Duration(milliseconds: 760),
        );
        return;
      } catch (_) {
        // If camera navigation fails, the complete event list remains usable.
      }
    }

    if (mounted) _showClanEventGroup(group);
  }

  Iterable<MapClusterCoordinate> _coordinatesForMapOverlayCandidate(
    WorldMapOverlayCandidate<Object> candidate,
  ) sync* {
    final value = candidate.value;
    if (value is _WorldTilePosition) {
      for (final memory in value.memories) {
        final latitude = memory.latitude;
        final longitude = memory.longitude;
        if (latitude != null && longitude != null) {
          yield MapClusterCoordinate(
            latitude: latitude,
            longitude: longitude,
          );
        }
      }
      return;
    }

    Iterable<Map<String, dynamic>> coordinateRecords = const [];
    if (value is _MapAdPosition) {
      coordinateRecords = [value.data];
    } else if (value is _FeaturedPlaceMapPosition) {
      coordinateRecords = [value.data];
    } else if (value is _ClanEventMapGroup) {
      coordinateRecords = value.events.map((event) => event.data);
    }

    for (final record in coordinateRecords) {
      final latitude = double.tryParse(
        '${record['lat'] ?? record['latitude'] ?? ''}',
      );
      final longitude = double.tryParse(
        '${record['lng'] ?? record['longitude'] ?? ''}',
      );
      if (latitude == null || longitude == null) continue;
      yield MapClusterCoordinate(
        latitude: latitude,
        longitude: longitude,
      );
    }
  }

  Future<void> _handleWorldMapMixedClusterTap(
    _WorldMapMixedClusterGroup group,
  ) async {
    final screenSpread = _mixedClusterScreenSpread(group);
    if (WorldMapClusterNavigationPolicy.shouldZoomIn(
      currentZoom: _zoom,
      screenSpread: screenSpread,
    )) {
      final target = MapClusterCameraTarget.fromCoordinates(
        group.members.expand(_coordinatesForMapOverlayCandidate),
      );
      final controller = _controller;
      if (target != null &&
          !target.isEffectivelySameLocation &&
          controller != null &&
          _isUsableController(controller)) {
        try {
          await controller.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: LatLng(target.latitude, target.longitude),
                zoom: WorldMapClusterNavigationPolicy.targetZoom(
                  currentZoom: _zoom,
                  screenSpread: screenSpread,
                ),
                tilt: math.max(_tilt, 54).clamp(0.0, 76.0).toDouble(),
                bearing: _bearing,
              ),
            ),
            duration: const Duration(milliseconds: 760),
          );
          return;
        } catch (_) {
          // A failed camera transition falls back to the complete item list.
        }
      }
    }

    if (mounted) _showWorldMapMixedClusterDetails(group);
  }


  Widget _buildMapOverlayWidget(
    WorldMapOverlayPlacement<Object> placement,
  ) {
    final value = placement.candidate.value;
    if (value is _WorldMapMixedClusterGroup) {
      return WorldMapMixedClusterBadge(
        composition: value.composition,
        onTap: () => _handleWorldMapMixedClusterTap(value),
        onLongPress: () => _showWorldMapMixedClusterDetails(value),
      );
    }
    if (value is _MemoryDensityPosition) {
      return _MemoryDensityGlow(
        count: value.cell.count,
        diameter: value.diameter,
        opacity: WorldMapZoomLevelPolicy.memoryDensityOpacity(_zoom),
        onTap: () => _zoomToDensity(value),
      );
    }
    if (value is _FeaturedPlaceMapPosition) {
      return _MapFeaturedPlaceBubble(
        title: value.data['title']?.toString() ?? 'BEN World',
        kind: value.data['kind']?.toString() ?? 'featured_place',
        onTap: () => _showFeaturedPlaceDetails(value.data),
      );
    }
    if (value is _MapAdPosition) {
      return _MapSponsoredBubble(
        name: '${value.data['business_name'] ?? 'İşletme'}',
        imageUrl: '${value.data['image_url'] ?? ''}',
        onTap: () => _showMapAdDetails(value.data),
      );
    }
    if (value is _WorldTilePosition) {
      return value.isCluster
          ? _WorldMemoryClusterTile(
              count: value.memories.length,
              composition: MapClusterComposition.fromStoryFlags(
                value.memories.map((memory) => memory.isStory),
              ),
              size: value.clusterDiameter,
              onTap: () => _handleWorldTileTap(value),
              onLongPress: () => widget.profilePreview
                  ? _zoomToWorldTileCluster(value)
                  : _openWorldTileClusterGallery(value),
              interactionHint: widget.profilePreview
                  ? 'Anıları açmak için dokun; haritada yakınlaştırmak için basılı tut.'
                  : 'Haritada yakınlaştırmak için dokun; kümedeki anıları açmak için basılı tut.',
            )
          : _WorldMemoryTile(
              mediaRepository: widget.mediaRepository,
              memory: value.memories.first,
              personal: value.isPersonal,
              onTap: () => _openWorldGallery(value.memories),
            );
    }
    if (value is _ClanEventMapGroup) {
      return _ClanEventMapBadge(
        count: value.events.length,
        onTap: () => _handleClanEventGroupTap(value),
        onLongPress: () => _showClanEventGroup(value),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _onStyleLoaded() async {
    final controller = _controller;
    if (controller == null ||
        !_isUsableController(controller) ||
        _styleLoading) {
      return;
    }

    _styleLoading = true;
    _styleReady = false;
    if (mounted) setState(() => _loading3D = true);
    var buildingsReady = false;
    try {
      try {
        await controller.addSource(
          'ben-openfreemap-buildings',
          const VectorSourceProperties(
            url: 'https://tiles.openfreemap.org/planet',
            attribution: '© OpenStreetMap contributors • OpenFreeMap',
          ),
        );
      } catch (_) {
        // The source may already be part of a provider style.
      }

      try {
        await controller.addFillExtrusionLayer(
          'ben-openfreemap-buildings',
          _buildingsLayer,
          const FillExtrusionLayerProperties(
            fillExtrusionColor: [
              'interpolate', ['linear'],
              ['coalesce', ['get', 'render_height'], 0],
              0, '#0A1B20',
              12, '#102A31',
              28, '#17414A',
              60, '#205761',
            ],
            fillExtrusionOpacity: .98,
            fillExtrusionHeight: ['coalesce', ['get', 'render_height'], 10],
            fillExtrusionBase: ['coalesce', ['get', 'render_min_height'], 0],
            fillExtrusionVerticalGradient: true,
          ),
          sourceLayer: 'building',
          minzoom: 13.2,
          enableInteraction: false,
        );
        buildingsReady = true;
      } catch (_) {
        // Keep the failure visible instead of pretending the extrusion layer
        // was installed successfully.
        buildingsReady = false;
      }

      try {
        await controller.addLineLayer(
          'ben-openfreemap-buildings',
          'ben-3d-roads',
          const LineLayerProperties(
            lineColor: '#2ED9D0',
            lineOpacity: .42,
            lineWidth: 2.2,
            lineBlur: .12,
          ),
          sourceLayer: 'transportation',
          minzoom: 12.5,
          enableInteraction: false,
        );
      } catch (_) {}

      try {
        await controller.addLineLayer(
          'ben-openfreemap-buildings',
          'ben-building-edges',
          const LineLayerProperties(
            lineColor: '#48EAE2',
            lineOpacity: .24,
            lineWidth: 1.1,
            lineBlur: .18,
          ),
          sourceLayer: 'building',
          minzoom: 14.2,
          enableInteraction: false,
        );
      } catch (_) {}

      if (!_isUsableController(controller)) return;
      _styleReady = true;
      if (_showMemoryLayer) {
        await _enqueueAnnotationUpdate(
          controller,
          () => _addBenMemoryLayer(controller),
        );
        if (widget.profilePreview) {
          unawaited(_refreshWorldTilePositions());
          unawaited(_refreshMemoryDensity());
        }
      }

      if (!widget.profilePreview) {
        _scheduleMapViewportRefresh();
      }

      if (!buildingsReady && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('3D bina katmanı yüklenemedi; harita kullanılabilir durumda.')),
        );
      }
    } catch (error) {
      if (!mounted || !_isUsableController(controller)) return;
      _styleReady = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('3D şehir hazırlanamadı: $error')),
      );
    } finally {
      _styleLoading = false;
      if (mounted) setState(() => _loading3D = false);
      final focusedMemory = widget.focusMemory;
      if (mounted &&
          _styleReady &&
          _isUsableController(controller) &&
          focusedMemory != null &&
          focusedMemory.hasLocation &&
          !focusedMemory.isExpired) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusRequestedMemory();
        });
      }
      _schedulePreviewSnapshot(controller);
    }
  }

  void _schedulePreviewSnapshot(MapLibreMapController controller) {
    if (!widget.embedded || widget.onPreviewImage == null) return;
    _previewSnapshotTimer?.cancel();
    _previewSnapshotTimer = Timer(const Duration(milliseconds: 1400), () {
      unawaited(_capturePreviewSnapshot(controller));
    });
  }

  Future<void> _capturePreviewSnapshot(MapLibreMapController controller) async {
    if (_previewSnapshotRunning ||
        !_isUsableController(controller) ||
        !_styleReady) {
      return;
    }
    _previewSnapshotRunning = true;
    try {
      final bytes = await controller.takeSnapshot();
      if (!mounted || bytes.isEmpty || !_isUsableController(controller)) return;
      widget.onPreviewImage?.call(bytes);
    } catch (_) {
      // The profile preview is optional; the primary 3D map remains usable.
    } finally {
      _previewSnapshotRunning = false;
    }
  }


  Future<void> _refreshMapAds({
    required LatLngBounds visibleBounds,
    required int cameraRevision,
  }) async {
    final repository = widget.worldRepository;
    if (repository is! WorldMapAdsRepositoryContract ||
        !_showSponsoredLayer ||
        widget.profilePreview ||
        !_styleReady ||
        _zoom < 3 ||
        !mounted) {
      _mapAdsRequestId++;
      if (_mapAdPositions.isNotEmpty && mounted) {
        setState(() => _mapAdPositions = const <_MapAdPosition>[]);
      }
      return;
    }

    final WorldMapAdsRepositoryContract? adsRepository = repository is WorldMapAdsRepositoryContract
        ? repository as WorldMapAdsRepositoryContract
        : null;
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final requestId = ++_mapAdsRequestId;
    try {
      final signature = WorldMapViewportSignature.create(
        south: visibleBounds.southwest.latitude,
        west: visibleBounds.southwest.longitude,
        north: visibleBounds.northeast.latitude,
        east: visibleBounds.northeast.longitude,
      );
      final now = DateTime.now();
      final reuseCache = WorldMapViewportQueryCache.canReuse(
        requestedSignature: signature,
        cachedSignature: _mapAdsQuerySignature,
        cachedAt: _mapAdsQueryAt,
        now: now,
      );

      final apiAds = reuseCache
          ? _mapAdsData
          : adsRepository == null
              ? const <Map<String,dynamic>>[]
              : await adsRepository.listMapAds(
              south: math.min(
                visibleBounds.southwest.latitude,
                visibleBounds.northeast.latitude,
              ).toDouble(),
              west: visibleBounds.southwest.longitude,
              north: math.max(
                visibleBounds.southwest.latitude,
                visibleBounds.northeast.latitude,
              ).toDouble(),
              east: visibleBounds.northeast.longitude,
            );

      if (!mounted ||
          requestId != _mapAdsRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showSponsoredLayer) {
        return;
      }
      if (!reuseCache) {
        _mapAdsData = List<Map<String, dynamic>>.unmodifiable(apiAds);
        _mapAdsQuerySignature = signature;
        _mapAdsQueryAt = DateTime.now();
      }

      final ads = apiAds;
      final projected = await WorldMapProjectionBatch.project(
        ads,
        (ad) async {
          final coordinate = WorldMapGeoCoordinate.tryParse(ad['lat'], ad['lng']);
          if (coordinate == null) return null;
          final point = await controller.toScreenLocation(
            LatLng(coordinate.latitude, coordinate.longitude),
          );
          return _MapAdPosition(
            data: ad,
            center: Offset(point.x.toDouble(), point.y.toDouble()),
          );
        },
      );
      if (!mounted ||
          requestId != _mapAdsRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showSponsoredLayer) {
        return;
      }

      final positions = projected.whereType<_MapAdPosition>()
          .where((ad) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(ad.center.dx, ad.center.dy))
          .toList(growable: false);
      _externalOverlayProjectionRequest++;
      setState(() => _mapAdPositions = positions);
    } catch (_) {
      // Ads never block map gestures or the organic memory layer.
    }
  }

  Future<void> _refreshMapFeaturedPlaces({
    required LatLngBounds visibleBounds,
    required int cameraRevision,
  }) async {
    final repository = widget.worldRepository;
    if (repository is! WorldMapFeaturedPlacesRepositoryContract ||
        !_showFeaturedPlaceLayer ||
        widget.profilePreview ||
        !_styleReady ||
        _zoom < 3 ||
        !mounted) {
      _featuredPlacesRequestId++;
      if (_featuredPlacePositions.isNotEmpty && mounted) {
        setState(() {
          _featuredPlacePositions = const <_FeaturedPlaceMapPosition>[];
        });
      }
      return;
    }

    final featuredRepository =
        repository as WorldMapFeaturedPlacesRepositoryContract;
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final requestId = ++_featuredPlacesRequestId;
    try {
      final signature = WorldMapViewportSignature.create(
        south: visibleBounds.southwest.latitude,
        west: visibleBounds.southwest.longitude,
        north: visibleBounds.northeast.latitude,
        east: visibleBounds.northeast.longitude,
      );
      final now = DateTime.now();
      final reuseCache = WorldMapViewportQueryCache.canReuse(
        requestedSignature: signature,
        cachedSignature: _featuredPlacesQuerySignature,
        cachedAt: _featuredPlacesQueryAt,
        now: now,
      );

      final items = reuseCache
          ? _featuredPlacesData
          : await featuredRepository.listMapFeaturedPlaces(
              south: math.min(
                visibleBounds.southwest.latitude,
                visibleBounds.northeast.latitude,
              ).toDouble(),
              west: visibleBounds.southwest.longitude,
              north: math.max(
                visibleBounds.southwest.latitude,
                visibleBounds.northeast.latitude,
              ).toDouble(),
              east: visibleBounds.northeast.longitude,
            );

      if (!mounted ||
          requestId != _featuredPlacesRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showFeaturedPlaceLayer) {
        return;
      }
      if (!reuseCache) {
        _featuredPlacesData =
            List<Map<String, dynamic>>.unmodifiable(items);
        _featuredPlacesQuerySignature = signature;
        _featuredPlacesQueryAt = DateTime.now();
      }

      final projected = await WorldMapProjectionBatch.project(
        items,
        (data) async {
          final id = int.tryParse('${data['id'] ?? ''}') ?? 0;
          final coordinate = WorldMapGeoCoordinate.tryParse(data['lat'], data['lng']);
          if (id <= 0 || coordinate == null) return null;
          final point = await controller.toScreenLocation(
            LatLng(coordinate.latitude, coordinate.longitude),
          );
          return _FeaturedPlaceMapPosition(
            data: data,
            center: Offset(point.x.toDouble(), point.y.toDouble()),
          );
        },
      );

      if (!mounted ||
          requestId != _featuredPlacesRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showFeaturedPlaceLayer) {
        return;
      }

      final positions = projected.whereType<_FeaturedPlaceMapPosition>()
          .where((position) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(position.center.dx, position.center.dy))
          .toList(growable: false);
      _externalOverlayProjectionRequest++;
      setState(() => _featuredPlacePositions = positions);
    } catch (_) {
      // Curated map content never interrupts organic memory discovery.
    }
  }

  void _showMapAdDetails(Map<String, dynamic> ad) {
    final name = ad['business_name']?.toString().trim();
    final category = ad['category']?.toString().trim() ?? '';
    final address = ad['address']?.toString().trim() ?? '';
    final description = ad['description']?.toString().trim() ?? '';
    final website = ad['website_url']?.toString().trim() ?? '';
    final imageUrl = ad['image_url']?.toString().trim() ?? '';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: false,
      builder: (sheetContext) => _WorldMapDetailSheet(
        accent: BenTokens.gold,
        icon: Icons.storefront_rounded,
        eyebrow: 'SPONSORLU İŞLETME',
        title: name?.isNotEmpty == true ? name! : 'İşletme',
        subtitle: [
          if (category.isNotEmpty) category,
          if (address.isNotEmpty) address,
        ].join(' · '),
        hero: imageUrl.startsWith('https://')
            ? ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 16 / 7,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _WorldDetailImageFallback(
                      icon: Icons.storefront_rounded,
                      accent: BenTokens.gold,
                    ),
                  ),
                ),
              )
            : null,
        children: [
          if (description.isNotEmpty)
            Text(
              description,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.48,
              ),
            ),
          if (address.isNotEmpty)
            _WorldMapDetailLine(
              icon: Icons.place_outlined,
              label: address,
              accent: BenTokens.gold,
            ),
          if (website.isNotEmpty)
            _WorldMapDetailLine(
              icon: Icons.language_rounded,
              label: website,
              accent: BenTokens.gold,
              selectable: true,
            ),
          const SizedBox(height: 2),
          const _WorldDetailDisclosure(
            text: 'Bu konum BEN World üzerinde sponsorlu içerik olarak gösterilir.',
          ),
        ],
      ),
    );
  }

  Color _featuredPlaceAccent(String kind) => switch (kind) {
        'editorial' => BenTokens.violet,
        'event_zone' => BenTokens.gold,
        'public_point' => BenTokens.success,
        _ => BenTokens.cyan,
      };

  String _featuredPlaceKindLabel(String kind) => switch (kind) {
        'editorial' => 'BEN EDİTORYAL KEŞİF',
        'event_zone' => 'ETKİNLİK ALANI',
        'public_point' => 'KAMUSAL NOKTA',
        _ => 'ÖNE ÇIKAN MEKÂN',
      };

  List<Memory> _nearbyMemoriesForPlace(Map<String, dynamic> place) {
    if (!_showMemoryLayer || !_viewportQuerySucceeded) {
      return const <Memory>[];
    }
    final latitude = double.tryParse('${place['lat'] ?? ''}');
    final longitude = double.tryParse('${place['lng'] ?? ''}');
    if (latitude == null || longitude == null) {
      return const <Memory>[];
    }

    return WorldPlaceContextPolicy.nearest<Memory>(
      points: _viewportMemories
          .where((memory) =>
              memory.entryFormat == 'post' &&
              !memory.isExpired &&
              memory.hasLocation)
          .map((memory) => WorldPlaceContextPoint<Memory>(
                value: memory,
                latitude: memory.latitude!,
                longitude: memory.longitude!,
              )),
      latitude: latitude,
      longitude: longitude,
      radiusMeters: 450,
      limit: 4,
    );
  }

  List<Map<String, dynamic>> _nearbyEventsForPlace(
    Map<String, dynamic> place,
  ) {
    if (!_showCommunityEventLayer || _clanEventGroups.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final latitude = double.tryParse('${place['lat'] ?? ''}');
    final longitude = double.tryParse('${place['lng'] ?? ''}');
    if (latitude == null || longitude == null) {
      return const <Map<String, dynamic>>[];
    }

    // Use the same successfully projected event records that are visible on
    // the map. This includes both clan and public BEN WORLD event sources and
    // avoids leaking a stale unprojected cache into the place detail sheet.
    final uniqueEvents = <String, Map<String, dynamic>>{};
    for (final position in _clanEventGroups.expand((group) => group.events)) {
      final event = position.data;
      final source = event['event_source']?.toString() ?? 'clan';
      final id = (event['event_id'] ?? event['id'])?.toString().trim() ?? '';
      if (id.isEmpty) continue;
      final key = WorldMapOverlayIdentity.stableEventKey([(source, id)]);
      uniqueEvents.putIfAbsent(key, () => event);
    }

    final points = uniqueEvents.values.map(
      (event) => WorldPlaceContextPoint<Map<String, dynamic>>(
        value: event,
        latitude: double.tryParse('${event['latitude'] ?? ''}') ?? double.nan,
        longitude: double.tryParse('${event['longitude'] ?? ''}') ?? double.nan,
      ),
    );

    return WorldPlaceContextPolicy.nearest<Map<String, dynamic>>(
      points: points,
      latitude: latitude,
      longitude: longitude,
      radiusMeters: 700,
      limit: 3,
    );
  }

  void _showFeaturedPlaceDetails(Map<String, dynamic> place) {
    final kind = place['kind']?.toString() ?? 'featured_place';
    final accent = _featuredPlaceAccent(kind);
    final address = place['address']?.toString().trim() ?? '';
    final category = place['category']?.toString().trim() ?? '';
    final description = place['description']?.toString().trim() ?? '';
    final imageUrl = place['image_url']?.toString().trim() ?? '';
    final actionLabel = place['action_label']?.toString().trim() ?? '';
    final actionUrl = place['action_url']?.toString().trim() ?? '';
    final nearbyMemories = _nearbyMemoriesForPlace(place);
    final nearbyEvents = _nearbyEventsForPlace(place);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: false,
      builder: (sheetContext) => _WorldMapDetailSheet(
        accent: accent,
        icon: switch (kind) {
          'editorial' => Icons.auto_awesome_rounded,
          'event_zone' => Icons.event_available_rounded,
          'public_point' => Icons.public_rounded,
          _ => Icons.place_rounded,
        },
        eyebrow: _featuredPlaceKindLabel(kind),
        title: place['title']?.toString().trim().isNotEmpty == true
            ? place['title'].toString().trim()
            : 'BEN World noktası',
        subtitle: [
          if (category.isNotEmpty) category,
          if (address.isNotEmpty) address,
        ].join(' · '),
        hero: imageUrl.startsWith('https://')
            ? ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 16 / 7,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _WorldDetailImageFallback(
                      icon: Icons.place_rounded,
                      accent: accent,
                    ),
                  ),
                ),
              )
            : null,
        children: [
          if (description.isNotEmpty)
            Text(
              description,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          if (address.isNotEmpty)
            _WorldMapDetailLine(
              icon: Icons.place_outlined,
              label: address,
              accent: accent,
            ),
          if (actionUrl.isNotEmpty)
            _WorldMapDetailLine(
              icon: Icons.open_in_new_rounded,
              label: actionLabel.isEmpty ? actionUrl : '$actionLabel · $actionUrl',
              accent: accent,
              selectable: true,
            ),
          if (nearbyMemories.isNotEmpty) ...[
            _WorldPlaceContextHeading(
              icon: Icons.auto_awesome_mosaic_rounded,
              title: 'YAKINDAKİ ANILAR',
              count: nearbyMemories.length,
              accent: BenTokens.cyan,
            ),
            ...nearbyMemories.map(
              (memory) => _WorldPlaceMemoryContextRow(
                memory: memory,
                onTap: () {
                  Navigator.pop(sheetContext);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _selectMemory(memory.id, fallbackMemory: memory);
                    }
                  });
                },
              ),
            ),
          ],
          if (nearbyEvents.isNotEmpty) ...[
            _WorldPlaceContextHeading(
              icon: Icons.event_available_rounded,
              title: 'YAKINDAKİ ETKİNLİKLER',
              count: nearbyEvents.length,
              accent: BenTokens.cyan,
            ),
            ...nearbyEvents.map(
              (event) => _WorldPlaceEventContextRow(
                event: event,
                onTap: () {
                  Navigator.pop(sheetContext);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _showMapEventDetails(event);
                  });
                },
              ),
            ),
          ],
          const _WorldDetailDisclosure(
            text: 'Bu nokta BEN World yönetiminden seçilmiş içeriktir; sponsorlu reklam değildir.',
          ),
        ],
      ),
    );
  }

  void _scheduleMapViewportRefresh() {
    if (!_styleReady ||
        !mounted ||
        widget.profilePreview ||
        (!_showMemoryLayer &&
            !_showSponsoredLayer &&
            !_showFeaturedPlaceLayer &&
            !_showCommunityEventLayer)) {
      _mapViewportRefreshTimer?.cancel();
      _mapViewportRefreshTimer = null;
      _mapViewportRefreshPending = false;
      return;
    }

    _mapViewportRefreshTimer?.cancel();
    _mapViewportRefreshTimer = Timer(
      const Duration(milliseconds: 260),
      () {
        _mapViewportRefreshTimer = null;
        unawaited(_refreshMapViewportSnapshot());
      },
    );
  }

  Future<void> _refreshMapViewportSnapshot() async {
    if (!mounted || !_styleReady || widget.profilePreview) return;
    if (_mapViewportRefreshRunning) {
      _mapViewportRefreshPending = true;
      return;
    }

    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    _mapViewportRefreshRunning = true;
    final cameraRevision = _cameraMoveRevision;
    try {
      // Read the viewport once. Memories, density, discovery, ads, curated
      // places and events all consume the same settled camera snapshot.
      final visibleBounds = await controller.getVisibleRegion();
      if (!mounted ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller)) {
        return;
      }

      final refreshes = <Future<void>>[];
      if (_showMemoryLayer) {
        final memoryRefresh = _refreshViewportMemories(
          visibleBounds: visibleBounds,
          cameraRevision: cameraRevision,
        );
        refreshes.add(memoryRefresh.then((_) async {
          if (!mounted ||
              cameraRevision != _cameraMoveRevision ||
              !_showMemoryLayer) {
            return;
          }
          await _refreshWorldTilePositions(
            visibleBounds: visibleBounds,
            cameraRevision: cameraRevision,
          );
        }));
        refreshes.add(_refreshMemoryDensity(
          visibleBounds: visibleBounds,
          cameraRevision: cameraRevision,
        ));
        if (_memoryRepository is! MemoryMapRepositoryContract) {
          refreshes.add(_refreshVisibleDiscoveries(
            visibleBounds: visibleBounds,
            cameraRevision: cameraRevision,
          ));
        }
      } else {
        _clearVisibleDiscoveries();
      }
      if (_showSponsoredLayer) {
        refreshes.add(_refreshMapAds(
          visibleBounds: visibleBounds,
          cameraRevision: cameraRevision,
        ));
      }
      if (_showFeaturedPlaceLayer) {
        refreshes.add(_refreshMapFeaturedPlaces(
          visibleBounds: visibleBounds,
          cameraRevision: cameraRevision,
        ));
      }
      if (_showCommunityEventLayer) {
        refreshes.add(_refreshClanEventPositions(
          visibleBounds: visibleBounds,
          cameraRevision: cameraRevision,
        ));
      }
      await Future.wait(refreshes);
    } catch (_) {
      // Discovery layers are optional; camera interaction always takes priority.
    } finally {
      _mapViewportRefreshRunning = false;
      if (_mapViewportRefreshPending && mounted) {
        _mapViewportRefreshPending = false;
        _scheduleMapViewportRefresh();
      }
    }
  }

  Future<void> _refreshClanEventPositions({
    required LatLngBounds visibleBounds,
    required int cameraRevision,
  }) async {
    if (widget.profilePreview ||
        !_showCommunityEventLayer ||
        !_styleReady ||
        _zoom < 6.5 ||
        !mounted) {
      _clanEventRequestId++;
      if (_clanEventGroups.isNotEmpty && mounted) {
        setState(() => _clanEventGroups = const <_ClanEventMapGroup>[]);
      }
      return;
    }
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final requestId = ++_clanEventRequestId;
    try {
      final signature = WorldMapViewportSignature.create(
        south: visibleBounds.southwest.latitude,
        west: visibleBounds.southwest.longitude,
        north: visibleBounds.northeast.latitude,
        east: visibleBounds.northeast.longitude,
      );
      final now = DateTime.now();
      final reuseCache = WorldMapViewportQueryCache.canReuse(
        requestedSignature: signature,
        cachedSignature: _clanEventQuerySignature,
        cachedAt: _clanEventQueryAt,
        now: now,
      );

      final south = math.min(
        visibleBounds.southwest.latitude,
        visibleBounds.northeast.latitude,
      ).toDouble();
      final north = math.max(
        visibleBounds.southwest.latitude,
        visibleBounds.northeast.latitude,
      ).toDouble();
      final west = visibleBounds.southwest.longitude;
      final east = visibleBounds.northeast.longitude;
      var clanEvents = reuseCache
          ? _clanEventData
          : const <Map<String, dynamic>>[];
      var clanEventCacheNeedsCommit = false;
      if (!reuseCache) {
        try {
          clanEvents = await widget.socialRepository.listClanMapEvents(
            south: south,
            west: west,
            north: north,
            east: east,
          );
          clanEventCacheNeedsCommit = true;
        } catch (_) {
          // A clan feed outage must not suppress independent public events.
        }
      }

      var worldEvents = const <Map<String, dynamic>>[];
      var worldEventCacheNeedsCommit = false;
      final worldEventsRepository =
          widget.worldRepository is WorldMapEventsRepositoryContract
              ? widget.worldRepository as WorldMapEventsRepositoryContract
              : null;
      if (worldEventsRepository != null) {
        final reuseWorldCache = WorldMapViewportQueryCache.canReuse(
          requestedSignature: signature,
          cachedSignature: _worldEventQuerySignature,
          cachedAt: _worldEventQueryAt,
          now: now,
        );
        if (reuseWorldCache) {
          worldEvents = _worldEventData;
        } else {
          try {
            worldEvents = await worldEventsRepository.listMapWorldEvents(
              south: south,
              west: west,
              north: north,
              east: east,
            );
            worldEventCacheNeedsCommit = true;
          } catch (_) {
            // A public feed outage must not suppress clan-event discovery.
          }
        }
      }
      final events = <Map<String, dynamic>>[
        ...clanEvents.map((event) => <String, dynamic>{
          ...event,
          'event_source': 'clan',
        }),
        ...worldEvents.map((event) => <String, dynamic>{
          ...event,
          'event_id': event['event_id'] ?? event['id'],
          'event_source': 'world',
        }),
      ];

      if (!mounted ||
          requestId != _clanEventRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showCommunityEventLayer) {
        return;
      }
      if (clanEventCacheNeedsCommit) {
        _clanEventData =
            List<Map<String, dynamic>>.unmodifiable(clanEvents);
        _clanEventQuerySignature = signature;
        _clanEventQueryAt = DateTime.now();
      }
      if (worldEventCacheNeedsCommit) {
        _worldEventData =
            List<Map<String, dynamic>>.unmodifiable(worldEvents);
        _worldEventQuerySignature = signature;
        _worldEventQueryAt = DateTime.now();
      }

      final projected = await WorldMapProjectionBatch.project(
        events,
        (event) async {
          final eventId = int.tryParse('${event['event_id'] ?? ''}') ?? 0;
          final clanId = int.tryParse('${event['clan_id'] ?? ''}') ?? 0;
          final isWorldEvent = event['event_source'] == 'world';
          final coordinate = WorldMapGeoCoordinate.tryParse(event['latitude'], event['longitude']);
          if (eventId <= 0 || (!isWorldEvent && clanId <= 0) || coordinate == null) {
            return null;
          }
          final point = await controller.toScreenLocation(
            LatLng(coordinate.latitude, coordinate.longitude),
          );
          return _ClanEventMapPosition(
            data: event,
            center: Offset(point.x.toDouble(), point.y.toDouble()),
          );
        },
      );

      if (!mounted ||
          requestId != _clanEventRequestId ||
          cameraRevision != _cameraMoveRevision ||
          !_isUsableController(controller) ||
          !_showCommunityEventLayer) {
        return;
      }

      final positions = projected.whereType<_ClanEventMapPosition>()
          .where((position) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(position.center.dx, position.center.dy))
          .toList(growable: false)
        ..sort((a, b) {
          final y = a.center.dy.compareTo(b.center.dy);
          return y != 0 ? y : a.center.dx.compareTo(b.center.dx);
        });

      if (!mounted ||
          requestId != _clanEventRequestId ||
          cameraRevision != _cameraMoveRevision) {
        return;
      }
      _externalOverlayProjectionRequest++;
      setState(() => _clanEventGroups = _groupClanEventPositions(positions));
    } catch (_) {
      // Community event discovery must never block map gestures or memories.
    }
  }

  void _scheduleExternalOverlayProjection({bool idle = false}) {
    if (!_styleReady ||
        !mounted ||
        widget.profilePreview ||
        (_mapAdPositions.isEmpty &&
            _featuredPlacePositions.isEmpty &&
            _clanEventGroups.isEmpty)) {
      _externalOverlayProjectionTimer?.cancel();
      _externalOverlayProjectionTimer = null;
      return;
    }

    if (idle) {
      _externalOverlayProjectionTimer?.cancel();
      _externalOverlayProjectionTimer = null;
      unawaited(_reprojectCachedMapOverlays());
      return;
    }

    // Reproject cached coordinates only; network queries remain on camera idle.
    // This keeps map pins attached to the 3D world while the user is panning.
    _externalOverlayProjectionTimer ??= Timer.periodic(
      const Duration(milliseconds: 180),
      (_) => unawaited(_reprojectCachedMapOverlays()),
    );
  }

  Future<void> _reprojectCachedMapOverlays() async {
    if (!mounted || !_styleReady || widget.profilePreview) return;
    if (_externalOverlayProjectionRunning) {
      _externalOverlayProjectionPending = true;
      return;
    }

    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    _externalOverlayProjectionRunning = true;
    final requestId = ++_externalOverlayProjectionRequest;
    final cameraRevision = _cameraMoveRevision;
    try {
      final adData = _mapAdPositions
          .map((position) => position.data)
          .toList(growable: false);
      final eventDataById = <String, Map<String, dynamic>>{
        for (final event in _clanEventGroups.expand((group) => group.events))
          '${event.data['event_source'] ?? 'clan'}:${event.data['event_id']?.toString() ?? event.data.hashCode.toString()}': event.data,
      };
      final eventData = eventDataById.values.toList(growable: false);
      final featuredPlaceData = _featuredPlacePositions
          .map((position) => position.data)
          .toList(growable: false);

      final projectedFeaturedPlaces = await WorldMapProjectionBatch.project(
        featuredPlaceData,
        (data) async {
          final id = int.tryParse('${data['id'] ?? ''}') ?? 0;
          final coordinate = WorldMapGeoCoordinate.tryParse(data['lat'], data['lng']);
          if (id <= 0 || coordinate == null) return null;
          try {
            final point = await controller.toScreenLocation(
              LatLng(coordinate.latitude, coordinate.longitude),
            );
            return _FeaturedPlaceMapPosition(
              data: data,
              center: Offset(point.x.toDouble(), point.y.toDouble()),
            );
          } catch (_) {
            return null;
          }
        },
      );

      final projectedAds = await WorldMapProjectionBatch.project(
        adData,
        (data) async {
          final coordinate = WorldMapGeoCoordinate.tryParse(data['lat'], data['lng']);
          if (coordinate == null) return null;
          try {
            final point = await controller.toScreenLocation(
              LatLng(coordinate.latitude, coordinate.longitude),
            );
            return _MapAdPosition(
              data: data,
              center: Offset(point.x.toDouble(), point.y.toDouble()),
            );
          } catch (_) {
            return null;
          }
        },
      );

      final projectedEvents = await WorldMapProjectionBatch.project(
        eventData,
        (data) async {
          final eventId = int.tryParse('${data['event_id'] ?? ''}') ?? 0;
          final clanId = int.tryParse('${data['clan_id'] ?? ''}') ?? 0;
          final isWorldEvent = data['event_source'] == 'world';
          final coordinate = WorldMapGeoCoordinate.tryParse(data['latitude'], data['longitude']);
          if (eventId <= 0 || (!isWorldEvent && clanId <= 0) || coordinate == null) {
            return null;
          }
          try {
            final point = await controller.toScreenLocation(
              LatLng(coordinate.latitude, coordinate.longitude),
            );
            return _ClanEventMapPosition(
              data: data,
              center: Offset(point.x.toDouble(), point.y.toDouble()),
            );
          } catch (_) {
            return null;
          }
        },
      );

      if (!mounted ||
          requestId != _externalOverlayProjectionRequest ||
          (cameraRevision != _cameraMoveRevision && !_cameraIsMoving) ||
          !_isUsableController(controller)) {
        // A bounded in-gesture pass may publish; the next timer tick follows
        // the moving camera. Once settled, only the exact camera revision wins.
        // Projection is a snapshot of one camera revision. A later gesture
        // owns the next pass; stale positions must not flash over fresh pins.
        return;
      }

      final featuredPlaces = projectedFeaturedPlaces
          .whereType<_FeaturedPlaceMapPosition>()
          .where((position) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(
              position.center.dx,
              position.center.dy,
            ))
          .toList(growable: false);
      final ads = projectedAds.whereType<_MapAdPosition>()
          .where((position) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(
              position.center.dx,
              position.center.dy,
            ))
          .toList(growable: false);
      final events = projectedEvents.whereType<_ClanEventMapPosition>()
          .where((position) => WorldMapProjectedPointPolicy.isWithinViewportBuffer(
              position.center.dx,
              position.center.dy,
            ))
          .toList(growable: false);

      setState(() {
        _mapAdPositions = ads;
        _featuredPlacePositions = featuredPlaces;
        _clanEventGroups = _groupClanEventPositions(events);
      });
    } catch (_) {
      // Cached overlays may lag briefly, but must never interrupt map motion.
    } finally {
      _externalOverlayProjectionRunning = false;
      if (_externalOverlayProjectionPending && mounted) {
        _externalOverlayProjectionPending = false;
        // During a gesture, the timer owns the next pass. At camera idle,
        // make one final projection without restarting the periodic timer.
        if (_externalOverlayProjectionTimer == null) {
          unawaited(_reprojectCachedMapOverlays());
        }
      }
    }
  }

  List<_ClanEventMapGroup> _groupClanEventPositions(
    Iterable<_ClanEventMapPosition> input,
  ) {
    final clusters = WorldMapClusterProjection.cluster<_ClanEventMapPosition>(
      input.map((position) {
        final eventId = position.data['event_id']?.toString() ?? '';
        final source = position.data['event_source']?.toString() ?? 'clan';
        return WorldMapClusterPoint<_ClanEventMapPosition>(
          key: 'event:$source:$eventId',
          kind: WorldMapOverlayKind.communityEvent,
          value: position,
          x: position.center.dx,
          y: position.center.dy,
        );
      }),
      radius: 68,
    );
    return clusters
        .map((cluster) => _ClanEventMapGroup(
              cluster.points.map((point) => point.value),
            ))
        .toList(growable: false);
  }

  void _showClanEventGroup(_ClanEventMapGroup group) {
    if (group.events.length == 1) {
      _showMapEventDetails(group.events.single.data);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Container(
          height: math.min(MediaQuery.sizeOf(sheetContext).height * .72, 560).toDouble(),
          decoration: const BoxDecoration(
            color: BenTokens.night,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: Color(0x5538D9D0))),
          ),
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
              const SizedBox(height: 14),
              Text(group.events.length.toString() + ' etkinlik bu bölgede', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: group.events.length,
                  itemBuilder: (context, index) {
                    final item = group.events[index];
                    final isWorldEvent = item.data['event_source'] == 'world';
                    final sourceLabel = isWorldEvent
                        ? 'BEN WORLD · ${item.data['category']?.toString() ?? 'Etkinlik'}'
                        : (item.data['clan_name']?.toString() ?? 'BEN Klanı');
                    final location = item.data['location_name']?.toString() ?? '';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: Color(0x2238D9D0),
                        child: Icon(Icons.event_available_rounded, color: BenTokens.cyan, size: 19),
                      ),
                      title: Text(item.data['title']?.toString() ?? 'Klan etkinliği', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                      subtitle: Text(sourceLabel + ' · ' + location, style: const TextStyle(color: Colors.white60, fontSize: 10)),
                      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _showMapEventDetails(item.data);
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  void _showMapEventDetails(Map<String, dynamic> event) {
    if (event['event_source'] == 'world') {
      _showWorldEventDetails(event);
      return;
    }
    _showClanEventDetails(event);
  }

  Future<void> openWorldEvent(int eventId) async {
    final worldRepository =
        widget.worldRepository is WorldMapEventsRepositoryContract
            ? widget.worldRepository as WorldMapEventsRepositoryContract
            : null;
    if (worldRepository == null || eventId <= 0) return;
    try {
      final event = await worldRepository.getWorldEvent(eventId);
      if (!mounted) return;
      final latitude = double.tryParse(event['latitude']?.toString() ?? '');
      final longitude = double.tryParse(event['longitude']?.toString() ?? '');
      final controller = _controller;
      if (latitude != null &&
          longitude != null &&
          controller != null &&
          _styleReady &&
          _isUsableController(controller)) {
        try {
          await controller.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: LatLng(latitude, longitude),
                zoom: math.max(_zoom, 15.2).toDouble(),
                tilt: _tilt,
                bearing: _bearing,
              ),
            ),
            duration: const Duration(milliseconds: 600),
          );
        } catch (_) {
          // The selected event can still be opened if camera motion is unavailable.
        }
      }
      if (!mounted) return;
      _showWorldEventDetails(event);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bu etkinlik artık görüntülenemiyor.'),
        ),
      );
    }
  }

  void _showWorldEventDetails(Map<String, dynamic> event) {
    final worldRepository = widget.worldRepository;
    if (worldRepository is! WorldMapEventsRepositoryContract) return;
    final repository = worldRepository as WorldMapEventsRepositoryContract;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _WorldEventDetailSheet(
        event: event,
        repository: repository,
        trustRepository: widget.trustRepository,
        onEdited: () {
          _worldEventQueryAt = null;
          unawaited(_refreshMapViewportSnapshot());
        },
        onExploreMemories: (latitude, longitude, placeName) {
          Navigator.of(sheetContext).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(_exploreClanEventMemories(
                latitude,
                longitude,
                placeName,
              ));
            }
          });
        },
      ),
    );
  }

  void _showClanEventDetails(Map<String, dynamic> event) {
    final startsAt = _parseClanEventDate(event['starts_at']);
    final going = int.tryParse('${event['going_count'] ?? ''}') ?? 0;
    final capacity = event['capacity'] == null
        ? null
        : int.tryParse('${event['capacity']}');
    final clanId = int.tryParse('${event['clan_id'] ?? ''}') ?? 0;
    final latitude = double.tryParse('${event['latitude'] ?? ''}');
    final longitude = double.tryParse('${event['longitude'] ?? ''}');
    final placeName = event['location_name']?.toString().trim();
    final clanName = event['clan_name']?.toString().trim();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: false,
      builder: (sheetContext) => _WorldMapDetailSheet(
        accent: BenTokens.cyan,
        icon: Icons.event_available_rounded,
        eyebrow: 'BEN TOPLULUK ETKİNLİĞİ',
        title: event['title']?.toString().trim().isNotEmpty == true
            ? event['title'].toString().trim()
            : 'Klan etkinliği',
        subtitle: clanName?.isNotEmpty == true ? clanName! : 'BEN Topluluğu',
        children: [
          if (event['description']?.toString().trim().isNotEmpty == true)
            Text(
              event['description'].toString().trim(),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          _WorldMapDetailLine(
            icon: Icons.place_outlined,
            label: placeName?.isNotEmpty == true
                ? placeName!
                : 'Buluşma noktası belirtilmemiş',
            accent: BenTokens.cyan,
          ),
          _WorldMapDetailLine(
            icon: Icons.calendar_month_outlined,
            label: startsAt == null
                ? 'Tarih belirtilmemiş'
                : _formatClanEventDate(startsAt),
            accent: BenTokens.cyan,
          ),
          _WorldMapDetailLine(
            icon: Icons.people_alt_outlined,
            label: capacity == null
                ? '$going katılımcı'
                : '$going / $capacity kişi',
            accent: BenTokens.cyan,
          ),
        ],
        footer: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: latitude == null || longitude == null
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        unawaited(_exploreClanEventMemories(
                          latitude,
                          longitude,
                          placeName?.isNotEmpty == true
                              ? placeName!
                              : 'Etkinlik noktası',
                        ));
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: BenTokens.cyan,
                  side: BorderSide(
                    color: BenTokens.cyan.withValues(alpha: .35),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 16),
                label: const Text(
                  'Yakındaki anılar',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: clanId <= 0
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) unawaited(_openClanFromMap(clanId));
                        });
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: BenTokens.cyan,
                  foregroundColor: BenTokens.night,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.groups_2_outlined, size: 16),
                label: const Text(
                  'Klana git',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openClanFromMap(int clanId) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ClanDetailScreen(
          repository: widget.socialRepository,
          clanId: clanId,
        ),
      ),
    );
    if (!mounted) return;
    _clanEventQuerySignature = '';
    _scheduleMapViewportRefresh();
  }

  Future<void> _exploreClanEventMemories(
    double latitude,
    double longitude,
    String placeName,
  ) async {
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;
    try {
      _selectedPlaceBounds = null;
      _activeWorldPlace = null;
      _selectedPlaceName = placeName;
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(latitude, longitude),
            zoom: math.max(_zoom, 15.6).toDouble(),
            tilt: _tilt,
            bearing: _bearing,
          ),
        ),
        duration: const Duration(milliseconds: 650),
      );
      if (!mounted || !_isUsableController(controller)) return;
      await _openViewportGallery(
        title: '${placeName.toUpperCase()} / YAKINDAKİ ANILAR',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu etkinliğin çevresindeki anılar açılamadı.')),
        );
      }
    }
  }

  void _onCameraIdle() {
    _cameraIsMoving = false;
    _regionResolver.onCameraIdle(
      latitude: _target.latitude,
      longitude: _target.longitude,
    );
    if (widget.profilePreview) {
      _scheduleWorldTileProjection(idle: true);
    } else {
      // Public-map viewport refresh owns the final settled projection below.
      // Stop the 180 ms gesture timer while idle to avoid re-projecting the
      // same memory pins continuously when the user is not moving the map.
      _worldTileTimer?.cancel();
      _worldTileTimer = null;
      // Place the already-cached memories on the settled camera immediately.
      // The debounced viewport refresh can fetch additional records afterwards.
      unawaited(_refreshWorldTilePositions());
    }
    _scheduleExternalOverlayProjection(idle: true);
    if (!_styleReady || !mounted) return;
    if (!widget.profilePreview) {
      _scheduleMapViewportRefresh();
      if (_showMemoryLayer &&
          WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(_zoom)) {
        unawaited(_reprojectCachedMemoryDensity());
      }
    }
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    if (widget.profilePreview) {
      unawaited(_refreshMemoryDensity());
      _refreshVisibleDiscoveries();
    } else if (!_showMemoryLayer) {
      _clearVisibleDiscoveries();
    }
    _schedulePreviewSnapshot(controller);
  }

  void _syncMemoryDensityFade(double zoom) {
    final nextStep =
        (WorldMapZoomLevelPolicy.memoryDensityOpacity(zoom) * 20).round();
    if (nextStep == _memoryDensityFadeStep) return;
    _memoryDensityFadeStep = nextStep;
    if (_densityPositions.isNotEmpty && mounted) {
      setState(() {});
    }
  }

  void _scheduleWorldTileProjection({bool idle = false}) {
    if (!_showMemoryLayer || !_styleReady || !mounted) {
      _worldTileTimer?.cancel();
      _worldTileTimer = null;
      _worldTileProjectionRequest++;
      _worldTileProjectionPending = false;
      if (_worldTilePositions.isNotEmpty && mounted) {
        setState(() => _worldTilePositions = const <_WorldTilePosition>[]);
      }
      return;
    }
    if (idle) {
      _worldTileTimer?.cancel();
      _worldTileTimer = null;
      unawaited(_refreshWorldTilePositions());
      return;
    }
    // Reproject the complete authorized viewport at a bounded cadence. A
    // smaller gesture subset made pins disappear and reappear while panning.
    _worldTileTimer ??= Timer.periodic(
      const Duration(milliseconds: 180),
      (_) {
        unawaited(_refreshWorldTilePositions());
        // Reuse the last authorized density aggregates while the camera moves;
        // no viewport or density API request is started by this projection.
        unawaited(_reprojectCachedMemoryDensity());
      },
    );
  }

  Future<void> _refreshWorldTilePositions({
    LatLngBounds? visibleBounds,
    int? cameraRevision,
  }) async {
    final activeCameraRevision = cameraRevision ?? _cameraMoveRevision;
    final controller = _controller;
    if (!_showMemoryLayer ||
        !_styleReady ||
        !mounted ||
        controller == null ||
        !_isUsableController(controller)) {
      return;
    }

    // At city scale, the density layer is clearer and avoids overlapping
    // hundreds of individual cards.
    if (!WorldMapZoomLevelPolicy.shouldProjectMemoryClusters(_zoom)) {
      _worldTileProjectionRequest++;
      _worldTileProjectionPending = false;
      if (_worldTilePositions.isNotEmpty) {
        setState(() => _worldTilePositions = const <_WorldTilePosition>[]);
      }
      return;
    }
    if (_worldTileProjectionRunning) {
      // Let the current native projection finish. A timer tick only records
      // that another pass is needed; it must not invalidate the active pass.
      _worldTileProjectionPending = true;
      return;
    }

    _worldTileProjectionRunning = true;
    final requestId = ++_worldTileProjectionRequest;
    try {
      final bounds = visibleBounds ?? await controller.getVisibleRegion();
      if (!_isUsableController(controller) ||
          (activeCameraRevision != _cameraMoveRevision && !_cameraIsMoving) ||
          requestId != _worldTileProjectionRequest ||
          !_showMemoryLayer) {
        return;
      }

      final candidates = _mapMemories
          .where((memory) => _isInsideVisibleRegion(memory, bounds))
          .toList(growable: true)
        ..sort(
          (a, b) => _distanceFromCamera(a).compareTo(_distanceFromCamera(b)),
        );

      // Match the viewport repository's 300-memory client cap so visible
      // clusters do not silently omit the last 60 authorized viewport records.
      // Larger regions remain discoverable through the complete paginated gallery.
      final projectionLimit = _cameraIsMoving
          ? WorldMapProjectionBatch.gestureProjectionLimit
          : WorldMapProjectionBatch.settledViewportProjectionLimit;
      final selected = candidates.take(projectionLimit).toList(growable: false);
      final projected = await WorldMapProjectionBatch.project(
        selected,
        (memory) async {
          try {
            final point = await controller.toScreenLocation(
              LatLng(memory.latitude!, memory.longitude!),
            );
            return _ProjectedWorldMemory(
              memory: memory,
              center: Offset(point.x.toDouble(), point.y.toDouble()),
            );
          } catch (_) {
            return null;
          }
        },
      );

      if (!mounted ||
          !_isUsableController(controller) ||
          (activeCameraRevision != _cameraMoveRevision && !_cameraIsMoving) ||
          requestId != _worldTileProjectionRequest ||
          !_showMemoryLayer) {
        // While moving, publish this bounded pass and let the gesture timer
        // follow the camera. A settled result must match the exact revision.
        return;
      }

      final usable = projected
          .whereType<_ProjectedWorldMemory>()
          .where((item) =>
              item.center.dx.isFinite &&
              item.center.dy.isFinite &&
              item.center.dx >= -96 &&
              item.center.dy >= -120)
          .toList(growable: false);

      final memoryPinScale = WorldMapPinScalePolicy.scaleForZoom(_zoom);
      final memoryPinWidth =
          WorldMapOverlayGeometry.memoryPinWidth * memoryPinScale;
      final memoryPinHeight =
          WorldMapOverlayGeometry.memoryPinHeight * memoryPinScale;
      final clusters = MapClusterProjection.cluster<_ProjectedWorldMemory>(
        usable.map((item) => MapProjectedPoint<_ProjectedWorldMemory>(
          value: item,
          x: item.center.dx,
          y: item.center.dy,
        )),
        radius: WorldMapPinScalePolicy.clusterRadiusForFootprint(
          zoomRadius: MapClusterProjection.radiusForZoom(_zoom),
          markerWidth: memoryPinWidth,
          markerHeight: memoryPinHeight,
        ),
      );
      final displayClusters=MapClusterProjection.shouldShowIndividualPins(_zoom)
          ? usable.map((item)=>MapProjectedCluster<_ProjectedWorldMemory>(values:[item],centerX:item.center.dx,centerY:item.center.dy)).toList(growable:false)
          : MapClusterProjection.declutter(clusters,singleHalfWidth:memoryPinWidth/2,singleHalfHeight:memoryPinHeight/2,clusterHalfWidth:40*memoryPinScale,clusterHalfHeight:40*memoryPinScale,spacing:8);
      final viewerId = AuthService.currentUser?.id;
      final tiles = displayClusters.map((cluster) {
        final memories = cluster.values
            .map((item) => item.memory)
            .toList(growable: false);
        return _WorldTilePosition(
          memories: memories,
          center: Offset(cluster.centerX, cluster.centerY),
          isPersonal: viewerId != null &&
              memories.every((memory) => memory.ownerId == viewerId),
        );
      }).toList(growable: false);

      setState(() => _worldTilePositions = tiles);
    } catch (_) {
      // A failed projection never blocks native camera gestures.
    } finally {
      _worldTileProjectionRunning = false;
      if (_worldTileProjectionPending && mounted) {
        _worldTileProjectionPending = false;
        // During a gesture, the active periodic timer owns the next pass.
        // At camera idle, run one final pass without restarting that timer.
        if (_worldTileTimer == null) {
          _scheduleWorldTileProjection(idle: true);
        }
      }
    }
  }

  void _openWorldGallery(
    List<Memory> memories, {
    String title = 'BEN WORLD / ANI KEŞFİ',
  }) {
    if (!mounted || memories.isEmpty) return;
    final sorted = List<Memory>.of(memories)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _worldGalleryRequestId++;
    setState(() {
      _worldGalleryMemories = sorted;
      _worldGalleryTitle = title;
      _worldGalleryTotalCount = sorted.length;
      _worldGalleryNextCursor = null;
      _worldGalleryHasMore = false;
      _worldGalleryBounds = null;
      _worldGalleryLoadingMore = false;
      _worldGalleryOpening = false;
      _worldGalleryOpen = true;
    });
  }

  Future<void> _openViewportGallery({
    MemoryMapBounds? boundsOverride,
    String? title,
    List<Memory>? fallbackMemories,
  }) async {
    void showLocalFallback() {
      final candidates = fallbackMemories
          ?.where((memory) => _mediaFilter == _MapMediaFilter.all || memory.type.name == _currentMapMediaType)
          .toList(growable: false);
      if (candidates != null && candidates.isNotEmpty) {
        _openWorldGallery(
          candidates,
          title: title ?? 'BEN WORLD / KÜME KEŞFİ',
        );
      }
    }

    if (widget.profilePreview ||
        _worldGalleryOpening ||
        !_showMemoryLayer) {
      showLocalFallback();
      return;
    }
    if (_memoryRepository is! MemoryMapRepositoryContract) {
      showLocalFallback();
      return;
    }
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) {
      showLocalFallback();
      return;
    }

    final requestId = ++_worldGalleryRequestId;
    setState(() => _worldGalleryOpening = true);
    try {
      final placeBounds = _selectedPlaceBounds;
      MemoryMapBounds bounds;
      if (boundsOverride != null) {
        bounds = boundsOverride;
      } else if (placeBounds != null) {
        bounds = MemoryMapBounds(
          south: placeBounds.south,
          west: placeBounds.west,
          north: placeBounds.north,
          east: placeBounds.east,
        );
      } else {
        final visible = await controller.getVisibleRegion();
        if (!mounted ||
            requestId != _worldGalleryRequestId ||
            !_isUsableController(controller)) {
          return;
        }
        bounds = MemoryMapBounds(
          south: math.min(visible.southwest.latitude, visible.northeast.latitude).toDouble(),
          west: visible.southwest.longitude,
          north: math.max(visible.southwest.latitude, visible.northeast.latitude).toDouble(),
          east: visible.northeast.longitude,
        );
      }
      final postType = _currentMapPostType;
      final mediaType = _currentMapMediaType;
      final repository = _memoryRepository as MemoryMapRepositoryContract;
      final page = await repository.listMapPage(
        bounds: bounds,
        postType: postType,
        mediaType: mediaType,
        limit: 100,
      );
      if (!mounted ||
          requestId != _worldGalleryRequestId ||
          !_isUsableController(controller) ||
          !_showMemoryLayer ||
          postType != _currentMapPostType ||
          mediaType != _currentMapMediaType) {
        return;
      }
      setState(() {
        _worldGalleryMemories = page.items;
        _worldGalleryTitle = title ??
            (_selectedPlaceName?.trim().isNotEmpty == true
                ? '${_selectedPlaceName!.toUpperCase()} / ANI KEŞFİ'
                : 'BEN WORLD / ANI KEŞFİ');
        _worldGalleryTotalCount = page.totalCount;
        _worldGalleryBounds = bounds;
        _worldGalleryPostType = postType;
        _worldGalleryMediaType = mediaType;
        _worldGalleryNextCursor = page.hasMore ? page.nextCursor : null;
        _worldGalleryHasMore = page.hasMore;
        _worldGalleryLoadingMore = false;
        _worldGalleryOpen = page.items.isNotEmpty;
      });
      if (MapClusterGalleryPolicy.shouldUseLocalFallback(
        serverItemCount: page.items.length,
        localItemCount: fallbackMemories?.length ?? 0,
      )) {
        showLocalFallback();
      } else if (page.items.isEmpty && page.totalCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu bölgedeki anılar şu anda görüntülenemiyor.')),
        );
      }
    } catch (_) {
      if (mounted && requestId == _worldGalleryRequestId) {
        if (fallbackMemories != null && fallbackMemories.isNotEmpty) {
          showLocalFallback();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bölge anıları yüklenemedi. Bağlantını kontrol edip tekrar dene.')),
          );
        }
      }
    } finally {
      if (mounted && requestId == _worldGalleryRequestId) {
        setState(() => _worldGalleryOpening = false);
      }
    }
  }

  Future<void> _loadMoreWorldGalleryMemories() async {
    final bounds = _worldGalleryBounds;
    final beforeId = _worldGalleryNextCursor;
    if (!_worldGalleryOpen ||
        !_worldGalleryHasMore ||
        _worldGalleryLoadingMore ||
        bounds == null ||
        beforeId == null ||
        _memoryRepository is! MemoryMapRepositoryContract) {
      return;
    }
    final requestId = _worldGalleryRequestId;
    setState(() => _worldGalleryLoadingMore = true);
    try {
      final page = await (_memoryRepository as MemoryMapRepositoryContract).listMapPage(
        bounds: bounds,
        postType: _worldGalleryPostType,
        mediaType: _worldGalleryMediaType,
        limit: 100,
        beforeId: beforeId,
      );
      if (!mounted || requestId != _worldGalleryRequestId || !_worldGalleryOpen) return;

      final knownIds = _worldGalleryMemories.map((memory) => memory.id).toSet();
      final additions = page.items.where((memory) => !knownIds.contains(memory.id)).toList(growable: false);
      setState(() {
        _worldGalleryMemories = [..._worldGalleryMemories, ...additions];
        _worldGalleryTotalCount = page.totalCount;
        _worldGalleryHasMore = page.hasMore;
        _worldGalleryNextCursor = page.hasMore ? page.nextCursor : null;
      });
    } catch (_) {
      // Keep loaded pages and leave the manual retry action available.
    } finally {
      if (mounted && requestId == _worldGalleryRequestId && _worldGalleryOpen) {
        setState(() => _worldGalleryLoadingMore = false);
      }
    }
  }

  void _closeWorldGallery() {
    _worldGalleryRequestId++;
    if (!mounted) return;
    setState(() {
      _worldGalleryOpen = false;
      _worldGalleryLoadingMore = false;
      _worldGalleryOpening = false;
      _worldGalleryHasMore = false;
      _worldGalleryNextCursor = null;
      _worldGalleryBounds = null;
    });
  }

  void _openFullMemory(Memory memory) {
    if (!mounted) return;
    // Ignore a background cluster-page response after the user has opened
    // one of the visible memories in the full-screen viewer.
    _worldGalleryRequestId++;
    setState(() {
      _worldGalleryOpen = false;
      _worldGalleryOpening = false;
    });
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MemoryFullscreenViewer(
          memory: memory,
          memories: widget.memories,
          onDelete: widget.onDelete,
          onRefresh: widget.onRefresh,
          socialRepository: widget.socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: _memoryRepository,
          connectRepository: widget.connectRepository,
                              trustRepository: widget.trustRepository,
        ),
      ),
    );
  }

  void _clearVisibleDiscoveries() {
    _discoveryRequestId++;
    if (!mounted ||
        (_visibleDiscoveryMemories.isEmpty &&
            _visibleDiscoveryCount == 0 &&
            _visibleDiscoverySignature.isEmpty)) {
      return;
    }
    setState(() {
      _visibleDiscoveryMemories = const <Memory>[];
      _visibleDiscoveryCount = 0;
      _visibleDiscoverySignature = '';
    });
  }

  Future<void> _refreshVisibleDiscoveries({
    LatLngBounds? visibleBounds,
    int? cameraRevision,
  }) async {
    final activeCameraRevision = cameraRevision ?? _cameraMoveRevision;
    if (!mounted) return;
    if (widget.profilePreview) {
      _discoveryRequestId++;
      if (_visibleDiscoveryMemories.isNotEmpty ||
          _visibleDiscoveryCount != 0 ||
          _visibleDiscoverySignature.isNotEmpty) {
        setState(() {
          _visibleDiscoveryMemories = const <Memory>[];
          _visibleDiscoveryCount = 0;
          _visibleDiscoverySignature = '';
        });
      }
      return;
    }
    if (!_styleReady || !_showMemoryLayer || !mounted) return;
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final requestId = ++_discoveryRequestId;
    try {
      final placeBounds = _selectedPlaceBounds;
      if (placeBounds != null &&
          _memoryRepository is MemoryMapRepositoryContract) {
        final bounds = MemoryMapBounds(
          south: placeBounds.south,
          west: placeBounds.west,
          north: placeBounds.north,
          east: placeBounds.east,
        );
        final postType = _currentMapPostType;
        final mediaType = _currentMapMediaType;
        final page = await (_memoryRepository as MemoryMapRepositoryContract)
            .listMapPage(
          bounds: bounds,
          postType: postType,
          mediaType: mediaType,
          limit: 8,
        );
        if (!mounted ||
            !_isUsableController(controller) ||
            requestId != _discoveryRequestId ||
            activeCameraRevision != _cameraMoveRevision ||
            placeBounds != _selectedPlaceBounds ||
            postType != _currentMapPostType ||
            mediaType != _currentMapMediaType) {
          return;
        }
        final cards = page.items.take(8).toList(growable: false);
        final signature =
            'place:${_selectedPlaceName ?? ''}:$postType:$mediaType:${page.totalCount}:${cards.map((memory) => memory.id).join('|')}';
        if (signature == _visibleDiscoverySignature) return;
        setState(() {
          _visibleDiscoveryMemories = cards;
          _visibleDiscoveryCount = page.totalCount;
          _visibleDiscoverySignature = signature;
        });
        return;
      }

      final visible = visibleBounds ?? await controller.getVisibleRegion();
      if (!_isUsableController(controller) ||
          activeCameraRevision != _cameraMoveRevision ||
          requestId != _discoveryRequestId) {
        return;
      }

      final localVisible = _mapMemories
          .where((memory) => _isInsideVisibleRegion(memory, visible))
          .toList(growable: true)
        ..sort((a, b) {
          final distance = _distanceFromCamera(a).compareTo(
            _distanceFromCamera(b),
          );
          if (distance != 0) return distance;
          return b.createdAt.compareTo(a.createdAt);
        });

      final cards = localVisible.take(8).toList(growable: false);
      final count = _viewportQuerySucceeded &&
              _viewportQueryPostType == _currentMapPostType &&
              _viewportQueryMediaType == _currentMapMediaType
          ? _viewportMemoryCount
          : localVisible.length;
      final signature =
          '$count:${cards.map((memory) => memory.id).join('|')}';
      if (!mounted || signature == _visibleDiscoverySignature) return;

      setState(() {
        _visibleDiscoveryMemories = cards;
        _visibleDiscoveryCount = count;
        _visibleDiscoverySignature = signature;
      });
    } catch (_) {
      // The map remains fully usable if the native viewport query fails.
    }
  }

  bool _isInsideVisibleRegion(Memory memory, LatLngBounds bounds) {
    final latitude = memory.latitude;
    final longitude = memory.longitude;
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite) {
      return false;
    }

    final south = math.min(
      bounds.southwest.latitude,
      bounds.northeast.latitude,
    );
    final north = math.max(
      bounds.southwest.latitude,
      bounds.northeast.latitude,
    );
    final latitudePadding = (north - south).abs() * .08;
    if (latitude < south - latitudePadding ||
        latitude > north + latitudePadding) {
      return false;
    }

    final west = bounds.southwest.longitude;
    final east = bounds.northeast.longitude;
    final rawSpan = east - west;
    final longitudeSpan = rawSpan >= 359.5
        ? 360.0
        : ((rawSpan % 360.0) + 360.0) % 360.0;
    if (longitudeSpan >= 359.5 || longitudeSpan < .0001) return true;

    final longitudePadding = math.min(
      (360.0 - longitudeSpan) / 2,
      longitudeSpan * .08,
    );
    final start = ((west - longitudePadding + 540.0) % 360.0) - 180.0;
    final offset = ((longitude - start + 360.0) % 360.0);
    return offset <= longitudeSpan + longitudePadding * 2;
  }

  double _distanceFromCamera(Memory memory) {
    final latitudeA = _target.latitude * math.pi / 180.0;
    final latitudeB = memory.latitude! * math.pi / 180.0;
    final deltaLatitude = latitudeB - latitudeA;
    final deltaLongitude =
        (memory.longitude! - _target.longitude) * math.pi / 180.0;
    final haversine = math.pow(math.sin(deltaLatitude / 2), 2) +
        math.cos(latitudeA) *
            math.cos(latitudeB) *
            math.pow(math.sin(deltaLongitude / 2), 2);
    return 6371000 *
        2 *
        math.asin(math.sqrt(haversine.clamp(0.0, 1.0)));
  }

  Future<void> _clearMemoryAnnotations(
    MapLibreMapController controller,
  ) async {
    if (!_isUsableController(controller)) return;
    try {
      await controller.clearSymbols();
    } catch (_) {}
    if (!_isUsableController(controller)) return;
    try {
      await controller.clearCircles();
    } catch (_) {}
    if (!_isUsableController(controller)) return;
    try {
      await controller.clearLines();
    } catch (_) {}
  }

  Future<void> _addBenMemoryLayer(MapLibreMapController controller) async {
    if (!_isUsableController(controller) || !_styleReady) return;
    await _clearMemoryAnnotations(controller);
    if (!_isUsableController(controller)) return;
    if (_showMemoryLayer) {
      if (widget.profilePreview) {
        await _refreshWorldTilePositions();
      } else {
        _scheduleMapViewportRefresh();
      }
    } else if (mounted) {
      setState(() => _worldTilePositions = const <_WorldTilePosition>[]);
    }
  }

  void _focusRequestedMemory() {
    final memory = widget.focusMemory;
    if (!_styleReady ||
        memory == null ||
        !memory.hasLocation ||
        memory.isExpired) {
      return;
    }
    _selectMemory(memory.id, fallbackMemory: memory);
  }

  void _selectMemory(String memoryId, {Memory? fallbackMemory}) {
    final memory =
        (fallbackMemory?.id == memoryId ? fallbackMemory : null) ??
        _locatedMemories.firstOrNullWhere((item) => item.id == memoryId) ??
        _visibleDiscoveryMemories.firstOrNullWhere(
          (item) => item.id == memoryId,
        );
    final controller = _controller;
    final latitude = memory?.latitude;
    final longitude = memory?.longitude;
    if (memory == null ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        controller == null ||
        !_isUsableController(controller)) {
      return;
    }
    setState(() {
      _selectedMemory = memory;
      _worldGalleryOpen = false;
      _worldGalleryOpening = false;
    });
    unawaited(
      controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(latitude, longitude),
            zoom: _streetMode ? 18.7 : 17.3,
            tilt: _streetMode ? 74 : 62,
            bearing: _bearing,
          ),
        ),
        duration: const Duration(milliseconds: 1050),
      ).catchError((Object _) => false),
    );
  }

  Future<void> _toggleStreetMode() async {
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;
    final next = !_streetMode;
    setState(() => _streetMode = next);
    final target = _selectedMemory == null
        ? _target
        : LatLng(_selectedMemory!.latitude!, _selectedMemory!.longitude!);
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: next ? math.max(_zoom, 18.4) : math.min(_zoom, 16.0),
            tilt: next ? 74 : 58,
            bearing: _bearing,
          ),
        ),
        duration: const Duration(milliseconds: 900),
      );
    } catch (_) {}
  }

  Future<void> _walk(int direction) async {
    final controller = _controller;
    if (controller == null) return;

    final current = await controller.queryCameraPosition() ??
        CameraPosition(target: _target, zoom: _zoom, tilt: _tilt, bearing: _bearing);
    final distanceMeters = direction * 12.0;
    final bearingRadians = current.bearing * math.pi / 180.0;
    final latRadians = current.target.latitude * math.pi / 180.0;
    final dLat = distanceMeters * math.cos(bearingRadians) / 111320.0;
    final dLon = distanceMeters * math.sin(bearingRadians) /
        (111320.0 * math.max(.2, math.cos(latRadians)));

    final target = LatLng(
      current.target.latitude + dLat,
      current.target.longitude + dLon,
    );
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: target,
          zoom: math.max(current.zoom, 18.4),
          tilt: math.max(current.tilt, 72),
          bearing: current.bearing,
        ),
      ),
      duration: const Duration(milliseconds: 420),
    );
  }

  Future<void> _turn(double degrees) async {
    final controller = _controller;
    if (controller == null) return;
    final current = await controller.queryCameraPosition() ??
        CameraPosition(target: _target, zoom: _zoom, tilt: _tilt, bearing: _bearing);
    final bearing = (current.bearing + degrees) % 360;
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: current.target,
          zoom: math.max(current.zoom, 18.4),
          tilt: math.max(current.tilt, 72),
          bearing: bearing < 0 ? bearing + 360 : bearing,
        ),
      ),
      duration: const Duration(milliseconds: 300),
    );
  }

  void _clearSelectedMemory() {
    if (!mounted || _selectedMemory == null) return;
    setState(() => _selectedMemory = null);
    unawaited(_refreshVisibleDiscoveries());
  }



  Future<void> _openCityOverview() async {
    final region = _currentWorldRegion;
    if (region == null) return;
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final repository = widget.worldRepository;
    if (repository is WorldPlaceSearchRepositoryContract) {
      final placeSearchRepository =
          repository as WorldPlaceSearchRepositoryContract;
      try {
        final candidates = await placeSearchRepository.searchPlaces(
          '${region.region}, ${region.country}',
          limit: 6,
        );
        final place = candidates.where((candidate) {
          final category = candidate.category.toLowerCase();
          return category == 'city' ||
              category == 'administrative' ||
              category == 'municipality' ||
              candidate.name.toLowerCase() == region.region.toLowerCase();
        }).firstOrNull;
        if (!mounted || !_isUsableController(controller)) return;
        if (place != null) {
          // Reuse the same bounds-aware 3D navigation as a selected search
          // result, including its region-wide memory discovery boundary.
          await _selectPlace(place);
          return;
        }
      } catch (_) {
        // Fall back to the current viewport centre if city lookup fails.
      }
    }

    setState(() {
      _selectedPlaceBounds = null;
      _selectedPlaceName = null;
      _activeWorldPlace = null;
    });
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _target,
          zoom: 11.4,
          tilt: 36,
          bearing: _bearing,
        ),
      ),
      duration: const Duration(milliseconds: 820),
    );
  }

  Future<void> _openSelectedPlaceOverview() async {
    final place = _activeWorldPlace;
    if (place != null) await _selectPlace(place);
  }

  Future<void> _flyToNearestMemory() async {
    final memories = _locatedMemories;
    if (memories.isEmpty) return;
    final nearest = memories.reduce(
      (a, b) => _distanceFromCamera(a) <= _distanceFromCamera(b) ? a : b,
    );
    _selectMemory(nearest.id);
  }

  Future<void> _locateUser() async {
    final controller = _controller;
    if (controller == null || !_isUsableController(controller)) return;

    final result = await _locationService.getCurrent(context);
    if (!mounted || !result.ok || result.snapshot == null) return;

    final location = result.snapshot!.latLng;
    // LocationService uses latlong2.LatLng; MapLibre needs its own LatLng type.
    final point = LatLng(location.latitude, location.longitude);
    setState(() {});
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: point,
            zoom: 16.2,
            tilt: 60,
            bearing: _bearing,
          ),
        ),
        duration: const Duration(milliseconds: 850),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Konum alındı ancak harita bu noktaya taşınamadı.')),
      );
    }
  }
}

class _MemoryDensityPosition {
  const _MemoryDensityPosition({
    required this.cell,
    required this.center,
    required this.diameter,
  });

  final MemoryMapDensityCell cell;
  final Offset center;
  final double diameter;
}

class _MemoryDensityGlow extends StatelessWidget {
  const _MemoryDensityGlow({
    required this.count,
    required this.diameter,
    required this.opacity,
    required this.onTap,
  });

  final int count;
  final double diameter;
  final double opacity;
  final VoidCallback onTap;

  String get _countLabel => count > 999 ? '999+' : '$count';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$count anı içeren harita yoğunluğu',
      hint: 'Bu bölgedeki anı noktalarına yaklaşır.',
      onTap: onTap,
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: opacity.clamp(0.0, 1.0).toDouble(),
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              width: diameter,
              height: diameter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF49E9DD).withValues(alpha: .32),
                      const Color(0xFF21AFAF).withValues(alpha: .19),
                      const Color(0xFF1B8092).withValues(alpha: .03),
                      Colors.transparent,
                    ],
                    stops: const [0, .38, .78, 1],
                  ),
                  border: Border.all(
                    color: const Color(0xFF67F2E7).withValues(alpha: .35),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xDD07151B),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color:
                                const Color(0xFF67F2E7).withValues(alpha: .52),
                          ),
                        ),
                        child: Text(
                          _countLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorldPlaceSearchPanel extends StatelessWidget {
  const _WorldPlaceSearchPanel({
    required this.controller,
    required this.busy,
    required this.performed,
    required this.notice,
    required this.results,
    required this.onSearch,
    required this.onSelect,
    this.onClose,
    this.showInput = true,
  });

  final TextEditingController controller;
  final bool showInput;
  final bool busy;
  final bool performed;
  final String? notice;
  final List<WorldPlace> results;
  final VoidCallback onSearch;
  final ValueChanged<WorldPlace> onSelect;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final showResults = busy || performed || notice != null || results.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showInput)
          Container(
          height: 48,
          padding: const EdgeInsets.only(left: 13, right: 5),
          decoration: BoxDecoration(
            color: const Color(0xD9122830),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF4BDDD4).withValues(alpha: .18),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .24),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              const BENSearchIcon(size:19,color:Color(0xFFEAF8F6),accentColor:Color(0xFF5BE7DE)),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => onSearch(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Şehir, ilçe veya yer ara • anıları keşfet',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: .48),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 30,
                  height: 30,
                  child: Padding(
                    padding: EdgeInsets.all(7),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF5BE7DE),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Yer ara',
                  onPressed: onSearch,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF5BE7DE),
                    size: 19,
                  ),
                ),
              if (onClose != null)
                IconButton(
                  tooltip: 'Aramayı kapat',
                  onPressed: onClose,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white70,
                    size: 18,
                  ),
                ),
            ],
          ),
        ),
        if (showResults) ...[
          const SizedBox(height: 7),
          Container(
            constraints: const BoxConstraints(maxHeight: 230),
            decoration: BoxDecoration(
              color: const Color(0xE812252C),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: const Color(0xFF4BDDD4).withValues(alpha: .16),
              ),
            ),
            child: results.isNotEmpty
                ? ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    itemCount: results.length + 1,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: .07),
                    ),
                    itemBuilder: (context, index) {
                      if (index == results.length) {
                        return const Padding(
                          padding: EdgeInsets.fromLTRB(12, 7, 12, 8),
                          child: Text(
                            '© OpenStreetMap contributors',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      }
                      final place = results[index];
                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => onSelect(place),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.place_rounded,
                                  color: Color(0xFF5BE7DE),
                                  size: 17,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        place.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        place.displayName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: .54),
                                          fontSize: 9,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.north_west_rounded,
                                  color: Colors.white54,
                                  size: 14,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  )
                : Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      busy
                          ? 'Yerler aranıyor…'
                          : notice ?? 'Sonuç bulunamadı.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .72),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}


class _ClanEventMapPosition {
  const _ClanEventMapPosition({required this.data, required this.center});
  final Map<String, dynamic> data;
  final Offset center;
}

class _WorldMapMixedClusterGroup {
  const _WorldMapMixedClusterGroup({
    required this.members,
    required this.composition,
  });

  final List<WorldMapOverlayCandidate<Object>> members;
  final WorldMapClusterComposition composition;
}

class _WorldMapClusterDetailsSheet extends StatelessWidget {
  const _WorldMapClusterDetailsSheet({
    required this.group,
    required this.onSelect,
  });

  final _WorldMapMixedClusterGroup group;
  final ValueChanged<WorldMapOverlayCandidate<Object>> onSelect;

  String _title(WorldMapOverlayCandidate<Object> candidate) {
    final value = candidate.value;
    if (value is _WorldTilePosition) {
      return value.memories.length == 1
          ? 'Anı'
          : '${value.memories.length} anı';
    }
    if (value is _MapAdPosition) {
      return value.data['business_name']?.toString() ?? 'Sponsorlu işletme';
    }
    if (value is _FeaturedPlaceMapPosition) {
      return value.data['title']?.toString() ?? 'Öne çıkan mekân';
    }
    if (value is _ClanEventMapGroup) {
      if (value.events.length > 1) return '${value.events.length} etkinlik';
      return value.events.first.data['title']?.toString() ?? 'BEN World etkinliği';
    }
    return 'Harita içeriği';
  }

  String _subtitle(WorldMapOverlayCandidate<Object> candidate) {
    final value = candidate.value;
    if (value is _WorldTilePosition) {
      final stories = value.memories.where((memory) => memory.isStory).length;
      final memories = value.memories.length - stories;
      return '$stories Story · $memories Kalıcı Anı';
    }
    if (value is _MapAdPosition) return 'Sponsorlu işletme';
    if (value is _FeaturedPlaceMapPosition) {
      final kind = value.data['kind']?.toString() ?? 'featured_place';
      return switch (kind) {
        'editorial' => 'BEN World keşif önerisi',
        'event_zone' => 'Etkinlik alanı',
        'public_point' => 'Kamusal nokta',
        _ => 'Öne çıkan mekân',
      };
    }
    if (value is _ClanEventMapGroup) return 'BEN WORLD / Etkinlik';
    return 'BEN World';
  }

  IconData _icon(WorldMapOverlayCandidate<Object> candidate) {
    final value = candidate.value;
    if (value is _WorldTilePosition) return Icons.auto_awesome_rounded;
    if (value is _MapAdPosition) return Icons.storefront_rounded;
    if (value is _FeaturedPlaceMapPosition) return Icons.place_rounded;
    if (value is _ClanEventMapGroup) return Icons.event_available_rounded;
    return Icons.layers_rounded;
  }

  Color _accent(WorldMapOverlayCandidate<Object> candidate) {
    final value = candidate.value;
    if (value is _MapAdPosition) return BenTokens.gold;
    if (value is _FeaturedPlaceMapPosition) return BenTokens.violet;
    if (value is _ClanEventMapGroup) return BenTokens.cyan;
    return BenTokens.success;
  }

  @override
  Widget build(BuildContext context) {
    final members = group.members.toList(growable: false)
      ..sort((a, b) {
        final priority = b.priority.compareTo(a.priority);
        return priority != 0 ? priority : a.key.compareTo(b.key);
      });

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .68,
      ),
      decoration: BoxDecoration(
        color: const Color(0xF20B171D),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .25),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'BÖLGE KEŞFİ',
                    style: TextStyle(
                      color: BenTokens.cyan,
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${group.composition.totalCount} içerik · ${members.length} konum işareti',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    group.composition.accessibilityLabel,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .62),
                      fontSize: 11,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                itemCount: members.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  color: Colors.white.withValues(alpha: .07),
                ),
                itemBuilder: (context, index) {
                  final candidate = members[index];
                  final accent = _accent(candidate);
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: accent.withValues(alpha: .38),
                        ),
                      ),
                      child: Icon(_icon(candidate), color: accent, size: 20),
                    ),
                    title: Text(
                      _title(candidate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      _subtitle(candidate),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .58),
                        fontSize: 10,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white54,
                    ),
                    onTap: () => onSelect(candidate),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClanEventMapGroup {
  _ClanEventMapGroup(Iterable<_ClanEventMapPosition> positions)
      : events = List<_ClanEventMapPosition>.unmodifiable(positions);

  final List<_ClanEventMapPosition> events;

  Offset get center {
    final x = events.fold<double>(0, (sum, item) => sum + item.center.dx) / events.length;
    final y = events.fold<double>(0, (sum, item) => sum + item.center.dy) / events.length;
    return Offset(x, y);
  }
}

class _ClanEventMapBadge extends StatelessWidget {
  const _ClanEventMapBadge({
    required this.count,
    required this.onTap,
    required this.onLongPress,
  });

  final int count;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: count == 1 ? 'Klan etkinliği' : '$count klan etkinliği',
        hint: 'Haritada yakınlaştırır; basılı tutarak etkinlikleri listeler.',
        onTap: onTap,
        onLongPress: onLongPress,
        child: ExcludeSemantics(
          child: GestureDetector(
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox(
              width: WorldMapOverlayGeometry.communityEventPinWidth,
              height: WorldMapOverlayGeometry.communityEventPinHeight,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: BenTokens.night.withValues(alpha: .96),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: BenTokens.cyan, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: BenTokens.cyan.withValues(alpha: .24),
                          blurRadius: 15,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.event_available_rounded,
                      color: BenTokens.cyan,
                      size: 20,
                    ),
                  ),
                  if (count > 1)
                    Positioned(
                      top: -1,
                      right: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: BenTokens.cyan,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: BenTokens.night, width: 1),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            color: BenTokens.night,
                            fontSize: 8,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  const Positioned(
                    bottom: 13,
                    child: Text(
                      'ETKİNLİK',
                      style: TextStyle(
                        color: BenTokens.cyan,
                        fontSize: 7,
                        letterSpacing: .55,
                        fontWeight: FontWeight.w900,
                        shadows: [Shadow(color: Colors.black, blurRadius: 5)],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    child: _MapPinTail(
                      width: WorldMapOverlayGeometry.communityEventTailWidth,
                      height: WorldMapOverlayGeometry.communityEventTailHeight,
                      accent: BenTokens.cyan,
                      fill: BenTokens.night,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

DateTime? _parseClanEventDate(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  var raw = value.trim().replaceFirst(' ', 'T');
  if (!raw.endsWith('Z') && raw.length == 19) raw = '$raw' + 'Z';
  return DateTime.tryParse(raw)?.toLocal();
}

String _formatClanEventDate(DateTime date) =>
    date.day.toString().padLeft(2, '0') +
    '.' +
    date.month.toString().padLeft(2, '0') +
    '.' +
    date.year.toString() +
    ' · ' +
    date.hour.toString().padLeft(2, '0') +
    ':' +
    date.minute.toString().padLeft(2, '0');

class _FeaturedPlaceMapPosition {
  const _FeaturedPlaceMapPosition({
    required this.data,
    required this.center,
  });

  final Map<String, dynamic> data;
  final Offset center;
}

class _MapAdPosition {
  const _MapAdPosition({required this.data, required this.center});
  final Map<String, dynamic> data;
  final Offset center;
}

class _MapFeaturedPlaceBubble extends StatelessWidget {
  const _MapFeaturedPlaceBubble({
    required this.title,
    required this.kind,
    required this.onTap,
  });

  final String title;
  final String kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = switch (kind) {
      'editorial' => BenTokens.violet,
      'event_zone' => BenTokens.gold,
      'public_point' => BenTokens.success,
      _ => BenTokens.cyan,
    };
    final icon = switch (kind) {
      'editorial' => Icons.auto_awesome_rounded,
      'event_zone' => Icons.event_available_rounded,
      'public_point' => Icons.public_rounded,
      _ => Icons.place_rounded,
    };
    final label = switch (kind) {
      'editorial' => 'KEŞİF',
      'event_zone' => 'ETKİNLİK',
      'public_point' => 'KAMUSAL',
      _ => 'MEKÂN',
    };

    return Semantics(
      button: true,
      label: '$title, BEN World $label',
      child: Tooltip(
        message: '$title · $label',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: SizedBox(
              width: WorldMapOverlayGeometry.featuredPlacePinWidth,
              height: WorldMapOverlayGeometry.featuredPlacePinHeight,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  SizedBox(
                    width: WorldMapOverlayGeometry.featuredPlacePinWidth,
                    height: WorldMapOverlayGeometry.featuredPlaceBodyHeight,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 43,
                          height: 43,
                          decoration: BoxDecoration(
                            color: const Color(0xF20B171D),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: accent, width: 1.6),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: .32),
                                blurRadius: 14,
                                spreadRadius: 1,
                              ),
                              const BoxShadow(
                                color: Color(0x88000000),
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Icon(icon, color: accent, size: 21),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 76),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xE90A171D),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: accent.withValues(alpha: .4),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 6.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: .45,
                                ),
                              ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 8,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    child: _MapPinTail(
                      width: WorldMapOverlayGeometry.featuredPlaceTailWidth,
                      height: WorldMapOverlayGeometry.featuredPlaceTailHeight,
                      accent: accent,
                      fill: const Color(0xF20B171D),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapSponsoredBubble extends StatelessWidget {
  const _MapSponsoredBubble({
    required this.name,
    required this.imageUrl,
    required this.onTap,
  });

  final String name;
  final String imageUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Reklam. $name.',
        hint: 'Sponsorlu işletme tanıtımını açar.',
        onTap: onTap,
        child: ExcludeSemantics(
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              width: WorldMapOverlayGeometry.sponsoredPinWidth,
              height: WorldMapOverlayGeometry.sponsoredPinHeight,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Container(
                    width: WorldMapOverlayGeometry.sponsoredBodyWidth,
                    height: WorldMapOverlayGeometry.sponsoredBodyHeight,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xF51A2020),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: const Color(0xFFFFC857),
                        width: 1.5,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                        BoxShadow(
                          color: Color(0x33FFC857),
                          blurRadius: 14,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 46,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A3432),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: imageUrl.startsWith('https://')
                              ? Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.storefront_rounded,
                                    color: Color(0xFFFFC857),
                                    size: 20,
                                  ),
                                )
                              : const Icon(
                                  Icons.storefront_rounded,
                                  color: Color(0xFFFFC857),
                                  size: 20,
                                ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'REKLAM',
                          style: TextStyle(
                            color: Color(0xFFFFC857),
                            fontSize: 7,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .5,
                          ),
                        ),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    child: _MapPinTail(
                      width: WorldMapOverlayGeometry.sponsoredTailWidth,
                      height: WorldMapOverlayGeometry.sponsoredTailHeight,
                      accent: const Color(0xFFFFC857),
                      fill: const Color(0xF51A2020),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _ProjectedWorldMemory {
  final Memory memory;
  final Offset center;
  const _ProjectedWorldMemory({required this.memory, required this.center});
}

class _WorldTilePosition {
  final List<Memory> memories;
  final Offset center;
  final bool isPersonal;
  const _WorldTilePosition({
    required this.memories,
    required this.center,
    required this.isPersonal,
  });
  bool get isCluster => memories.length > 1;

  double get clusterDiameter =>
      (66.0 + math.min(14.0, math.log(memories.length + 1) * 2.3))
          .clamp(66.0, 80.0)
          .toDouble();
}


enum _MapContentFilter { all, stories, memories }
enum _MapMediaFilter { all, photo, video, music, location, text }

class _MapContentFilterBar extends StatelessWidget {
  final _MapContentFilter selected;
  final ValueChanged<_MapContentFilter> onSelected;
  final _MapMediaFilter mediaSelected;
  final ValueChanged<_MapMediaFilter> onMediaSelected;
  final String? locationLabel;
  final VoidCallback? onLocationTap;

  const _MapContentFilterBar({
    required this.selected,
    required this.onSelected,
    required this.mediaSelected,
    required this.onMediaSelected,
    this.locationLabel,
    this.onLocationTap,
  });

  static String _mediaLabel(_MapMediaFilter filter) => switch (filter) {
        _MapMediaFilter.all => 'İçerik türü',
        _MapMediaFilter.photo => 'Fotoğraf',
        _MapMediaFilter.video => 'Video',
        _MapMediaFilter.music => 'Müzik',
        _MapMediaFilter.location => 'Konum',
        _MapMediaFilter.text => 'Yazı',
      };

  @override
  Widget build(BuildContext context) {
    const options = <(_MapContentFilter, String, IconData)>[
      (_MapContentFilter.all, 'Tümü', Icons.public_rounded),
      (_MapContentFilter.stories, 'Story', Icons.bolt_rounded),
      (_MapContentFilter.memories, 'Kalıcı', Icons.bookmark_rounded),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (locationLabel?.trim().isNotEmpty == true) ...[
            Material(
              color: const Color(0xE609171D),
              borderRadius: BorderRadius.circular(99),
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: onLocationTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: BenTokens.cyan.withValues(alpha: .28)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.location_on_rounded, size: 14, color: BenTokens.cyan),
                    const SizedBox(width: 5),
                    Text(locationLabel!, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: BenTokens.white, fontSize: 10, fontWeight: FontWeight.w900)),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
          for (final option in options) ...[
            if (option != options.first) const SizedBox(width: 7),
            Material(
              color: selected == option.$1 ? BenTokens.cyan : const Color(0xE609171D),
              borderRadius: BorderRadius.circular(99),
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => onSelected(option.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: selected == option.$1 ? BenTokens.cyan : BenTokens.cyan.withValues(alpha: .22),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(option.$3, size: 14, color: selected == option.$1 ? BenTokens.ink : BenTokens.cyan),
                      const SizedBox(width: 6),
                      Text(option.$2, style: TextStyle(
                        color: selected == option.$1 ? BenTokens.ink : BenTokens.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      )),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 7),
          PopupMenuButton<_MapMediaFilter>(
            tooltip: 'İçerik türünü filtrele',
            initialValue: mediaSelected,
            onSelected: onMediaSelected,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _MapMediaFilter.all, child: Text('Tüm içerikler')),
              PopupMenuItem(value: _MapMediaFilter.photo, child: Text('Fotoğraf')),
              PopupMenuItem(value: _MapMediaFilter.video, child: Text('Video')),
              PopupMenuItem(value: _MapMediaFilter.music, child: Text('Müzik')),
              PopupMenuItem(value: _MapMediaFilter.location, child: Text('Konum')),
              PopupMenuItem(value: _MapMediaFilter.text, child: Text('Yazı kartları')),
            ],
            child: Material(
              color: mediaSelected == _MapMediaFilter.all ? const Color(0xE609171D) : BenTokens.cyan,
              borderRadius: BorderRadius.circular(99),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: mediaSelected == _MapMediaFilter.all ? BenTokens.cyan.withValues(alpha: .22) : BenTokens.cyan,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.filter_alt_rounded, size: 14, color: mediaSelected == _MapMediaFilter.all ? BenTokens.cyan : BenTokens.ink),
                    const SizedBox(width: 5),
                    Text(_mediaLabel(mediaSelected), style: TextStyle(
                      color: mediaSelected == _MapMediaFilter.all ? BenTokens.white : BenTokens.ink,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    )),
                    const SizedBox(width: 3),
                    Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: mediaSelected == _MapMediaFilter.all ? BenTokens.white : BenTokens.ink),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorldMemoryTile extends StatelessWidget {
  final MediaRepositoryContract mediaRepository;
  final Memory memory;
  final bool personal;
  final VoidCallback onTap;

  const _WorldMemoryTile({
    required this.mediaRepository,
    required this.memory,
    required this.personal,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = memory.isStory ? BenTokens.cyan : BenTokens.gold;
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : 'BEN anısı';
    final kind = memory.isStory ? 'Story' : 'Kalıcı anı';
    final owner = personal ? 'Kişisel' : 'Keşif';

    return Semantics(
      button: true,
      label: '$kind. $title. $owner harita anısı.',
      hint: 'Anı ayrıntılarını açar.',
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: WorldMapOverlayGeometry.memoryPinWidth,
            height: WorldMapOverlayGeometry.memoryPinHeight,
            child: Stack(
              alignment: Alignment.topCenter,
              clipBehavior: Clip.none,
              children: [
                Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, .001)
                    ..rotateX(-.045)
                    ..rotateY(.035),
                  child: Container(
              width: WorldMapOverlayGeometry.memoryPinWidth,
              height: WorldMapOverlayGeometry.memoryCardHeight,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: .95),
                    BenTokens.panel,
                    accent.withValues(alpha: .55),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: .28),
                    blurRadius: 18,
                    spreadRadius: 1,
                    offset: const Offset(0, 8),
                  ),
                  const BoxShadow(
                    color: Colors.black87,
                    blurRadius: 12,
                    offset: Offset(0, 7),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (memory.hasPhoto)
                      Image.file(
                        memory.photo!,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, __, ___) => _fallback(accent),
                      )
                    else if (memory.type == MemoryType.photo &&
                        memory.mediaUrl?.trim().isNotEmpty == true)
                      Image.network(
                        mediaRepository
                            .resolveProtectedMedia(memory.mediaUrl!)
                            .uri
                            .toString(),
                        headers: mediaRepository
                            .resolveProtectedMedia(memory.mediaUrl!)
                            .headers,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, __, ___) => _fallback(accent),
                      )
                    else
                      _fallback(accent),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x08000000),
                            Color(0xE800080D),
                          ],
                          stops: [.24, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xD9071117),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: accent.withValues(alpha: .65),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              memory.isStory
                                  ? Icons.bolt_rounded
                                  : Icons.bookmark_rounded,
                              color: accent,
                              size: 9,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              memory.isStory ? 'STORY' : 'KALICI',
                              style: TextStyle(
                                color: accent,
                                fontSize: 7,
                                letterSpacing: .35,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: personal
                          ? Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: const Color(0xE6071117),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: BenTokens.gold.withValues(alpha: .9),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: BenTokens.gold.withValues(alpha: .28),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.person_rounded,
                                color: BenTokens.gold,
                                size: 11,
                              ),
                            )
                          : Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: .8),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                    ),
                    Positioned(
                      left: 7,
                      right: 7,
                      bottom: 7,
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  child: _MapPinTail(
                    width: WorldMapOverlayGeometry.memoryTailWidth,
                    height: WorldMapOverlayGeometry.memoryTailHeight,
                    accent: accent,
                    fill: BenTokens.panel,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallback(Color accent) => Container(
        color: BenTokens.panel,
        alignment: Alignment.center,
        child: Icon(
          memory.type == MemoryType.video
              ? Icons.play_circle_fill_rounded
              : memory.type == MemoryType.location
                  ? Icons.place_rounded
                  : Icons.auto_awesome_rounded,
          color: accent,
          size: 32,
        ),
      );
}

class _WorldMemoryClusterTile extends StatelessWidget {
  final int count;
  final MapClusterComposition composition;
  final double size;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final String interactionHint;

  const _WorldMemoryClusterTile({
    required this.count,
    required this.composition,
    required this.size,
    required this.onTap,
    required this.onLongPress,
    required this.interactionHint,
  });

  String get _countLabel => count > 999
      ? '${(count / 1000).toStringAsFixed(count >= 10000 ? 0 : 1)}K'
      : '$count';

  String _compactCount(int value) {
    if (value > 999) {
      return '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}K';
    }
    return '$value';
  }

  Widget _kindSummary() {
    if (composition.isMixed) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bolt_rounded, color: BenTokens.cyan, size: 9),
            const SizedBox(width: 1),
            Text(
              _compactCount(composition.storyCount),
              style: const TextStyle(
                color: BenTokens.cyan,
                fontSize: 8,
                fontWeight: FontWeight.w900,
                height: 1,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.bookmark_rounded, color: BenTokens.gold, size: 8),
            const SizedBox(width: 1),
            Text(
              _compactCount(composition.permanentMemoryCount),
              style: const TextStyle(
                color: BenTokens.gold,
                fontSize: 8,
                fontWeight: FontWeight.w900,
                height: 1,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          composition.storyCount > 0
              ? Icons.bolt_rounded
              : Icons.bookmark_rounded,
          color: composition.storyCount > 0 ? BenTokens.cyan : BenTokens.gold,
          size: 9,
        ),
        const SizedBox(width: 2),
        Text(
          composition.storyCount > 0 ? 'STORY' : 'KALICI',
          style: TextStyle(
            color: composition.storyCount > 0 ? BenTokens.cyan : BenTokens.gold,
            fontSize: 7,
            letterSpacing: .35,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = composition.accessibilityLabel;
    return Semantics(
      button: true,
      label: label,
      hint: interactionHint,
      child: Tooltip(
        message: '$label • $interactionHint',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: size - 2,
                    height: size - 2,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: BenTokens.cyan.withValues(alpha: .055),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .12),
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: BenTokens.cyanGlow,
                          blurRadius: 20,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                  CustomPaint(
                    size: Size.square(size),
                    painter: _WorldMemoryClusterRingPainter(composition),
                  ),
                  ClipPath(
                    clipper: _HexagonClipper(),
                    child: Container(
                      width: size * .84,
                      height: size * .84,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [BenTokens.panel2, BenTokens.night2],
                        ),
                        border: Border.all(color: BenTokens.cyan, width: 2),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _countLabel,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: size * .245,
                              fontWeight: FontWeight.w900,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _kindSummary(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorldMemoryClusterRingPainter extends CustomPainter {
  const _WorldMemoryClusterRingPainter(this.composition);

  final MapClusterComposition composition;

  @override
  void paint(Canvas canvas, Size size) {
    final total = composition.totalCount;
    if (total <= 0 || size.isEmpty) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height).toDouble() * .455;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .13);
    canvas.drawArc(bounds, -math.pi / 2, math.pi * 2, false, track);

    final storyCount = composition.storyCount;
    final permanentCount = composition.permanentMemoryCount;
    if (storyCount > 0 && permanentCount > 0) {
      const gap = .075;
      final usableSweep = math.pi * 2 - gap;
      final storySweep = usableSweep * composition.storyShare;
      final permanentSweep =
          usableSweep * composition.permanentMemoryShare;
      final storyPaint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = BenTokens.cyan;
      final permanentPaint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = BenTokens.gold;
      canvas.drawArc(
        bounds,
        -math.pi / 2,
        storySweep,
        false,
        storyPaint,
      );
      canvas.drawArc(
        bounds,
        -math.pi / 2 + storySweep + gap,
        permanentSweep,
        false,
        permanentPaint,
      );
    } else {
      final paint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = storyCount > 0 ? BenTokens.cyan : BenTokens.gold;
      canvas.drawArc(bounds, -math.pi / 2, math.pi * 2, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WorldMemoryClusterRingPainter oldDelegate) =>
      oldDelegate.composition.storyCount != composition.storyCount ||
      oldDelegate.composition.permanentMemoryCount !=
          composition.permanentMemoryCount;
}

class _HexagonClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(size.width * .25, 0)
      ..lineTo(size.width * .75, 0)
      ..lineTo(size.width, size.height * .5)
      ..lineTo(size.width * .75, size.height)
      ..lineTo(size.width * .25, size.height)
      ..lineTo(0, size.height * .5)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _WorldMemoryGalleryOverlay extends StatefulWidget {
  final MediaRepositoryContract mediaRepository;
  final List<Memory> memories;
  final String title;
  final int totalCount;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback onLoadMore;
  final VoidCallback onClose;
  final ValueChanged<Memory> onOpen;

  const _WorldMemoryGalleryOverlay({
    required this.mediaRepository,
    required this.memories,
    required this.title,
    required this.totalCount,
    required this.hasMore,
    required this.loadingMore,
    required this.onLoadMore,
    required this.onClose,
    required this.onOpen,
  });

  @override
  State<_WorldMemoryGalleryOverlay> createState() => _WorldMemoryGalleryOverlayState();
}

class _WorldMemoryGalleryOverlayState extends State<_WorldMemoryGalleryOverlay> {
  late final PageController _pageController;
  int _index = 0;
  double _dragOffset = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (_dragOffset > 72 || (details.primaryVelocity ?? 0) > 520) {
      widget.onClose();
    }
    setState(() => _dragOffset = 0);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClose,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [Color(0x8A061016), Color(0x00061016)],
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onVerticalDragUpdate: (details) {
              if (details.delta.dy > 0) {
                setState(() => _dragOffset = (_dragOffset + details.delta.dy).clamp(0, 180));
              }
            },
            onVerticalDragEnd: _handleVerticalDragEnd,
            child: Transform.translate(
              offset: Offset(0, _dragOffset),
              child: Container(
                height: height * .78,
                decoration: BoxDecoration(
                  color: const Color(0xF20A171D),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border.all(color: BenTokens.cyan.withValues(alpha: .28), width: 1),
                  boxShadow: const [
                    BoxShadow(color: Color(0x88000000), blurRadius: 28, offset: Offset(0, -8)),
                    BoxShadow(color: Color(0x2234D8CD), blurRadius: 22),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(27)),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 42,
                              height: 4,
                              decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '${_index + 1} / ${widget.totalCount > 0 ? widget.totalCount : widget.memories.length}',
                                style: const TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(width: 6),
                              Material(
                                color: BenTokens.cyan.withValues(alpha: .16),
                                shape: const CircleBorder(),
                                child: IconButton(
                                  tooltip: 'Haritaya dön',
                                  onPressed: widget.onClose,
                                  icon: const Icon(Icons.close_rounded, color: BenTokens.cyan, size: 21),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: widget.memories.length,
                              onPageChanged: (value) {
                                setState(() => _index = value);
                                if (widget.hasMore &&
                                    !widget.loadingMore &&
                                    value >= widget.memories.length - 4) {
                                  widget.onLoadMore();
                                }
                              },
                              itemBuilder: (context, index) {
                                final memory = widget.memories[index];
                                final title = memory.title?.trim().isNotEmpty == true ? memory.title!.trim() : 'İsimsiz anı';
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(2),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(24),
                                            gradient: const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [BenTokens.cyan, BenTokens.panel, BenTokens.gold],
                                            ),
                                            boxShadow: const [BoxShadow(color: BenTokens.cyanShadow, blurRadius: 22, offset: Offset(0, 10))],
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(22),
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                if (memory.hasPhoto)
                                                  Image.file(
                                                    memory.photo!,
                                                    fit: BoxFit.cover,
                                                    filterQuality: FilterQuality.high,
                                                    errorBuilder: (_, __, ___) => _memoryFallback(memory),
                                                  )
                                                else if (memory.type == MemoryType.photo &&
                                                    memory.mediaUrl?.trim().isNotEmpty == true)
                                                  Image.network(
                                                    widget.mediaRepository.resolveProtectedMedia(memory.mediaUrl!).uri.toString(),
                                                    headers: widget.mediaRepository.resolveProtectedMedia(memory.mediaUrl!).headers,
                                                    fit: BoxFit.cover,
                                                    filterQuality: FilterQuality.high,
                                                    errorBuilder: (_, __, ___) => _memoryFallback(memory),
                                                  )
                                                else
                                                  _memoryFallback(memory),
                                                const DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      begin: Alignment.topCenter,
                                                      end: Alignment.bottomCenter,
                                                      colors: [Color(0x12000000), Color(0xB900080D)],
                                                    ),
                                                  ),
                                                ),
                                                Positioned(
                                                  left: 14,
                                                  right: 14,
                                                  bottom: 14,
                                                  child: Text(
                                                    title,
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black87, blurRadius: 8)]),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        memory.ownerUsername?.trim().isNotEmpty == true ? '@${memory.ownerUsername!.trim()}' : 'BEN World',
                                        style: const TextStyle(color: BenTokens.cyan, fontSize: 12, fontWeight: FontWeight.w800),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        memory.hasText ? memory.text! : 'Bu konumda bırakılmış bir BEN anısı.',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.35),
                                      ),
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        child: ElevatedButton.icon(
                                          onPressed: () => widget.onOpen(memory),
                                          icon: const Icon(Icons.open_in_full_rounded, size: 17),
                                          label: const Text('ANININ TAMAMINI AÇ'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: BenTokens.cyan.withValues(alpha: .16),
                                            foregroundColor: BenTokens.cyan,
                                            padding: const EdgeInsets.symmetric(vertical: 13),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          if (widget.hasMore || widget.loadingMore)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Center(
                                child: widget.loadingMore
                                    ? const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8, color: BenTokens.cyan)),
                                          SizedBox(width: 8),
                                          Text('Bölgedeki diğer anılar yükleniyor…', style: TextStyle(color: Colors.white70, fontSize: 10)),
                                        ],
                                      )
                                    : TextButton.icon(
                                        onPressed: widget.onLoadMore,
                                        icon: const Icon(Icons.expand_more_rounded, size: 16),
                                        label: const Text('Daha fazla anı yükle'),
                                        style: TextButton.styleFrom(foregroundColor: BenTokens.cyan, visualDensity: VisualDensity.compact),
                                      ),
                              ),
                            )
                          else if (widget.memories.length > 1)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Center(
                                child: Text(
                                  'TÜM ANILAR YÜKLENDİ  •  AŞAĞI SÜRÜKLEYEREK HARİTAYA DÖN',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white54, fontSize: 8, letterSpacing: .7, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _memoryFallback(Memory memory) => Container(
        color: BenTokens.panel,
        alignment: Alignment.center,
        child: Icon(
          memory.type == MemoryType.video
              ? Icons.play_circle_fill_rounded
              : memory.type == MemoryType.location
                  ? Icons.place_rounded
                  : Icons.auto_awesome_rounded,
          color: BenTokens.cyan,
          size: 68,
        ),
      );
}



class _WorldMapDetailSheet extends StatelessWidget {
  const _WorldMapDetailSheet({
    required this.accent,
    required this.icon,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    this.hero,
    this.children = const <Widget>[],
    this.footer,
  });

  final Color accent;
  final IconData icon;
  final String eyebrow;
  final String title;
  final String? subtitle;
  final Widget? hero;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * .84;
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        decoration: BoxDecoration(
          color: const Color(0xF20A171D),
          borderRadius: BorderRadius.circular(26),
          border: Border(
            top: BorderSide(color: accent.withValues(alpha: .55), width: 1.2),
            left: BorderSide(color: Colors.white.withValues(alpha: .06)),
            right: BorderSide(color: Colors.white.withValues(alpha: .06)),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 30,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: accent.withValues(alpha: .24),
                      ),
                    ),
                    child: Icon(icon, color: accent, size: 21),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          eyebrow,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accent,
                            fontSize: 8,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.05,
                          ),
                        ),
                        if (subtitle?.trim().isNotEmpty == true) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: Colors.white.withValues(alpha: .07),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Kapat',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                        size: 19,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  height: 1.12,
                ),
              ),
              if (hero != null) ...[
                const SizedBox(height: 14),
                hero!,
              ],
              if (children.isNotEmpty) ...[
                const SizedBox(height: 14),
                ...children.map(
                  (child) => Padding(
                    padding: const EdgeInsets.only(bottom: 11),
                    child: child,
                  ),
                ),
              ],
              if (footer != null) ...[
                const SizedBox(height: 10),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WorldMapDetailLine extends StatelessWidget {
  const _WorldMapDetailLine({
    required this.icon,
    required this.label,
    required this.accent,
    this.selectable = false,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final bool selectable;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: accent, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: selectable
                  ? SelectableText(
                      label,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    )
                  : Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
            ),
          ),
        ],
      );
}

class _WorldDetailImageFallback extends StatelessWidget {
  const _WorldDetailImageFallback({
    required this.icon,
    required this.accent,
  });

  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Icon(icon, color: accent, size: 34),
        ),
      );
}

class _WorldPlaceContextHeading extends StatelessWidget {
  const _WorldPlaceContextHeading({
    required this.icon,
    required this.title,
    required this.count,
    required this.accent,
  });

  final IconData icon;
  final String title;
  final int count;
  final Color accent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 7, bottom: 2),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 15),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: accent,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .65,
                ),
              ),
            ),
            Text(
              count.toString(),
              style: TextStyle(
                color: Colors.white.withValues(alpha: .58),
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
}

class _WorldPlaceMemoryContextRow extends StatelessWidget {
  const _WorldPlaceMemoryContextRow({
    required this.memory,
    required this.onTap,
  });

  final Memory memory;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = memory.isStory ? BenTokens.cyan : BenTokens.gold;
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : memory.hasText
            ? memory.text!.trim()
            : 'BEN Anısı';
    final owner = memory.ownerUsername?.trim().isNotEmpty == true
        ? '@${memory.ownerUsername!.trim()}'
        : 'Yakınlarda paylaşıldı';
    final icon = switch (memory.type) {
      MemoryType.photo => Icons.photo_camera_rounded,
      MemoryType.video => Icons.play_circle_fill_rounded,
      MemoryType.text => Icons.article_rounded,
      MemoryType.music => Icons.music_note_rounded,
      MemoryType.location => Icons.place_rounded,
    };

    return Material(
      color: BenTokens.panel2,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: accent.withValues(alpha: .18)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${memory.isStory ? 'Story' : 'Kalıcı Anı'} · $owner',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: accent.withValues(alpha: .8), size: 19),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorldPlaceEventContextRow extends StatelessWidget {
  const _WorldPlaceEventContextRow({
    required this.event,
    required this.onTap,
  });

  final Map<String, dynamic> event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = event['title']?.toString().trim();
    final isWorldEvent = event['event_source'] == 'world';
    final clan = isWorldEvent
        ? 'BEN WORLD · ${event['category']?.toString() ?? 'Etkinlik'}'
        : event['clan_name']?.toString().trim();
    final location = event['location_name']?.toString().trim();
    final startsAt = _parseClanEventDate(event['starts_at']);
    final details = <String>[
      if (clan?.isNotEmpty == true) clan!,
      if (location?.isNotEmpty == true) location!,
      if (startsAt != null) _formatClanEventDate(startsAt),
    ].join(' · ');

    return Material(
      color: BenTokens.panel2,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: BenTokens.cyan.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.event_available_rounded,
                  color: BenTokens.cyan,
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title?.isNotEmpty == true ? title! : 'Topluluk etkinliği',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        details,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: BenTokens.cyan, size: 19),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorldPlaceContextSheet extends StatefulWidget {
  const _WorldPlaceContextSheet({
    required this.place,
    required this.memoryMapRepository,
    required this.socialRepository,
    this.worldEventsRepository,
    required this.postType,
    required this.mediaType,
    required this.showMemories,
    required this.showCommunityEvents,
    required this.onMemorySelected,
    required this.onEventSelected,
  });

  final WorldPlace place;
  final MemoryMapRepositoryContract? memoryMapRepository;
  final SocialRepositoryContract socialRepository;
  final WorldMapEventsRepositoryContract? worldEventsRepository;
  final String postType;
  final String mediaType;
  final bool showMemories;
  final bool showCommunityEvents;
  final ValueChanged<Memory> onMemorySelected;
  final ValueChanged<Map<String, dynamic>> onEventSelected;

  @override
  State<_WorldPlaceContextSheet> createState() =>
      _WorldPlaceContextSheetState();
}

class _WorldPlaceContextSheetState extends State<_WorldPlaceContextSheet> {
  List<Memory> _nearbyMemories = const <Memory>[];
  List<Map<String, dynamic>> _nearbyEvents =
      const <Map<String, dynamic>>[];
  bool _loading = true;
  bool _memoryFailed = false;
  bool _eventsFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPlaceContext());
  }

  Future<void> _loadPlaceContext() async {
    final tasks = <Future<void>>[];

    if (widget.showMemories && widget.memoryMapRepository != null) {
      tasks.add(_loadNearbyMemories());
    }
    if (widget.showCommunityEvents) {
      tasks.add(_loadNearbyEvents());
    }

    await Future.wait(tasks);
    if (!mounted) return;
    setState(() => _loading = false);
  }

  void _openWorldEventProposal() {
    final repository = widget.worldEventsRepository;
    if (repository == null) return;
    if (AuthService.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Etkinlik önermek için önce BEN hesabına giriş yapmalısın.'),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _WorldEventCreateSheet(
        place: widget.place,
        repository: repository,
        onCreated: () {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Etkinlik önerin alındı. İnceleme sonrası BEN WORLD haritasında yayınlanacak.',
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadNearbyMemories() async {
    final extent = WorldPlaceContextPolicy.boundsAround(
      latitude: widget.place.latitude,
      longitude: widget.place.longitude,
      radiusMeters: 450,
    );
    if (extent == null) {
      _memoryFailed = true;
      return;
    }

    try {
      final bounds = MemoryMapBounds(
        south: extent.south,
        west: extent.west,
        north: extent.north,
        east: extent.east,
      );
      final collected = <String, Memory>{};
      int? beforeId;
      var hasMore = true;

      // Keep this place lookup bounded even in a very dense city-centre area.
      while (hasMore && collected.length < 300) {
        final page = await widget.memoryMapRepository!.listMapPage(
          bounds: bounds,
          postType: widget.postType,
          mediaType: widget.mediaType,
          limit: 100,
          beforeId: beforeId,
        );
        for (final memory in page.items) {
          if (memory.entryFormat == 'post' &&
              !memory.isExpired &&
              memory.hasLocation) {
            collected[memory.id] = memory;
          }
        }

        final nextCursor = page.nextCursor;
        if (!page.hasMore ||
            page.items.isEmpty ||
            nextCursor <= 0 ||
            nextCursor == beforeId) {
          hasMore = false;
        } else {
          beforeId = nextCursor;
        }
      }

      _nearbyMemories = WorldPlaceContextPolicy.nearest<Memory>(
        points: collected.values.map(
          (memory) => WorldPlaceContextPoint<Memory>(
            value: memory,
            latitude: memory.latitude!,
            longitude: memory.longitude!,
          ),
        ),
        latitude: widget.place.latitude,
        longitude: widget.place.longitude,
        radiusMeters: 450,
        limit: 4,
      );
    } catch (_) {
      _memoryFailed = true;
    }
  }

  Future<void> _loadNearbyEvents() async {
    final extent = WorldPlaceContextPolicy.boundsAround(
      latitude: widget.place.latitude,
      longitude: widget.place.longitude,
      radiusMeters: 700,
    );
    if (extent == null) {
      _eventsFailed = true;
      return;
    }

    try {
      final uniqueEvents = <String, Map<String, dynamic>>{};
      var loadedAnyEventLayer = false;
      try {
        final clanEvents = await widget.socialRepository.listClanMapEvents(
          south: extent.south,
          west: extent.west,
          north: extent.north,
          east: extent.east,
        );
        loadedAnyEventLayer = true;
        for (final event in clanEvents) {
          final eventId = int.tryParse('${event['event_id'] ?? ''}') ?? 0;
          if (eventId > 0) {
            uniqueEvents['clan:$eventId'] = <String, dynamic>{
              ...event,
              'event_source': 'clan',
            };
          }
        }
      } catch (_) {}
      final worldEventsRepository = widget.worldEventsRepository;
      if (worldEventsRepository != null) {
        try {
          final worldEvents = await worldEventsRepository.listMapWorldEvents(
            south: extent.south,
            west: extent.west,
            north: extent.north,
            east: extent.east,
          );
          loadedAnyEventLayer = true;
          for (final event in worldEvents) {
            final eventId = int.tryParse('${event['event_id'] ?? event['id'] ?? ''}') ?? 0;
            if (eventId > 0) {
              uniqueEvents['world:$eventId'] = <String, dynamic>{
                ...event,
                'event_id': eventId,
                'event_source': 'world',
              };
            }
          }
        } catch (_) {}
      }
      if (!loadedAnyEventLayer) {
        _eventsFailed = true;
        return;
      }

      _nearbyEvents = WorldPlaceContextPolicy.nearest<Map<String, dynamic>>(
        points: uniqueEvents.values.map(
          (event) => WorldPlaceContextPoint<Map<String, dynamic>>(
            value: event,
            latitude:
                double.tryParse('${event['latitude'] ?? ''}') ?? double.nan,
            longitude:
                double.tryParse('${event['longitude'] ?? ''}') ?? double.nan,
          ),
        ),
        latitude: widget.place.latitude,
        longitude: widget.place.longitude,
        radiusMeters: 700,
        limit: 3,
      );
    } catch (_) {
      _eventsFailed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledLayer = (widget.showMemories &&
            widget.memoryMapRepository != null) ||
        widget.showCommunityEvents;
    final title = widget.place.name.trim().isNotEmpty
        ? widget.place.name.trim()
        : 'Mekân keşfi';
    final subtitle = <String>[
      if (widget.place.category.trim().isNotEmpty)
        widget.place.category.trim(),
      widget.place.displayName,
    ].join(' · ');

    return _WorldMapDetailSheet(
      accent: BenTokens.cyan,
      icon: Icons.place_rounded,
      eyebrow: 'BEN WORLD / MEKÂN KEŞFİ',
      title: title,
      subtitle: subtitle,
      children: [
        if (widget.worldEventsRepository != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              onPressed: _openWorldEventProposal,
              style: OutlinedButton.styleFrom(
                foregroundColor: BenTokens.cyan,
                side: BorderSide(color: BenTokens.cyan.withValues(alpha: .35)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              ),
              icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
              label: const Text(
                'Bu mekânda etkinlik öner',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Column(
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: BenTokens.cyan,
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Bu konumun çevresindeki içerikler aranıyor…',
                    style: TextStyle(color: Colors.white60, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        if (!_loading && _nearbyMemories.isNotEmpty) ...[
          _WorldPlaceContextHeading(
            icon: Icons.auto_awesome_mosaic_rounded,
            title: 'YAKINDAKİ ANILAR',
            count: _nearbyMemories.length,
            accent: BenTokens.cyan,
          ),
          ..._nearbyMemories.map(
            (memory) => _WorldPlaceMemoryContextRow(
              memory: memory,
              onTap: () => widget.onMemorySelected(memory),
            ),
          ),
        ],
        if (!_loading && _nearbyEvents.isNotEmpty) ...[
          _WorldPlaceContextHeading(
            icon: Icons.event_available_rounded,
            title: 'YAKINDAKİ ETKİNLİKLER',
            count: _nearbyEvents.length,
            accent: BenTokens.cyan,
          ),
          ..._nearbyEvents.map(
            (event) => _WorldPlaceEventContextRow(
              event: event,
              onTap: () => widget.onEventSelected(event),
            ),
          ),
        ],
        if (!_loading && ( _memoryFailed || _eventsFailed))
          const _WorldDetailDisclosure(
            text: 'Bazı içerikler şu anda yüklenemedi. Haritayı kullanmaya devam edebilirsin.',
          ),
        if (!_loading && hasEnabledLayer &&
            _nearbyMemories.isEmpty &&
            _nearbyEvents.isEmpty &&
            !_memoryFailed &&
            !_eventsFailed)
          const _WorldDetailDisclosure(
            text: 'Bu konumun yakınında şu anda haritada gösterilebilen bir anı veya etkinlik bulunamadı.',
          ),
        if (!_loading && !hasEnabledLayer)
          const _WorldDetailDisclosure(
            text: 'Yakındaki anıları veya etkinlikleri görmek için ilgili harita katmanını aç.',
          ),
        const _WorldDetailDisclosure(
          text: 'Yakın içerikler, bu noktanın çevresindeki sunucu tarafından izin verilen kayıtlarla sınırlıdır.',
        ),
      ],
    );
  }
}

class _WorldEventDetailSheet extends StatefulWidget {
  const _WorldEventDetailSheet({
    required this.event,
    required this.repository,
    required this.trustRepository,
    required this.onExploreMemories,
    required this.onEdited,
  });

  final Map<String, dynamic> event;
  final WorldMapEventsRepositoryContract repository;
  final TrustRepositoryContract trustRepository;
  final VoidCallback onEdited;
  final void Function(double latitude, double longitude, String placeName)
      onExploreMemories;

  @override
  State<_WorldEventDetailSheet> createState() => _WorldEventDetailSheetState();
}

class _WorldEventDetailSheetState extends State<_WorldEventDetailSheet> {
  late String? _viewerStatus;
  late int _goingCount;
  late int _interestedCount;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final status = widget.event['viewer_status']?.toString();
    _viewerStatus = status == 'going' || status == 'interested' ? status : null;
    _goingCount = int.tryParse(widget.event['going_count']?.toString() ?? '') ?? 0;
    _interestedCount =
        int.tryParse(widget.event['interested_count']?.toString() ?? '') ?? 0;
  }

  Future<void> _setRsvp(String status) async {
    if (_saving) return;
    final rawId = widget.event['event_id'] ?? widget.event['id'];
    final id = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (id <= 0) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    final previous = _viewerStatus;
    try {
      final saved = await widget.repository.updateWorldEventRsvp(
        eventId: id,
        status: status,
      );
      if (!mounted) return;
      final next = saved == 'going' || saved == 'interested' ? saved : null;
      setState(() {
        if (previous == 'going' && _goingCount > 0) _goingCount--;
        if (previous == 'interested' && _interestedCount > 0) {
          _interestedCount--;
        }
        if (next == 'going') _goingCount++;
        if (next == 'interested') _interestedCount++;
        _viewerStatus = next;
        _saving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Katılım durumu şu anda güncellenemedi. Yeniden deneyebilirsin.';
      });
    }
  }



  Future<void> _reportEvent() async {
    final rawId = widget.event['event_id'] ?? widget.event['id'];
    final eventId = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (eventId <= 0) return;
    await TrustSafetyActions.report(
      context,
      targetType: 'world_event',
      targetId: eventId,
      repository: widget.trustRepository,
    );
  }

  Future<void> _openEdit() async {
    final rawId = widget.event['event_id'] ?? widget.event['id'];
    final eventId = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (eventId <= 0 || _saving) return;
    final updated = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _WorldEventEditSheet(
        event: widget.event,
        repository: widget.repository,
      ),
    );
    if (updated == true && mounted) {
      Navigator.of(context).pop();
      widget.onEdited();
    }
  }

  void _openChat() {
    final rawId = widget.event['event_id'] ?? widget.event['id'];
    final eventId = int.tryParse(rawId?.toString() ?? '') ?? 0;
    final userId = AuthService.currentUser?.id ?? 0;
    if (eventId <= 0 || userId <= 0) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => WorldEventChatSheet(
        eventId: eventId,
        eventTitle: widget.event['title']?.toString() ?? 'BEN World etkinliği',
        currentUserId: userId,
        repository: widget.repository,
        trustRepository: widget.trustRepository,
      ),
    );
  }

  String _categoryLabel(String category) => switch (category) {
        'concert' => 'Konser',
        'festival' => 'Festival',
        'meetup' => 'Buluşma',
        'exhibition' => 'Sergi',
        'sports' => 'Spor',
        'walking' => 'Yürüyüş',
        'workshop' => 'Atölye',
        'community' => 'Topluluk',
        _ => 'Etkinlik',
      };

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final title = event['title']?.toString().trim() ?? '';
    final description = event['description']?.toString().trim() ?? '';
    final location = event['location_name']?.toString().trim() ?? '';
    final category = event['category']?.toString() ?? 'other';
    final startsAt = _parseClanEventDate(event['starts_at']);
    final endsAt = _parseClanEventDate(event['ends_at']);
    final rawCapacity = event['capacity'];
    final capacity = rawCapacity == null
        ? null
        : int.tryParse(rawCapacity.toString());
    final latitude = double.tryParse(event['latitude']?.toString() ?? '');
    final longitude = double.tryParse(event['longitude']?.toString() ?? '');
    final placeName = location.isEmpty ? 'Etkinlik noktası' : location;
    final organizer = event['organizer_username']?.toString().trim() ?? '';
    final currentUserId = AuthService.currentUser?.id ?? 0;
    final organizerId =
        int.tryParse(event['organizer_id']?.toString() ?? '') ?? 0;
    final isOrganizer = currentUserId > 0 && currentUserId == organizerId;
    final isActive = (event['status']?.toString() ?? 'active') == 'active';
    final canRsvp = isActive && !isOrganizer && currentUserId > 0;
    final canChat =
        isActive && (isOrganizer || _viewerStatus == 'going') && currentUserId > 0;

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .82,
        ),
        decoration: const BoxDecoration(
          color: BenTokens.night,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: Color(0x5538D9D0))),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: BenTokens.cyan.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(
                      Icons.event_available_rounded,
                      color: BenTokens.cyan,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'BEN WORLD / AÇIK ETKİNLİK',
                          style: TextStyle(
                            color: BenTokens.cyan,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .7,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _categoryLabel(category),
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Text(
                title.isEmpty ? 'BEN World etkinliği' : title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                ),
              ),
              if (organizer.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  'Düzenleyen @$organizer',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (description.isNotEmpty) ...[
                const SizedBox(height: 13),
                Text(
                  description,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 13),
              _WorldMapDetailLine(
                icon: Icons.place_outlined,
                label: location.isEmpty ? 'Konum belirtilmemiş' : location,
                accent: BenTokens.cyan,
              ),
              _WorldMapDetailLine(
                icon: Icons.calendar_month_outlined,
                label: startsAt == null
                    ? 'Başlangıç tarihi belirtilmemiş'
                    : _formatClanEventDate(startsAt),
                accent: BenTokens.cyan,
              ),
              if (endsAt != null)
                _WorldMapDetailLine(
                  icon: Icons.schedule_rounded,
                  label: 'Bitiş · ' + _formatClanEventDate(endsAt),
                  accent: BenTokens.cyan,
                ),
              _WorldMapDetailLine(
                icon: Icons.people_alt_outlined,
                label: capacity == null
                    ? '$_goingCount katılımcı'
                    : '$_goingCount / $capacity katılımcı',
                accent: BenTokens.cyan,
              ),
              if (_interestedCount > 0)
                _WorldMapDetailLine(
                  icon: Icons.bookmark_border_rounded,
                  label: '$_interestedCount kişi ilgileniyor',
                  accent: BenTokens.cyan,
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: BenTokens.danger,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],


              if (!isOrganizer && currentUserId > 0) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _reportEvent,
                    icon: const Icon(Icons.flag_outlined, size: 15),
                    label: const Text(
                      'Etkinliği şikâyet et',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                    style: TextButton.styleFrom(foregroundColor: BenTokens.muted),
                  ),
                ),
              ],
              if (isOrganizer &&
                  (event['status'] == 'pending' || event['status'] == 'active') &&
                  startsAt != null &&
                  startsAt.isAfter(DateTime.now())) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _openEdit,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text(
                      'Etkinliği düzenle',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: BenTokens.cyan,
                      side: BorderSide(color: BenTokens.cyan.withValues(alpha: .42)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ],
              if (canRsvp) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving
                            ? null
                            : () => _setRsvp(
                                  _viewerStatus == 'going' ? 'cancel' : 'going',
                                ),
                        style: FilledButton.styleFrom(
                          backgroundColor: BenTokens.cyan,
                          foregroundColor: BenTokens.night,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: BenTokens.night,
                                ),
                              )
                            : Text(
                                _viewerStatus == 'going'
                                    ? 'Katılımı iptal et'
                                    : 'Katılıyorum',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _setRsvp(
                                  _viewerStatus == 'interested'
                                      ? 'cancel'
                                      : 'interested',
                                ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: BenTokens.cyan,
                          side: BorderSide(
                            color: BenTokens.cyan.withValues(alpha: .42),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: Text(
                          _viewerStatus == 'interested'
                              ? 'İlgini kaldır'
                              : 'İlgileniyorum',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (!isActive) ...[
                const SizedBox(height: 10),
                Text(
                  'Etkinlik durumu: ${event['status']?.toString() ?? 'aktif değil'}',
                  style: const TextStyle(
                    color: BenTokens.gold,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              if (canChat) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openChat,
                    icon: const Icon(Icons.forum_outlined, size: 15),
                    label: const Text(
                      'Etkinlik sohbetine katıl',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: BenTokens.cyan,
                      side: BorderSide(
                        color: BenTokens.cyan.withValues(alpha: .42),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: latitude == null || longitude == null
                      ? null
                      : () => widget.onExploreMemories(
                            latitude,
                            longitude,
                            placeName,
                          ),
                  icon: const Icon(
                    Icons.auto_awesome_mosaic_outlined,
                    size: 15,
                  ),
                  label: const Text(
                    'Bu konumun yakınındaki anıları keşfet',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: BenTokens.cyan,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _WorldEventEditSheet extends StatefulWidget {
  const _WorldEventEditSheet({
    required this.event,
    required this.repository,
  });

  final Map<String, dynamic> event;
  final WorldMapEventsRepositoryContract repository;

  @override
  State<_WorldEventEditSheet> createState() => _WorldEventEditSheetState();
}

class _WorldEventEditSheetState extends State<_WorldEventEditSheet> {
  static const _categories = <String, String>{
    'concert': 'Konser',
    'festival': 'Festival',
    'meetup': 'Buluşma',
    'exhibition': 'Sergi',
    'sports': 'Spor',
    'walking': 'Yürüyüş',
    'workshop': 'Atölye',
    'community': 'Topluluk',
    'other': 'Diğer',
  };

  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _capacityController;
  late DateTime _startsAt;
  late DateTime _endsAt;
  late String _category;
  bool _saving = false;
  String? _error;

  DateTime _readUtcDate(Object? value) {
    final raw = value?.toString().trim() ?? '';
    final normalized = raw.replaceFirst(' ', 'T');
    final hasZone = normalized.endsWith('Z') ||
        RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(normalized);
    final parsed = DateTime.tryParse(hasZone ? normalized : normalized + 'Z');
    return parsed?.toLocal() ?? DateTime.now().add(const Duration(days: 1));
  }

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.event['title']?.toString() ?? '',
    );
    _descriptionController = TextEditingController(
      text: widget.event['description']?.toString() ?? '',
    );
    _capacityController = TextEditingController(
      text: widget.event['capacity']?.toString() ?? '',
    );
    _startsAt = _readUtcDate(widget.event['starts_at']);
    _endsAt = _readUtcDate(widget.event['ends_at']);
    final category = widget.event['category']?.toString() ?? 'other';
    _category = _categories.containsKey(category) ? category : 'other';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime(DateTime current, {required bool isStart}) async {
    final now = DateTime.now();
    final latest = now.add(Duration(days: isStart ? 365 : 372));
    final initial = current.isBefore(now)
        ? now
        : (current.isAfter(latest) ? latest : current);
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: latest,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: BenTokens.cyan,
            surface: BenTokens.panel,
          ),
        ),
        child: child!,
      ),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: BenTokens.cyan,
            surface: BenTokens.panel,
          ),
        ),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    final picked = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (isStart) {
        _startsAt = picked;
      } else {
        _endsAt = picked;
      }
    });
  }

  String _formatDateTime(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return day + '.' + month + '.' + value.year.toString() + ' · ' + hour + ':' + minute;
  }

  Future<void> _submit() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    final rawCapacity = _capacityController.text.trim();
    final capacity = rawCapacity.isEmpty ? null : int.tryParse(rawCapacity);
    final latitude = double.tryParse(widget.event['latitude']?.toString() ?? '');
    final longitude = double.tryParse(widget.event['longitude']?.toString() ?? '');
    final rawId = widget.event['event_id'] ?? widget.event['id'];
    final eventId = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (eventId <= 0 ||
        latitude == null ||
        longitude == null ||
        title.runes.length < 3 ||
        title.runes.length > 90 ||
        description.runes.length > 2000 ||
        !_startsAt.isAfter(DateTime.now()) ||
        !_endsAt.isAfter(_startsAt) ||
        _endsAt.difference(_startsAt) > const Duration(days: 7) ||
        (rawCapacity.isNotEmpty &&
            (capacity == null || capacity < 2 || capacity > 100000))) {
      setState(() {
        _error = 'Bilgileri kontrol et. Başlangıç gelecekte olmalı ve bitiş 7 günü aşmamalı.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.editWorldEvent(
        eventId: eventId,
        title: title,
        description: description,
        category: _category,
        locationName: widget.event['location_name']?.toString() ?? '',
        latitude: latitude,
        longitude: longitude,
        startsAt: _startsAt,
        endsAt: _endsAt,
        capacity: capacity,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Değişiklik kaydedilemedi. Bilgileri ve bağlantını kontrol edip tekrar dene.';
      });
    }
  }

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
        filled: true,
        fillColor: BenTokens.panel,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: BenTokens.cyan.withValues(alpha: .16)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: BenTokens.cyan.withValues(alpha: .16)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final location = widget.event['location_name']?.toString() ?? 'Etkinlik konumu';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .92,
          ),
          decoration: const BoxDecoration(
            color: BenTokens.night,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x5538D9D0))),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                const Text(
                  'ETKİNLİĞİ DÜZENLE',
                  style: TextStyle(
                    color: BenTokens.cyan,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .7,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Değişiklikler yeniden moderasyon incelemesine gönderilir.',
                  style: TextStyle(color: Colors.white60, fontSize: 10, height: 1.4),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _titleController,
                  maxLength: 90,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: _decoration('Etkinlik adı'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _descriptionController,
                  maxLength: 2000,
                  minLines: 2,
                  maxLines: 5,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: _decoration('Açıklama'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  dropdownColor: BenTokens.panel,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: _decoration('Kategori'),
                  items: _categories.entries
                      .map((entry) => DropdownMenuItem<String>(
                            value: entry.key,
                            child: Text(entry.value),
                          ))
                      .toList(growable: false),
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) setState(() => _category = value);
                        },
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BenTokens.panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: BenTokens.cyan.withValues(alpha: .16)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.place_outlined, color: BenTokens.cyan, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          location,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                      const Text(
                        'Pin korunur',
                        style: TextStyle(color: BenTokens.cyan, fontSize: 9, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _pickDateTime(_startsAt, isStart: true),
                  icon: const Icon(Icons.event_outlined, size: 16),
                  label: Text('Başlangıç · ' + _formatDateTime(_startsAt)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: BenTokens.cyan,
                    side: BorderSide(color: BenTokens.cyan.withValues(alpha: .35)),
                  ),
                ),
                const SizedBox(height: 7),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _pickDateTime(_endsAt, isStart: false),
                  icon: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text('Bitiş · ' + _formatDateTime(_endsAt)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: BenTokens.cyan,
                    side: BorderSide(color: BenTokens.cyan.withValues(alpha: .35)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _capacityController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: _decoration('Katılımcı sınırı (boş bırakılabilir)'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: BenTokens.danger, fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: BenTokens.night,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 15),
                    label: const Text(
                      'Değişiklikleri incelemeye gönder',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: BenTokens.cyan,
                      foregroundColor: BenTokens.night,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorldEventCreateSheet extends StatefulWidget {
  const _WorldEventCreateSheet({
    required this.place,
    required this.repository,
    required this.onCreated,
  });

  final WorldPlace place;
  final WorldMapEventsRepositoryContract repository;
  final VoidCallback onCreated;

  @override
  State<_WorldEventCreateSheet> createState() => _WorldEventCreateSheetState();
}

class _WorldEventCreateSheetState extends State<_WorldEventCreateSheet> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _capacityController = TextEditingController();
  late DateTime _startsAt;
  String _category = 'meetup';
  int _durationHours = 2;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _startsAt = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 18);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: BenTokens.cyan,
            surface: BenTokens.panel,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startsAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _startsAt.hour,
        _startsAt.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startsAt),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: BenTokens.cyan,
            surface: BenTokens.panel,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startsAt = DateTime(
        _startsAt.year,
        _startsAt.month,
        _startsAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    final placeName = widget.place.name.trim();
    final rawCapacity = _capacityController.text.trim();
    final capacity = rawCapacity.isEmpty ? null : int.tryParse(rawCapacity);
    if (title.runes.length < 3 ||
        title.runes.length > 90 ||
        description.runes.length > 2000 ||
        (rawCapacity.isNotEmpty &&
            (capacity == null || capacity < 2 || capacity > 100000))) {
      setState(() {
        _error = 'Etkinlik adı, açıklama veya katılımcı sınırı geçersiz.';
      });
      return;
    }

    final endsAt = _startsAt.add(Duration(hours: _durationHours));
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.createWorldEvent(
        title: title,
        description: description,
        category: _category,
        locationName: placeName,
        latitude: widget.place.latitude,
        longitude: widget.place.longitude,
        startsAt: _startsAt,
        endsAt: endsAt,
        capacity: capacity,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onCreated();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'Etkinlik önerisi gönderilemedi. Bilgileri ve bağlantını kontrol edip tekrar dene.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final endAt = _startsAt.add(Duration(hours: _durationHours));
    final location = widget.place.name.trim();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .88,
          ),
          decoration: const BoxDecoration(
            color: BenTokens.night,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x5538D9D0))),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                const Text(
                  'BEN WORLD / ETKİNLİK ÖNER',
                  style: TextStyle(
                    color: BenTokens.cyan,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .7,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Bu konumda ne oluyor?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Önerin kontrol edildikten sonra BEN WORLD haritasında yayınlanır.',
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 10,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _titleController,
                  maxLength: 90,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Etkinlik adı',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 11),
                    filled: true,
                    fillColor: BenTokens.panel2,
                    counterStyle: TextStyle(color: Colors.white38, fontSize: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(13)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _descriptionController,
                  maxLength: 2000,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Açıklama (isteğe bağlı)',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 11),
                    filled: true,
                    fillColor: BenTokens.panel2,
                    counterStyle: TextStyle(color: Colors.white38, fontSize: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(13)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _category,
                  dropdownColor: BenTokens.panel,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Kategori',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 11),
                    filled: true,
                    fillColor: BenTokens.panel2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(13)),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'concert', child: Text('Konser')),
                    DropdownMenuItem(value: 'festival', child: Text('Festival')),
                    DropdownMenuItem(value: 'meetup', child: Text('Buluşma')),
                    DropdownMenuItem(value: 'exhibition', child: Text('Sergi')),
                    DropdownMenuItem(value: 'sports', child: Text('Spor')),
                    DropdownMenuItem(value: 'walking', child: Text('Yürüyüş')),
                    DropdownMenuItem(value: 'workshop', child: Text('Atölye')),
                    DropdownMenuItem(value: 'community', child: Text('Topluluk')),
                    DropdownMenuItem(value: 'other', child: Text('Diğer')),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) setState(() => _category = value);
                        },
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: BenTokens.panel2,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.calendar_month_rounded,
                          color: BenTokens.cyan,
                          size: 19,
                        ),
                        title: const Text(
                          'Başlangıç tarihi',
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        subtitle: Text(
                          _formatClanEventDate(_startsAt),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.edit_calendar_rounded,
                          color: BenTokens.cyan,
                          size: 17,
                        ),
                        onTap: _saving ? null : _pickDate,
                      ),
                      const Divider(height: 1, color: Colors.white12),
                      ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.schedule_rounded,
                          color: BenTokens.cyan,
                          size: 19,
                        ),
                        title: const Text(
                          'Başlangıç saati',
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        subtitle: Text(
                          _startsAt.hour.toString().padLeft(2, '0') +
                              ':' +
                              _startsAt.minute.toString().padLeft(2, '0'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.access_time_rounded,
                          color: BenTokens.cyan,
                          size: 17,
                        ),
                        onTap: _saving ? null : _pickTime,
                      ),
                      const Divider(height: 1, color: Colors.white12),
                      ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.timelapse_rounded,
                          color: BenTokens.cyan,
                          size: 19,
                        ),
                        title: const Text(
                          'Etkinlik süresi',
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        trailing: DropdownButton<int>(
                          value: _durationHours,
                          dropdownColor: BenTokens.panel,
                          underline: const SizedBox.shrink(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                          items: const [1, 2, 3, 4, 6, 8, 12, 24, 48, 72, 168]
                              .map((hours) => DropdownMenuItem(
                                    value: hours,
                                    child: Text(
                                      hours < 24
                                          ? hours.toString() + ' saat'
                                          : (hours ~/ 24).toString() + ' gün',
                                    ),
                                  ))
                              .toList(growable: false),
                          onChanged: _saving
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _durationHours = value);
                                  }
                                },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Bitiş: ' + _formatClanEventDate(endAt),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _capacityController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Katılımcı sınırı (isteğe bağlı)',
                    hintText: 'Boş bırakılırsa sınırsız',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 11),
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 10),
                    filled: true,
                    fillColor: BenTokens.panel2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(13)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.place_rounded,
                      color: BenTokens.cyan,
                      size: 16,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        location.isEmpty ? widget.place.displayName : location,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: BenTokens.danger,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 15),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: BenTokens.night,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 15),
                    label: Text(
                      _saving ? 'Gönderiliyor…' : 'İncelemeye gönder',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: BenTokens.cyan,
                      foregroundColor: BenTokens.night,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorldDetailDisclosure extends StatelessWidget {
  const _WorldDetailDisclosure({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .035),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: .07)),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 9,
            height: 1.35,
          ),
        ),
      );
}

class _WorldMapLayerSheet extends StatefulWidget {
  const _WorldMapLayerSheet({
    required this.showMemories,
    required this.showSponsored,
    required this.showCommunityEvents,
    required this.showFeaturedPlaces,
    required this.onMemoriesChanged,
    required this.onSponsoredChanged,
    required this.onCommunityEventsChanged,
    required this.onFeaturedPlacesChanged,
  });

  final bool showMemories;
  final bool showSponsored;
  final bool showCommunityEvents;
  final bool showFeaturedPlaces;
  final ValueChanged<bool> onMemoriesChanged;
  final ValueChanged<bool> onSponsoredChanged;
  final ValueChanged<bool> onCommunityEventsChanged;
  final ValueChanged<bool> onFeaturedPlacesChanged;

  @override
  State<_WorldMapLayerSheet> createState() => _WorldMapLayerSheetState();
}

class _WorldMapLayerSheetState extends State<_WorldMapLayerSheet> {
  late bool _showMemories;
  late bool _showSponsored;
  late bool _showCommunityEvents;
  late bool _showFeaturedPlaces;

  @override
  void initState() {
    super.initState();
    _showMemories = widget.showMemories;
    _showSponsored = widget.showSponsored;
    _showCommunityEvents = widget.showCommunityEvents;
    _showFeaturedPlaces = widget.showFeaturedPlaces;
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          decoration: BoxDecoration(
            color: const Color(0xF20A171D),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .24),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 28,
                offset: Offset(0, -8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: BenTokens.cyan.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.layers_rounded,
                      color: BenTokens.cyan,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HARİTA KATMANLARI',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .6,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Haritada görmek istediğin içerikleri seç.',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _WorldMapLayerSwitch(
                icon: Icons.auto_awesome_mosaic_rounded,
                color: BenTokens.cyan,
                title: 'Anılar ve kümeler',
                subtitle: 'Story, Kalıcı Anı ve yoğunluk alanları',
                value: _showMemories,
                onChanged: (value) {
                  setState(() => _showMemories = value);
                  widget.onMemoriesChanged(value);
                },
              ),
              const Divider(color: Color(0x1FFFFFFF), height: 1),
              _WorldMapLayerSwitch(
                icon: Icons.storefront_rounded,
                color: BenTokens.gold,
                title: 'Sponsorlu işletmeler',
                subtitle: 'Sponsorlu harita reklam kampanyaları',
                value: _showSponsored,
                onChanged: (value) {
                  setState(() => _showSponsored = value);
                  widget.onSponsoredChanged(value);
                },
              ),
              const Divider(color: Color(0x1FFFFFFF), height: 1),
              _WorldMapLayerSwitch(
                icon: Icons.add_location_alt_rounded,
                color: BenTokens.gold,
                title: 'BEN World mekânları',
                subtitle: 'Yönetimden eklenen özel keşif ve kamusal noktalar',
                value: _showFeaturedPlaces,
                onChanged: (value) {
                  setState(() => _showFeaturedPlaces = value);
                  widget.onFeaturedPlacesChanged(value);
                },
              ),
              const Divider(color: Color(0x1FFFFFFF), height: 1),
              _WorldMapLayerSwitch(
                icon: Icons.event_available_rounded,
                color: BenTokens.cyanBright,
                title: 'Topluluk etkinlikleri',
                subtitle: 'Klan buluşmaları ve herkese açık BEN WORLD etkinlikleri',
                value: _showCommunityEvents,
                onChanged: (value) {
                  setState(() => _showCommunityEvents = value);
                  widget.onCommunityEventsChanged(value);
                },
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      );
}

class _WorldMapLayerSwitch extends StatelessWidget {
  const _WorldMapLayerSwitch({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
        value: value,
        onChanged: onChanged,
        contentPadding: EdgeInsets.zero,
        dense: true,
        activeTrackColor: BenTokens.cyan.withValues(alpha: .72),
        inactiveTrackColor: Colors.white.withValues(alpha: .16),
        secondary: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

class _GlassButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  const _GlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: active
                ? const Color(0xEE123239)
                : const Color(0xEE081117),
            shape: const CircleBorder(),
            elevation: active ? 10 : 7,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active
                        ? BenTokens.cyan.withValues(alpha: .72)
                        : Colors.white.withValues(alpha: .13),
                    width: active ? 1.2 : .8,
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: BenTokens.cyan.withValues(alpha: .16),
                            blurRadius: 12,
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  icon,
                  color: active ? BenTokens.cyanBright : BenTokens.cyan,
                  size: 22,
                ),
              ),
            ),
          ),
        ),
      );
}

class _WalkPad extends StatelessWidget {
  final VoidCallback onForward;
  final VoidCallback onBack;
  final VoidCallback onLeft;
  final VoidCallback onRight;

  const _WalkPad({required this.onForward, required this.onBack, required this.onLeft, required this.onRight});

  @override
  Widget build(BuildContext context) => Container(
        width: 132,
        height: 132,
        decoration: BoxDecoration(
          color: const Color(0xCC0E211E),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: .12)),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 20, offset: Offset(0, 8))],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _WalkButton(icon: Icons.keyboard_arrow_up_rounded, onTap: onForward, top: 5, left: 42),
            _WalkButton(icon: Icons.keyboard_arrow_down_rounded, onTap: onBack, bottom: 5, left: 42),
            _WalkButton(icon: Icons.keyboard_arrow_left_rounded, onTap: onLeft, left: 5, top: 42),
            _WalkButton(icon: Icons.keyboard_arrow_right_rounded, onTap: onRight, right: 5, top: 42),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(shape: BoxShape.circle, color: BenTokens.cyan.withValues(alpha: .14), border: Border.all(color: BenTokens.cyan.withValues(alpha: .30))),
              child: const Icon(Icons.person_pin_circle_rounded, color: BenTokens.cyan, size: 20),
            ),
          ],
        ),
      );
}

class _WalkButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double? top, left, right, bottom;
  const _WalkButton({required this.icon, required this.onTap, this.top, this.left, this.right, this.bottom});

  @override
  Widget build(BuildContext context) => Positioned(
        top: top,
        left: left,
        right: right,
        bottom: bottom,
        child: Material(
          color: const Color(0xEE12232A),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 42, height: 42, child: Icon(icon, color: Colors.white, size: 25)),
          ),
        ),
      );
}

class _NearbyMemoriesShelf extends StatelessWidget {
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final int count;
  final bool openingAll;
  final String? placeName;
  final VoidCallback onOpenAll;
  final ValueChanged<Memory> onSelect;

  const _NearbyMemoriesShelf({
    super.key,
    required this.memories,
    required this.mediaRepository,
    required this.count,
    required this.openingAll,
    this.placeName,
    required this.onOpenAll,
    required this.onSelect,
  });

  Widget _thumbnail(Memory memory) {
    Widget content;
    if (memory.photo != null) {
      content = Image.file(
        memory.photo!,
        width: 70,
        height: 72,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(memory),
      );
    } else {
      final mediaUrl = memory.mediaUrl?.trim() ?? '';
      if (memory.type == MemoryType.photo && mediaUrl.isNotEmpty) {
        final protected = mediaRepository.resolveProtectedMedia(mediaUrl);
        content = Image.network(
          protected.uri.toString(),
          headers: protected.headers,
          width: 70,
          height: 72,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _placeholder(memory),
        );
      } else {
        content = _placeholder(memory);
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: SizedBox(width: 70, height: 72, child: content),
    );
  }

  Widget _placeholder(Memory memory) {
    final icon = switch (memory.type) {
      MemoryType.photo => Icons.photo_rounded,
      MemoryType.video => Icons.play_circle_fill_rounded,
      MemoryType.text => Icons.article_rounded,
      MemoryType.music => Icons.music_note_rounded,
      MemoryType.location => Icons.place_rounded,
    };
    return Container(
      width: 70,
      height: 72,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            BenTokens.cyan.withValues(alpha: .20),
            BenTokens.panel2,
          ],
        ),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
      ),
      child: Icon(icon, color: BenTokens.cyanBright, size: 29),
    );
  }

  @override
  Widget build(BuildContext context) {
    final area = placeName?.trim();

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xF2122730),
              Color(0xF208151C),
              Color(0xF2050B10),
            ],
          ),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(
            color: BenTokens.cyan.withValues(alpha: .34),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .38),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: BenTokens.cyan.withValues(alpha: .08),
              blurRadius: 20,
              spreadRadius: 1,
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: BenTokens.cyan.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: BenTokens.cyan.withValues(alpha: .30),
                    ),
                  ),
                  child: const Icon(
                    Icons.explore_rounded,
                    color: BenTokens.cyanBright,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        area?.isNotEmpty == true
                            ? area!
                            : 'Bu bölgede keşfet',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        area?.isNotEmpty == true
                            ? 'Bu konumda paylaşılan anılar'
                            : 'Yakın çevrenden paylaşımlar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .63),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: BenTokens.cyan.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: BenTokens.cyan.withValues(alpha: .28),
                    ),
                  ),
                  child: Text(
                    '$count anı',
                    style: const TextStyle(
                      color: BenTokens.cyanBright,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                TextButton(
                  onPressed: openingAll ? null : onOpenAll,
                  style: TextButton.styleFrom(
                    foregroundColor: BenTokens.cyanBright,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  child: openingAll
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: BenTokens.cyan,
                          ),
                        )
                      : const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Tümünü gör'),
                            SizedBox(width: 3),
                            Icon(Icons.arrow_forward_rounded, size: 13),
                          ],
                        ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            SizedBox(
              height: 88,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: memories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 9),
                itemBuilder: (context, index) {
                  final memory = memories[index];
                  final title = memory.title?.trim().isNotEmpty == true
                      ? memory.title!.trim()
                      : memory.hasText
                          ? memory.text!.trim()
                          : 'BEN Anısı';
                  final owner =
                      memory.ownerUsername?.trim().isNotEmpty == true
                          ? '@${memory.ownerUsername!.trim()}'
                          : 'Yakınlarda paylaşıldı';

                  return Material(
                    color: BenTokens.panel2,
                    borderRadius: BorderRadius.circular(17),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(17),
                      onTap: () => onSelect(memory),
                      child: Container(
                        width: 226,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(
                            color: BenTokens.cyan.withValues(alpha: .22),
                          ),
                        ),
                        child: Row(
                          children: [
                            _thumbnail(memory),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      height: 1.12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (memory.isStory
                                                  ? BenTokens.cyan
                                                  : BenTokens.gold)
                                              .withValues(alpha: .13),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          memory.isStory ? 'STORY' : 'KALICI',
                                          style: TextStyle(
                                            color: memory.isStory
                                                ? BenTokens.cyanBright
                                                : BenTokens.goldBright,
                                            fontSize: 7,
                                            letterSpacing: .35,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          owner,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: .62,
                                            ),
                                            fontSize: 9,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  const Row(
                                    children: [
                                      Text(
                                        'Anıyı aç',
                                        style: TextStyle(
                                          color: BenTokens.cyanBright,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      SizedBox(width: 3),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        color: BenTokens.cyanBright,
                                        size: 11,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorldHint extends StatelessWidget {
  final VoidCallback onTap;
  final VoidCallback? onExploreAll;
  final int count;
  const _WorldHint({
    super.key,
    required this.onTap,
    required this.count,
    this.onExploreAll,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xE6091117),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: count > 0 && onExploreAll != null
              ? () => onExploreAll!()
              : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: BenTokens.cyan.withValues(alpha: .12), border: Border.all(color: BenTokens.cyan.withValues(alpha: .32))),
                  child: const Icon(Icons.explore_rounded, color: BenTokens.cyan),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count > 0 ? 'Bu bölgede $count anı var' : 'Bu bölgede henüz anı yok',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        count > 0 ? 'Bölgedeki anıların tamamını keşfet' : 'En yakın anıyı keşfet',
                        style: TextStyle(color: Colors.white.withValues(alpha: .60), fontSize: 10.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                    ],
                  ),
                ),
                if (count > 0)
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: BenTokens.cyan,
                  )
                else
                  const Icon(Icons.auto_awesome_rounded, color: BenTokens.cyan),
              ],
            ),
          ),
        ),
      );
}

class _Memory3DCard extends StatelessWidget {
  final MediaRepositoryContract mediaRepository;
  final Memory memory;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  const _Memory3DCard({
    super.key,
    required this.mediaRepository,
    required this.memory,
    required this.onOpen,
    required this.onClose,
  });

  String get _kindLabel {
    switch (memory.type) {
      case MemoryType.photo:
        return 'FOTOĞRAF';
      case MemoryType.video:
        return 'VİDEO';
      case MemoryType.text:
        return 'YAZI';
      case MemoryType.music:
        return 'MÜZİK';
      case MemoryType.location:
        return 'KONUM';
    }
  }

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xF20A1218),
        borderRadius: BorderRadius.circular(25),
        elevation: 18,
        child: Stack(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(25),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 42, 12),
                child: Row(
                  children: [
                    _MemoryThumb(memory: memory, mediaRepository: mediaRepository),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .13), borderRadius: BorderRadius.circular(7), border: Border.all(color: BenTokens.cyan.withValues(alpha: .16))),
                                child: Text(_kindLabel, style: const TextStyle(color: BenTokens.cyan, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .5)),
                              ),
                              const SizedBox(width: 6),
                              const Spacer(),
                              const Icon(Icons.open_in_full_rounded, color: BenTokens.cyan, size: 17),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(memory.title ?? 'BEN Anısı', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                          const SizedBox(height: 3),
                          Text(memory.hasText ? memory.text! : 'Bu konumda bırakılmış bir BEN anısı.', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .62), fontSize: 11, fontWeight: FontWeight.w600, height: 1.25)),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              Icon(Icons.favorite_rounded, color: Colors.white70, size: 13),
                              SizedBox(width: 4),
                              Text('${memory.likesCount} beğeni', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                              SizedBox(width: 10),
                              Icon(Icons.chat_bubble_rounded, color: Colors.white70, size: 13),
                              SizedBox(width: 4),
                              Text('${memory.commentsCount} yorum', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                              SizedBox(width: 10),
                              Icon(Icons.bookmark_rounded, color: Colors.white70, size: 13),
                              SizedBox(width: 4),
                              Text('${memory.savesCount} kayıt', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 2,
              right: 2,
              child: IconButton(
                tooltip: 'Keşfe dön',
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      );
}

class _MemoryThumb extends StatefulWidget {
  final MediaRepositoryContract mediaRepository;
  final Memory memory;
  const _MemoryThumb({required this.mediaRepository, required this.memory});

  @override
  State<_MemoryThumb> createState() => _MemoryThumbState();
}

class _MemoryThumbState extends State<_MemoryThumb> {
  VideoPlayerController? _video;

  @override
  void initState() {
    super.initState();
    _prepareVideo();
  }

  Future<void> _prepareVideo() async {
    final memory = widget.memory;
    if (memory.type != MemoryType.video) return;
    final localPath = memory.video;
    final remotePath = memory.mediaUrl;
    if ((localPath == null || localPath.isEmpty) &&
        (remotePath == null || remotePath.isEmpty)) return;
    VideoPlayerController? controller;
    try {
      if (localPath != null && localPath.isNotEmpty &&
          File(localPath).existsSync()) {
        controller = VideoPlayerController.file(File(localPath));
      } else {
        final protectedMedia = widget.mediaRepository.resolveProtectedMedia(remotePath!);
        controller = VideoPlayerController.networkUrl(
          protectedMedia.uri,
          httpHeaders: protectedMedia.headers,
        );
      }
      await controller.initialize();
      await controller.setVolume(0);
      await controller.setLooping(true);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _video = controller);
      await controller.play();
    } catch (_) {
      await controller?.dispose();
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  Widget _placeholder() => Container(
    width: 78,
    height: 92,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [BenTokens.cyan.withValues(alpha: .24), BenTokens.panel],
      ),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)),
    ),
    child: Icon(
      widget.memory.type == MemoryType.video
          ? Icons.play_circle_fill_rounded
          : Icons.auto_awesome_rounded,
      color: BenTokens.cyan,
      size: 30,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final memory = widget.memory;
    Widget media;
    if (memory.hasPhoto) {
      media = Image.file(
        memory.photo!,
        width: 78,
        height: 92,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else if (memory.type == MemoryType.photo &&
        memory.mediaUrl?.isNotEmpty == true) {
      media = Image.network(
        widget.mediaRepository.resolveProtectedMedia(memory.mediaUrl!).uri.toString(),
        headers: widget.mediaRepository.resolveProtectedMedia(memory.mediaUrl!).headers,
        width: 78,
        height: 92,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else if (memory.type == MemoryType.video &&
        _video?.value.isInitialized == true) {
      media = SizedBox(
        width: 78,
        height: 92,
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: _video!.value.size.width,
            height: _video!.value.size.height,
            child: VideoPlayer(_video!),
          ),
        ),
      );
    } else {
      media = _placeholder();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          media,
          if (memory.type == MemoryType.video)
            const Align(
              alignment: Alignment.center,
              child: Icon(Icons.play_circle_fill_rounded,
                  color: Colors.white, size: 25),
            ),
        ],
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;

  T? firstOrNullWhere(bool Function(T item) test) {
    for (final item in this) {
      if (test(item)) return item;
    }
    return null;
  }
}

class _MapPinTail extends StatelessWidget {
  const _MapPinTail({
    required this.width,
    required this.height,
    required this.accent,
    required this.fill,
  });

  final double width;
  final double height;
  final Color accent;
  final Color fill;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(width, height),
        painter: _MapPinTailPainter(accent: accent, fill: fill),
      );
}

class _MapPinTailPainter extends CustomPainter {
  const _MapPinTailPainter({required this.accent, required this.fill});

  final Color accent;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawShadow(shape, Colors.black.withValues(alpha: .48), 4, true);
    canvas.drawPath(shape, Paint()..color = fill);
    final anchor = Offset(size.width / 2, size.height);
    canvas.drawCircle(
      anchor,
      3.6,
      Paint()
        ..color = accent.withValues(alpha: .5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
    canvas.drawCircle(anchor, 1.7, Paint()..color = accent);
    final outline = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    canvas.drawPath(
      outline,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _MapPinTailPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.fill != fill;
}

class _MapOverlayConnectorPainter extends CustomPainter {
  const _MapOverlayConnectorPainter(this.placements);

  final List<WorldMapOverlayPlacement<Object>> placements;

  @override
  void paint(Canvas canvas, Size size) {
    for (final placement in placements) {
      if (!placement.isDisplaced) continue;
      final color = placement.candidate.kind == WorldMapOverlayKind.sponsored
          ? const Color(0xFFFFC857)
          : const Color(0xFF55E8DC);
      final anchor = Offset(placement.anchorX, placement.anchorY);
      final center = Offset(
        placement.renderedAnchorX,
        placement.renderedAnchorY,
      );
      final linePaint = Paint()
        ..color = color.withValues(alpha: .34)
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final dotPaint = Paint()
        ..color = color.withValues(alpha: .72)
        ..style = PaintingStyle.fill;
      canvas.drawLine(anchor, center, linePaint);
      canvas.drawCircle(anchor, 3.0, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MapOverlayConnectorPainter oldDelegate) =>
      oldDelegate.placements != placements;
}
