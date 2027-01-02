import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../core/di/app_dependencies.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import '../features/memories/domain/local_memory_visibility.dart';
import '../features/messages/presentation/messages_screen.dart';
import '../features/messages/domain/notification_destination.dart';

import '../models/memory.dart';
import '../services/auth_service.dart';
import '../services/memory_repository.dart';
import '../services/pending_memory_sync.dart';
import '../services/push_notification_service.dart';
import '../widgets/memory_menu.dart';
import '../widgets/ben_sliding_top_bar.dart';
import '../widgets/ben_mark.dart';
import '../widgets/ben_top_bar_surface.dart';
import '../widgets/ben_social_icons.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import 'user_search_screen.dart';
import 'memory_fullscreen_viewer.dart';
import 'create_memory_screen.dart';
import 'edit_memory_screen.dart';
import 'journal_screen.dart';
import 'home_screen.dart';
import 'ben_3d_map_screen.dart';
import 'profile_screen.dart';
import 'notifications_screen.dart';
import 'notification_detail_screen.dart';
import 'global_search_screen.dart';
import 'collections_screen.dart';

class MainScreen extends StatefulWidget {
  final VoidCallback onLogout;
  final BenUser? currentUser;
  final AppDependencies dependencies;

  const MainScreen({
    super.key,
    required this.onLogout,
    this.currentUser,
    required this.dependencies,
  });

  @override
  State<MainScreen> createState() =>
      _MainScreenState();
}

class _MainScreenState
    extends State<MainScreen>
    with WidgetsBindingObserver {
  late final MemoryRepository _repository;
  late final MemoryRepositoryContract _phpRepository;
  late final PendingMemorySync _pendingMemorySync;

  int? get _activeUserId {
    final id = AuthService.currentUser?.id;
    return id != null && id > 0 ? id : null;
  }

  Future<Set<String>> _pendingIdsForCurrentUser() async {
    final userId = _activeUserId;
    if (userId == null) return <String>{};

    // Legacy entries migrate only when the locally stored owner matches.
    await _pendingMemorySync.migrateLegacy(
      userId: userId,
      isOwnedByUser: (id) async =>
          (await _repository.getById(id))?.ownerId == userId,
    );
    return _pendingMemorySync.ids(userId: userId);
  }

  bool _syncingPending = false;
  final String _analyticsSessionId = DateTime.now().microsecondsSinceEpoch.toString();
  Timer? _messageUnreadTimer;
  late final PushNotificationService _pushNotifications;
  int _unreadNotifications = 0;
  int _unreadMessages = 0;

  int _selectedIndex = 0;
  int _homeFeedTab = 0;
  int _profileSection = 0;
  bool _mapInitialized = false;
  bool _mapSearchActive = false;
  final FocusNode _mapSearchFocusNode = FocusNode(debugLabel: 'ben-map-search');
  final FocusNode _messagesSearchFocusNode =
      FocusNode(debugLabel: 'ben-messages-search');
  final GlobalKey<Ben3DMapScreenState> _mapScreenKey =
      GlobalKey<Ben3DMapScreenState>(debugLabel: 'ben-world-map-3d');
  final GlobalKey<ProfileScreenState> _profileScreenKey =
      GlobalKey<ProfileScreenState>(debugLabel: 'ben-profile-screen');

  List<Memory> _memories = [];
  List<Memory> _connectionMemories = [];
  Memory? _mapFocusMemory;
  int _mapFocusRequestId = 0;

  static const int _feedPageSize = 30;
  int? _discoverBeforeId;
  int? _followingBeforeId;
  bool _hasMoreDiscover = true;
  bool _hasMoreFollowing = true;
  bool _loadingMoreDiscover = false;
  bool _loadingMoreFollowing = false;
  int _feedGeneration = 0;

  bool _loadingMemories = true;

  @override
  void initState() {
    super.initState();
    _repository = widget.dependencies.localMemoryRepository;
    _phpRepository = widget.dependencies.memories;
    _pendingMemorySync = PendingMemorySync();
    _pushNotifications = PushNotificationService(api: widget.dependencies.api);
    unawaited(_trackProductEvent('app_open', properties: {'surface': 'main'}));
    BENNavigationBridge.selectedTab.addListener(_onBridgeTabChanged);
    BENNavigationBridge.openCreate = _openMemoryMenu;
    WidgetsBinding.instance.addObserver(this);
    _loadMemories();
    _loadUnreadNotifications();
    _loadUnreadMessages();
    _startMessageUnreadPolling();
    unawaited(
      _pushNotifications.initialize(
        onOpened: _handlePushNotificationOpened,
        onReceived: _handlePushNotificationReceived,
      ),
    );
  }

  @override
  void dispose() {
    _messageUnreadTimer?.cancel();
    unawaited(_pushNotifications.dispose());
    BENNavigationBridge.selectedTab.removeListener(_onBridgeTabChanged);
    if (BENNavigationBridge.openCreate == _openMemoryMenu) BENNavigationBridge.openCreate = null;
    WidgetsBinding.instance.removeObserver(this);
    _mapSearchFocusNode.dispose();
    _messagesSearchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _trackProductEvent(
    String eventName, {
    Map<String, dynamic> properties = const <String, dynamic>{},
  }) async {
    final WorldDiscoveryRepositoryContract? discoveryRepository =
        widget.dependencies.world is WorldDiscoveryRepositoryContract
            ? widget.dependencies.world as WorldDiscoveryRepositoryContract
            : null;
    if (discoveryRepository == null) return;
    final platform = Platform.isIOS
        ? 'ios'
        : Platform.isAndroid
            ? 'android'
            : 'unknown';
    try {
      await discoveryRepository.trackEvent(
        eventName: eventName,
        sessionId: _analyticsSessionId,
        platform: platform,
        properties: properties,
      );
    } catch (_) {
      // Product analytics must never interrupt core app navigation or posting.
    }
  }

  void _startMessageUnreadPolling() {
    _messageUnreadTimer?.cancel();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _messageUnreadTimer = null;
      return;
    }
    // This timer refreshes only the inbox badge. Notification delivery itself
    // is handled by FCM/APNs and no longer depends on foreground polling.
    _messageUnreadTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_loadUnreadMessages());
      }
    });
  }

  void _handlePushNotificationReceived() {
    if (!mounted) return;
    unawaited(_loadUnreadNotifications());
    unawaited(_loadUnreadMessages());
  }

  void _handlePushNotificationOpened(Map<String, dynamic> notification) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openNotificationDestination(notification));
    });
  }

  Future<void> _logoutFromProfile() async {
    await _pushNotifications.unregisterDevice();
    if (!mounted) return;
    widget.onLogout();
  }

  void _onBridgeTabChanged() {
    final index = BENNavigationBridge.selectedTab.value;
    if (!mounted || index < 0 || index > 4 || index == _selectedIndex) return;
    if (index != 1 && _mapSearchActive) _closeMapPlaceSearch();
    setState(() {
      _selectedIndex = index;
      if (index != 1) _mapSearchActive = false;
      if (index == 1 || index == 4) _mapInitialized = true;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startMessageUnreadPolling();
      unawaited(_pushNotifications.refreshRegistration());
      unawaited(_syncPendingMemories());
      unawaited(_loadUnreadNotifications());
      unawaited(_loadUnreadMessages());
    } else {
      _messageUnreadTimer?.cancel();
      _messageUnreadTimer = null;
    }
  }

  Future<void> _loadUnreadNotifications() async {
    if (AuthService.currentUser?.id == null) return;
    try {
      final count = await widget.dependencies.connect.unreadNotificationCount();
      if (!mounted || count == _unreadNotifications) return;
      setState(() => _unreadNotifications = count);
    } catch (_) {
      // Keep the last successful count during temporary network outages.
    }
  }

  Future<void> _loadUnreadMessages() async {
    final userId = _activeUserId;
    if (userId == null) return;
    try {
      final conversations = await widget.dependencies.connect.listConversations(
        userId: userId,
      );
      var count = 0;
      for (final conversation in conversations) {
        final unread = int.tryParse('${conversation['unread_count'] ?? 0}') ?? 0;
        count += unread.clamp(0, 1000000);
      }
      if (!mounted || count == _unreadMessages) return;
      setState(() => _unreadMessages = count);
    } catch (_) {
      // Keep the last successful count during temporary connection problems.
    }
  }

  Future<void> _openCollectionMemory(Memory memory) async {
    unawaited(_trackProductEvent('memory_open', properties: {'surface': 'collection'}));
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MemoryFullscreenViewer(
          memory: memory,
          memories: _memories,
          onDelete: _deleteMemory,
          onRefresh: _refreshMemories,
          socialRepository: widget.dependencies.social,
          mediaRepository: widget.dependencies.media,
          memoryRepository: widget.dependencies.memories,
          connectRepository: widget.dependencies.connect,
          trustRepository: widget.dependencies.trust,
        ),
      ),
    );
  }

  Future<void> _openCollections() async {
    final userId = _activeUserId;
    if (userId == null) {
      _showMessage('Koleksiyonlarını görmek için tekrar giriş yapmalısın.');
      return;
    }

    // Complete queued offline publishes before resolving legacy client IDs.
    await _syncPendingMemories();
    if (!mounted) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CollectionsScreen(
          collectionRepository: widget.dependencies.collections,
          memoryRepository: widget.dependencies.memories,
          onOpenMemory: _openCollectionMemory,
          userId: userId,
          localMemoryRepository: _repository,
          discoveryRepository: widget.dependencies.world is WorldDiscoveryRepositoryContract
              ? widget.dependencies.world as WorldDiscoveryRepositoryContract
              : null,
        ),
      ),
    );
  }

  void _openPublicMemoryOnWorldMap(Memory memory) {
    // The profile and optional search route close themselves before this
    // callback. Keep the app's existing single MapLibre surface unchanged.
    if (!mounted) return;

    unawaited(_trackProductEvent(
      'map_open',
      properties: {'surface': 'public_profile_footprint'},
    ));
    setState(() {
      _mapFocusMemory = memory;
      _mapFocusRequestId++;
      _mapInitialized = true;
      _selectedIndex = 1;
    });
    BENNavigationBridge.select(1);
  }

  void _selectHomeFeedTab(int index) {
    if (!mounted || index < 0 || index > 1) return;
    if (_homeFeedTab == index && _selectedIndex == 0) return;
    if (_mapSearchActive) _closeMapPlaceSearch();

    setState(() {
      _homeFeedTab = index;
      _selectedIndex = 0;
      _mapSearchActive = false;
    });
    BENNavigationBridge.select(0);
  }

  Future<void> _openNotifications() async {
    unawaited(_trackProductEvent('notification_open', properties: {'surface': 'notifications'}));
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(
          onOpenNotification: _openNotificationDestination,
          repository: widget.dependencies.connect,
          unreadNotificationCount: _unreadNotifications,
          onSelectFeedTab: _selectHomeFeedTab,
          onOpenSearch: () => _showGlobalSearch(context),
        ),
      ),
    );
    await _loadUnreadNotifications();
  }

  Future<void> _openNotificationDetails(
    Map<String, dynamic> notification, {
    String? unavailableMessage,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationDetailScreen(
          notification: notification,
          unavailableMessage: unavailableMessage,
        ),
      ),
    );
  }

  Future<void> _showUnavailableNotification(
    Map<String, dynamic> notification,
  ) async {
    // Keep the notification in the user's history. Expired, private, or
    // deleted destinations must not silently erase the notification itself.
    await _openNotificationDetails(
      notification,
      unavailableMessage:
          'Bu bildirimin hedef içeriği artık görüntülenemiyor. Bildirim kaydın korundu.',
    );
  }

  Future<void> _openNotificationDestination(
    Map<String, dynamic> notification,
  ) async {
    final destination =
        NotificationDestination.fromNotification(notification);

    switch (destination.kind) {
      case NotificationDestinationKind.announcement:
        await _openNotificationDetails(notification);
        return;

      case NotificationDestinationKind.message:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MessagesScreen(
              repository: widget.dependencies.connect,
              initialUserId: destination.id!,
            ),
          ),
        );
        return;

      case NotificationDestinationKind.user:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PublicProfileScreen(
              userId: destination.id!,
              repository: widget.dependencies.social,
              trustRepository: widget.dependencies.trust,
              memoryRepository: widget.dependencies.memories,
              mediaRepository: widget.dependencies.media,
              connectRepository: widget.dependencies.connect,
              discoveryRepository: widget.dependencies.world is WorldDiscoveryRepositoryContract
                  ? widget.dependencies.world as WorldDiscoveryRepositoryContract
                  : null,
              onOpenMemoryMap: _openPublicMemoryOnWorldMap,
            ),
          ),
        );
        return;

      case NotificationDestinationKind.worldEvent:
        await _selectMainTab(1);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        final mapState = _mapScreenKey.currentState;
        if (mapState == null) {
          _showMessage('Etkinlik haritası şu anda açılamıyor. Tekrar dene.');
          return;
        }
        await mapState.openWorldEvent(destination.id!);
        return;

      case NotificationDestinationKind.live:
        await _openNotificationDetails(
          notification,
          unavailableMessage:
              'Canlı yayın özelliği BEN V1 kapsamında sunulmuyor. Bildirim kaydın korundu.',
        );
        return;

      case NotificationDestinationKind.memory:
        final targetId = destination.id!;
        Memory? memory;
        for (final item in _memories) {
          if (int.tryParse(item.id) == targetId) {
            memory = item;
            break;
          }
        }
        if (memory == null) {
          try {
            memory = await _phpRepository.getById(targetId);
          } catch (_) {
            // Continue to the local cache before declaring it unavailable.
          }
        }
        if (memory == null) {
          try {
            memory = await _repository.getById('$targetId');
          } catch (_) {
            // The full-page fallback explains genuinely unavailable content.
          }
        }
        if (!mounted) return;
        if (memory == null) {
          await _showUnavailableNotification(notification);
          return;
        }

        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MemoryFullscreenViewer(
              memory: memory!,
              memories: _memories,
              onDelete: _deleteMemory,
              onRefresh: _refreshMemories,
              openCommentsOnStart: destination.openComments,
              initialCommentId: destination.commentId,
              socialRepository: widget.dependencies.social,
              mediaRepository: widget.dependencies.media,
              memoryRepository: widget.dependencies.memories,
              connectRepository: widget.dependencies.connect,
              trustRepository: widget.dependencies.trust,
            ),
          ),
        );
        return;

      case NotificationDestinationKind.unavailable:
        await _showUnavailableNotification(notification);
        return;

      case NotificationDestinationKind.detail:
        await _openNotificationDetails(notification);
        return;
    }
  }

  Future<void> _loadMemories() async {
    final generation = ++_feedGeneration;
    try {
      final remotePage = await _phpRepository.listPage(
        scope: 'discover',
        limit: 50,
      );
      final connectionsPage = await _phpRepository.listPage(
        scope: 'following',
        limit: 50,
      );
      final remote = remotePage.items;
      final connections = connectionsPage.items;
      if (!mounted || generation != _feedGeneration) return;
      final local = await _repository.getAll();
      final pendingIds = await _pendingIdsForCurrentUser();
      final activeUserId = _activeUserId;
      final pendingLocal = local.where(
        (memory) =>
            !memory.isJournalEntry &&
            activeUserId != null &&
            memory.ownerId == activeUserId &&
            pendingIds.contains(memory.id),
      );
      final remoteIds = remote.map((memory) => memory.id).toSet();
      final visible = [
        ...remote,
        ...pendingLocal.where((memory) => !remoteIds.contains(memory.id)),
      ];
      if (!mounted) return;
      setState(() {
        _memories = visible.where((m) => !m.isExpired).toList();
        _connectionMemories = connections.where((m) => !m.isExpired).toList();
        _discoverBeforeId = remotePage.nextCursor > 0 ? remotePage.nextCursor : null;
        _followingBeforeId =
            connectionsPage.nextCursor > 0 ? connectionsPage.nextCursor : null;
        _hasMoreDiscover = remotePage.hasMore;
        _hasMoreFollowing = connectionsPage.hasMore;
        _loadingMoreDiscover = false;
        _loadingMoreFollowing = false;
        _loadingMemories = false;
      });
      unawaited(_syncPendingMemories());
    } catch (_) {
      if (!mounted || generation != _feedGeneration) return;
      // Network failure must not erase the local memory map. Keep previously
      // stored memories available so location pins remain visible offline.
      final local = await _repository.getAll();
      if (!mounted) return;
      setState(() {
        _memories = LocalMemoryVisibility.offlineFeed(
          memories: local,
          userId: _activeUserId,
        );
        _connectionMemories = const [];
        _loadingMemories = false;
      });
      unawaited(_syncPendingMemories());
    }
  }

  Future<void> _refreshMemories() async {
    final generation = ++_feedGeneration;
    try {
      final remotePage = await _phpRepository.listPage(
        scope: 'discover',
        limit: 50,
      );
      final connectionsPage = await _phpRepository.listPage(
        scope: 'following',
        limit: 50,
      );
      final remote = remotePage.items;
      final connections = connectionsPage.items;
      if (!mounted || generation != _feedGeneration) return;
      final local = await _repository.getAll();
      final pendingIds = await _pendingIdsForCurrentUser();
      final activeUserId = _activeUserId;
      final pendingLocal = local.where(
        (memory) =>
            !memory.isJournalEntry &&
            activeUserId != null &&
            memory.ownerId == activeUserId &&
            pendingIds.contains(memory.id),
      );
      final remoteIds = remote.map((memory) => memory.id).toSet();
      final visible = [
        ...remote,
        ...pendingLocal.where((memory) => !remoteIds.contains(memory.id)),
      ];
      if (!mounted) return;
      setState(() {
        _memories = visible.where((m) => !m.isExpired).toList();
        _connectionMemories = connections.where((m) => !m.isExpired).toList();
        _discoverBeforeId = remotePage.nextCursor > 0 ? remotePage.nextCursor : null;
        _followingBeforeId =
            connectionsPage.nextCursor > 0 ? connectionsPage.nextCursor : null;
        _hasMoreDiscover = remotePage.hasMore;
        _hasMoreFollowing = connectionsPage.hasMore;
        _loadingMoreDiscover = false;
        _loadingMoreFollowing = false;
      });
      unawaited(_syncPendingMemories());
    } catch (_) {
      if (!mounted || generation != _feedGeneration) return;
      final local = await _repository.getAll();
      if (mounted) {
        setState(() {
          _memories = LocalMemoryVisibility.offlineFeed(
            memories: local,
            userId: _activeUserId,
          );
        });
        unawaited(_syncPendingMemories());
      }
    }
  }

  Future<bool?> _loadMoreFeed(int filter) async {
    final following = filter == 1;
    final busy = following ? _loadingMoreFollowing : _loadingMoreDiscover;
    final hasMore = following ? _hasMoreFollowing : _hasMoreDiscover;
    final beforeId = following ? _followingBeforeId : _discoverBeforeId;
    if (busy) return null;
    if (!hasMore || beforeId == null) return false;

    final generation = _feedGeneration;
    setState(() {
      if (following) {
        _loadingMoreFollowing = true;
      } else {
        _loadingMoreDiscover = true;
      }
    });

    try {
      final page = await _phpRepository.listPage(
        scope: following ? 'following' : 'discover',
        limit: _feedPageSize,
        beforeId: beforeId,
      );
      if (!mounted || generation != _feedGeneration) return null;

      final current = following ? _connectionMemories : _memories;
      final existingIds = current.map((memory) => memory.id).toSet();
      final additions = page.items
          .where((memory) =>
              !memory.isExpired && !existingIds.contains(memory.id))
          .toList();

      setState(() {
        if (following) {
          _connectionMemories = [..._connectionMemories, ...additions];
          _followingBeforeId =
              page.nextCursor > 0 ? page.nextCursor : _followingBeforeId;
          _hasMoreFollowing = page.hasMore;
        } else {
          _memories = [..._memories, ...additions];
          _discoverBeforeId =
              page.nextCursor > 0 ? page.nextCursor : _discoverBeforeId;
          _hasMoreDiscover = page.hasMore;
        }
      });
      return page.hasMore;
    } catch (_) {
      // The cursor is unchanged, so the same page can be retried.
      return null;
    } finally {
      if (mounted && generation == _feedGeneration) {
        setState(() {
          if (following) {
            _loadingMoreFollowing = false;
          } else {
            _loadingMoreDiscover = false;
          }
        });
      }
    }
  }

  Future<void> _syncPendingMemories({String? feedbackId}) async {
    final userId = _activeUserId;
    if (_syncingPending || userId == null) return;
    _syncingPending = true;
    try {
      final pendingIds = await _pendingMemorySync.ids(userId: userId);
      for (final id in pendingIds) {
        if (_activeUserId != userId) break;
        final memory = await _repository.getById(id);
        if (memory == null) {
          await _pendingMemorySync.remove(id, userId: userId);
          continue;
        }

        // Never publish a local draft under another account's session.
        if (memory.ownerId != userId) {
          await _pendingMemorySync.remove(id, userId: userId);
          continue;
        }

        try {
          final storedMemory = await _publishMemoryToServer(
            memory,
            expectedUserId: userId,
          );
          if (_activeUserId != userId) break;

          // A user may delete a draft while its upload is in flight. If the
          // queue entry or local record disappeared, remove the server copy
          // instead of resurrecting the deleted memory.
          final stillQueued =
              (await _pendingMemorySync.ids(userId: userId)).contains(id);
          final stillStored = await _repository.getById(id);
          if (!stillQueued || stillStored == null) {
            final remoteId = int.tryParse(storedMemory.id);
            if (remoteId != null) {
              try {
                await _phpRepository.deleteById(remoteId);
              } catch (_) {
                // A later reconciliation can clean up a failed compensating delete.
              }
            }
            continue;
          }

          await _pendingMemorySync.remove(id, userId: userId);
          await _repository.remove(memory.id);
          await _repository.add(storedMemory);

          if (!mounted) continue;
          if (!storedMemory.isJournalEntry) {
            setState(() {
              _memories = [
                storedMemory,
                ..._memories.where(
                  (existing) =>
                      existing.id != memory.id &&
                      existing.id != storedMemory.id,
                ),
              ];
            });
          }
          if (id == feedbackId) {
            _showMessage(storedMemory.isJournalEntry
                ? 'Günlük kaydın güvenli şekilde eşitlendi.'
                : 'Anın BEN dünyasına bırakıldı.');
          }
        } catch (error) {
          // Keep the ID in its original account queue and show the actual failure.
          if (id == feedbackId && mounted && _activeUserId == userId) {
            _showSyncFailure(id, error);
          }
        }
      }
    } finally {
      _syncingPending = false;
    }
  }

  Future<Memory> _publishMemoryToServer(
    Memory memory, {
    required int expectedUserId,
  }) async {
    if (memory.ownerId != expectedUserId || _activeUserId != expectedUserId) {
      throw StateError('Anı senkronizasyonu hesap değiştiği için durduruldu.');
    }
    var remoteMemory = memory;
    final hasRemoteMedia = memory.mediaUrl?.trim().isNotEmpty == true;

    // A successful upload is persisted on the draft before the create call.
    // On a retry, reuse that URL instead of uploading the same file again.
    if (!hasRemoteMedia && memory.type == MemoryType.photo) {
      final photo = memory.photo;
      if (photo == null || !await photo.exists()) {
        throw StateError(
          'Fotoğraf dosyası bulunamadı. Anın yerel kaydı korunuyor; fotoğraf kurtarılmadan yüklenmeyecek.',
        );
      }
      final url = await widget.dependencies.media.uploadMemoryMedia(
        filePath: photo.path,
        idempotencyKey: memory.id,
      );
      remoteMemory = memory.copyWith(mediaUrl: url);
      await _repository.replace(remoteMemory);
    } else if (!hasRemoteMedia && memory.type == MemoryType.music) {
      final audioPath = memory.music;
      if (audioPath == null || audioPath.trim().isEmpty || !await File(audioPath).exists()) throw StateError('Ses dosyası bulunamadı. Yerel anı korunuyor.');
      final url = await widget.dependencies.media.uploadMemoryMedia(
        filePath: audioPath,
        idempotencyKey: memory.id,
      );
      remoteMemory = memory.copyWith(mediaUrl: url);
      await _repository.replace(remoteMemory);
    } else if (!hasRemoteMedia && memory.type == MemoryType.video) {
      final videoPath = memory.video;
      if (videoPath == null || videoPath.trim().isEmpty) {
        throw StateError(
          'Video dosyasının yolu bulunamadı. Anının yerel kaydı korunuyor.',
        );
      }
      final file = File(videoPath);
      if (!await file.exists()) {
        throw StateError(
          'Video dosyası bulunamadı. Anının yerel kaydı korunuyor; video kurtarılmadan yüklenmeyecek.',
        );
      }
      final url = await widget.dependencies.media.uploadMemoryMedia(
        filePath: file.path,
        idempotencyKey: memory.id,
      );
      remoteMemory = memory.copyWith(mediaUrl: url);
      await _repository.replace(remoteMemory);
    }

    if (_activeUserId != expectedUserId) {
      throw StateError('Anı senkronizasyonu hesap değiştiği için durduruldu.');
    }
    final remoteId = await _phpRepository.create(
      remoteMemory,
      clientId: memory.id,
    );
    if (remoteId == null) {
      throw StateError('Sunucu anı için bir kayıt kimliği döndürmedi.');
    }

    return memory.copyWith(
      id: remoteId.toString(),
      mediaUrl: remoteMemory.mediaUrl,
      music: memory.type == MemoryType.music ? remoteMemory.mediaUrl : memory.music,
    );
  }

  Future<void> _handleMemoryAction(MemoryMenuSelection selection) async {
    final action = selection.action;
    if (action == MemoryAction.journal) {
      final userId = _activeUserId;
      if (userId == null) {
        _showMessage('Günlüğünü kullanmak için yeniden giriş yapmalısın.');
        return;
      }
      await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => JournalScreen(
        userId: userId,
        memoryRepository: _phpRepository,
        localRepository: _repository,
        onCreateEntry: _createJournalEntry,
        onEditEntry: _editJournalEntry,
        onDeleteEntry: _deleteMemory,
      )));
      return;
    }
    final type = switch (action) {
      MemoryAction.text => MemoryActionType.text,
      MemoryAction.photo => MemoryActionType.photo,
      MemoryAction.video => MemoryActionType.video,
      MemoryAction.music => MemoryActionType.music,
      MemoryAction.location => MemoryActionType.location,
      MemoryAction.journal => MemoryActionType.text,
    };
    final memory = await Navigator.push<Memory>(context, MaterialPageRoute(builder: (_) => CreateMemoryScreen(
        initialType: type,
        initialPostType: selection.postType,
        mediaCapture: widget.dependencies.mediaCapture,
      )));
    if (memory == null || !mounted) return;
    if (memory.type == MemoryType.location && !memory.hasLocation) {
      _showMessage('Konum alınamadı. Konum hizmetini açıp tekrar dene.');
      return;
    }
    final userId = _activeUserId;
    if (userId == null) {
      _showMessage('Anı kaydetmek için yeniden giriş yapmalısın.');
      return;
    }

    // Persist the owner before queueing so account changes cannot adopt a draft.
    final ownedMemory = memory.copyWith(
      ownerId: userId,
      ownerUsername: AuthService.currentUser?.username,
    );
    await _repository.remove(ownedMemory.id);
    await _repository.add(ownedMemory);
    if (mounted) {
      setState(() {
        if (!_memories.any((existing) => existing.id == ownedMemory.id)) {
          _memories = [ownedMemory, ..._memories];
        }
      });
    }

    await _pendingMemorySync.add(ownedMemory.id, userId: userId);
    unawaited(_trackProductEvent('memory_publish', properties: {
      'surface': 'composer',
      'item_type': ownedMemory.type.name,
    }));
    if (mounted && _activeUserId == userId) {
      setState(() {
        if (!_memories.any((existing) => existing.id == ownedMemory.id)) {
          _memories = [ownedMemory, ..._memories];
        }
        _selectedIndex = ownedMemory.type == MemoryType.location ? 1 : 0;
      });
      BENNavigationBridge.select(ownedMemory.type == MemoryType.location ? 1 : 0);
    }

    // Do not make the user wait on the network. The account-scoped queue owns
    // the upload and automatically retries after a connection returns.
    unawaited(_syncPendingMemories(feedbackId: ownedMemory.id));
  }

  Future<Memory?> _createJournalEntry() async {
    final userId = _activeUserId;
    if (userId == null) {
      _showMessage('Günlük kaydetmek için yeniden giriş yapmalısın.');
      return null;
    }
    final memory = await Navigator.push<Memory>(context, MaterialPageRoute(builder: (_) => CreateMemoryScreen(
      initialType: MemoryActionType.text,
      initialPostType: 'memory',
      journalMode: true,
    )));
    if (memory == null || !mounted || _activeUserId != userId) return null;
    final owned = memory.copyWith(
      ownerId: userId,
      ownerUsername: AuthService.currentUser?.username,
      privacy: 'private',
      entryFormat: 'journal',
    );
    await _repository.remove(owned.id);
    await _repository.add(owned);
    await _pendingMemorySync.add(owned.id, userId: userId);
    await _syncPendingMemories(feedbackId: owned.id);
    if (!mounted || _activeUserId != userId) return null;
    final refreshed = await _repository.getAll();
    for (final saved in refreshed) {
      if (saved.ownerId == userId && saved.isJournalEntry &&
          saved.createdAt.isAtSameMomentAs(owned.createdAt)) {
        return saved;
      }
    }
    return owned;
  }

  Future<Memory?> _editJournalEntry(Memory memory) async {
    final userId = _activeUserId;
    if (userId == null || memory.ownerId != userId) return null;
    final pendingIds = await _pendingMemorySync.ids(userId: userId);
    if (!mounted) return null;
    return Navigator.push<Memory>(context, MaterialPageRoute(builder: (_) => EditMemoryScreen(
      memory: memory,
      memoryRepository: _phpRepository,
      forceLocal: pendingIds.contains(memory.id),
    )));
  }

  Future<bool> _deleteMemory(Memory memory) async {
    final userId = _activeUserId;
    if (userId == null || memory.ownerId != userId) return false;
    final pendingIds = await _pendingMemorySync.ids(userId: userId);
    final isPendingLocal = pendingIds.contains(memory.id);

    try {
      if (!isPendingLocal && memory.ownerId != null) {
        final id = int.tryParse(memory.id);
        if (id == null || id <= 0) {
          throw StateError('Anı kimliği geçersiz; sunucudan silinemedi.');
        }
        await _phpRepository.deleteById(id);
      }
      await _pendingMemorySync.remove(memory.id, userId: userId);
      await _repository.remove(memory.id);
      await _refreshMemories();
      if (mounted) _showMessage('Anı silindi.');
      return true;
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst(
          'ApiException: ',
          'Anı silinemedi: ',
        ));
      }
      return false;
    }
  }

  Future<void> _openMemoryMenu() async {
    await MemoryMenu.show(
      context,
      onSelected:
          _handleMemoryAction,
    );
  }

  void _showSyncFailure(String memoryId, Object error) {
    if (!mounted) return;
    final detail = error.toString().trim();
    final reason = detail.isEmpty
        ? 'Nedeni belirlenemeyen bir hata oluştu.'
        : detail.length > 140
            ? '${detail.substring(0, 137)}…'
            : detail;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 10),
          content: Text('Anı telefona kaydedildi; sunucuya gönderilemedi: $reason'),
          action: SnackBarAction(
            label: 'Tekrar dene',
            onPressed: () => unawaited(
              _syncPendingMemories(feedbackId: memoryId),
            ),
          ),
        ),
      );
  }

  void _showMessage(
    String message,
  ) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior:
              SnackBarBehavior.floating,
          content: Text(message),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final homePage = HomeScreen(
      key: const PageStorageKey('ben-home'),
      memories: _memories,
      eventBus: widget.dependencies.eventBus,
      mediaRepository: widget.dependencies.media,
      memoryRepository: widget.dependencies.memories,
      socialRepository: widget.dependencies.social,
      worldRepository: widget.dependencies.world,
      connectRepository: widget.dependencies.connect,
      trustRepository: widget.dependencies.trust,
      connectionMemories: _connectionMemories,
      currentUser: widget.currentUser,
      activeFeedTab: _homeFeedTab,
      onDelete: _deleteMemory,
      onRefresh: _refreshMemories,
      onLoadMore: _loadMoreFeed,
      onCreate: _openMemoryMenu,
      onOpenMap: (memory) {
        unawaited(_trackProductEvent('map_open', properties: {'surface': 'memory_action'}));
        setState(() {
          _mapFocusMemory = memory;
          _mapFocusRequestId++;
          _mapInitialized = true;
          _selectedIndex = 1;
        });
        BENNavigationBridge.select(1);
      },
    );

    // There is exactly one native MapLibre view. The profile displays this
    // same live surface below its UI instead of creating a second map instance.
    final mapSurface = _mapInitialized
        ? Ben3DMapScreen(
            key: _mapScreenKey,
            memories: _memories,
            worldRepository: widget.dependencies.world,
            socialRepository: widget.dependencies.social,
                  mediaRepository: widget.dependencies.media,
            memoryRepository: widget.dependencies.memories,
            connectRepository: widget.dependencies.connect,
            trustRepository: widget.dependencies.trust,
            focusMemory: _mapFocusMemory,
            focusRequestId: _mapFocusRequestId,
            embedded: true,
            profilePreview: _selectedIndex == 4,
            onDelete: _deleteMemory,
            onRefresh: _refreshMemories,
          )
        : const SizedBox.shrink(key: PageStorageKey('ben-world-map-placeholder'));

    final messagesPage = MessagesScreen(
      key: const PageStorageKey('ben-messages'),
      repository: widget.dependencies.connect,
      searchFocusNode: _messagesSearchFocusNode,
      showSectionHeader: false,
    );
    final profilePage = ProfileScreen(
      key: _profileScreenKey,
      selectedSection: _profileSection,
      onSectionChanged: (section) => setState(() => _profileSection = section),
      memories: _memories,
      currentUser: widget.currentUser,
      eventBus: widget.dependencies.eventBus,
      memoryRepository: widget.dependencies.memories,
      socialRepository: widget.dependencies.social,
      trustRepository: widget.dependencies.trust,
      identityRepository: widget.dependencies.auth,
      mediaRepository: widget.dependencies.media,
      connectRepository: widget.dependencies.connect,
      worldRepository: widget.dependencies.world,
      progressionRepository: widget.dependencies.progression,
      onLogout: _logoutFromProfile,
      onOpenMap: () {
        setState(() {
          _mapInitialized = true;
          _selectedIndex = 1;
        });
        BENNavigationBridge.select(1);
      },
      onOpenNotifications: () => unawaited(_openNotifications()),
      onOpenCollections: () => unawaited(_openCollections()),
      onDeleteMemory: _deleteMemory,
      onRefreshMemories: _refreshMemories,
      useLiveMapBackground: true,
    );

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // All primary tabs share the same BEN sliding top bar.
            _globalTopBar(context),
            Expanded(
              child: _loadingMemories
                  ? Center(
                      child: CircularProgressIndicator(
                        color: theme.colorScheme.secondary,
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_mapInitialized)
                          Offstage(
                            offstage: _selectedIndex != 1 && _selectedIndex != 4,
                            child: TickerMode(
                              enabled: _selectedIndex == 1 || _selectedIndex == 4,
                              child: mapSurface,
                            ),
                          ),
                        Offstage(
                          offstage: _selectedIndex != 0,
                          child: TickerMode(
                            enabled: _selectedIndex == 0,
                            child: homePage,
                          ),
                        ),
                        Offstage(
                          offstage: _selectedIndex != 3,
                          child: messagesPage,
                        ),
                        Offstage(
                          offstage: _selectedIndex != 4,
                          child: profilePage,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BENSecondaryBottomNav(
        activeIndex: _selectedIndex,
        unreadMessages: _unreadMessages,
        onSelect: _selectMainTab,
        onCreate: _openMemoryMenu,
      ),
    );
  }

  Future<void> _selectMainTab(int index) async {
    if (index < 0 || index > 4 || index == 2 || !mounted) return;
    if (_selectedIndex == index) return;

    if (index == 3) unawaited(_loadUnreadMessages());
    if (index == 1) unawaited(_trackProductEvent('map_open', properties: {'surface': 'tab'}));
    if (index != 1 && _mapSearchActive) _closeMapPlaceSearch();

    setState(() {
      if (index != 1) _mapSearchActive = false;
      _selectedIndex = index;
      if (index == 1 || index == 4) _mapInitialized = true;
    });
    BENNavigationBridge.select(index);
  }

  void _openMapPlaceSearch() {
    final mapState = _mapScreenKey.currentState;
    if (mapState == null || _selectedIndex != 1) return;
    mapState.openPlaceSearch();
    setState(() => _mapSearchActive = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mapSearchActive) _mapSearchFocusNode.requestFocus();
    });
  }

  void _submitMapPlaceSearch() {
    _mapSearchFocusNode.unfocus();
    _mapScreenKey.currentState?.submitPlaceSearch();
  }

  void _closeMapPlaceSearch() {
    _mapScreenKey.currentState?.closePlaceSearch();
    _mapSearchFocusNode.unfocus();
    if (mounted && _mapSearchActive) {
      setState(() => _mapSearchActive = false);
    }
  }

  Widget _headerSurface({required Widget child}) {
    return BenTopBarSurface(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: child,
    );
  }

  Widget _globalTopBar(BuildContext context) {
    if (_selectedIndex == 1 && _mapSearchActive) {
      return _headerSurface(
        child: Row(
          children: [
            const SizedBox(width: 8),
            const BENSearchIcon(
              size: 20,
              color: BenTokens.white,
              accentColor: BenTokens.cyan,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _mapScreenKey.currentState?.placeSearchController,
                focusNode: _mapSearchFocusNode,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _submitMapPlaceSearch(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  hintText: 'Şehir, yer veya mekan ara',
                  hintStyle: TextStyle(
                    color: Colors.white.withValues(alpha: .48),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Ara',
              onPressed: _submitMapPlaceSearch,
              visualDensity: VisualDensity.compact,
              splashRadius: 20,
              icon: const Icon(
                Icons.arrow_forward_rounded,
                color: BenTokens.cyan,
                size: 20,
              ),
            ),
            IconButton(
              tooltip: 'Aramayı kapat',
              onPressed: _closeMapPlaceSearch,
              visualDensity: VisualDensity.compact,
              splashRadius: 20,
              icon: const Icon(
                Icons.close_rounded,
                color: Colors.white70,
                size: 19,
              ),
            ),
          ],
        ),
      );
    }

    if (_selectedIndex == 1) return _mapTopBar();
    if (_selectedIndex == 4) return _profileTopBar();

    final selectedFeedItem = _homeFeedTab == 1
        ? BenSlidingTopBarItem.following
        : BenSlidingTopBarItem.discover;

    return BenSlidingTopBar(
      selectedItem: selectedFeedItem,
      unreadNotificationCount: _unreadNotifications,
      showFeedSections: _selectedIndex == 0,
      onSelected: (item) {
        switch (item) {
          case BenSlidingTopBarItem.discover:
            _selectHomeFeedTab(0);
            break;
          case BenSlidingTopBarItem.following:
            _selectHomeFeedTab(1);
            break;
          case BenSlidingTopBarItem.search:
            if (_selectedIndex == 1) {
              _openMapPlaceSearch();
            } else if (_selectedIndex == 3) {
              _messagesSearchFocusNode.requestFocus();
            } else {
              unawaited(_showGlobalSearch(context));
            }
            break;
          case BenSlidingTopBarItem.notifications:
            unawaited(_openNotifications());
            break;
        }
      },
    );
  }

  Widget _topBarBrand() => const SizedBox(
        width: 38,
        height: 40,
        child: Center(
          child: SizedBox(width: 34, height: 34, child: BENHeaderLogo()),
        ),
      );

  Widget _toolbarChip({
    required String label,
    required IconData icon,
    bool active = false,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active
              ? BenTokens.cyan.withValues(alpha: .42)
              : Colors.white.withValues(alpha: .085),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: active ? BenTokens.cyanBright : BenTokens.muted,
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: BenTokens.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 3),
          const Icon(
            Icons.expand_more_rounded,
            size: 15,
            color: BenTokens.muted,
          ),
        ],
      ),
    );
  }

  Widget _mapToolbarAction({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    bool active = false,
  }) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: active
            ? BenTokens.cyan.withValues(alpha: .13)
            : Colors.white.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active
                    ? BenTokens.cyan.withValues(alpha: .38)
                    : Colors.white.withValues(alpha: .075),
              ),
            ),
            child: Icon(
              icon,
              size: 19,
              color: active ? BenTokens.cyanBright : BenTokens.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _mapContentSegment({
    required String label,
    required String value,
    required String selectedValue,
  }) {
    final active = value == selectedValue;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () {
              _mapScreenKey.currentState?.setToolbarContentFilter(value);
              if (mounted) setState(() {});
            },
            child: AnimatedContainer(
              duration: BenTokens.motionFast,
              curve: BenTokens.motionCurve,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              decoration: BoxDecoration(
                color: active ? BenTokens.cyan : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: BenTokens.cyan.withValues(alpha: .16),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : const [],
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? BenTokens.ink : BenTokens.muted,
                  fontSize: 10.5,
                  fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _mapFilterChoice({
    required String label,
    required String value,
    required String selectedValue,
    required ValueChanged<String> onSelected,
  }) {
    final selected = value == selectedValue;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(value),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      labelStyle: TextStyle(
        color: selected ? BenTokens.cyanBright : BenTokens.white,
        fontSize: 11,
        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
      ),
      backgroundColor: Colors.white.withValues(alpha: .045),
      selectedColor: BenTokens.cyan.withValues(alpha: .16),
      side: BorderSide(
        color: selected
            ? BenTokens.cyan.withValues(alpha: .55)
            : Colors.white.withValues(alpha: .09),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
      ),
    );
  }

  Future<void> _showMapFilters() async {
    final mapState = _mapScreenKey.currentState;
    if (mapState == null) return;

    var selectedContent = switch (mapState.toolbarContentFilter) {
      'Story' => 'story',
      'Kalıcı' => 'memory',
      _ => 'all',
    };
    var selectedMedia = switch (mapState.toolbarMediaFilter) {
      'Fotoğraf' => 'photo',
      'Video' => 'video',
      'Müzik' => 'music',
      'Konum' => 'location',
      'Yazı' => 'text',
      _ => 'all',
    };

    final streetMode = mapState.toolbarStreetMode;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: BenTokens.panel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        side: BorderSide(color: BenTokens.line),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void applySelectedFilters() {
              mapState.setToolbarContentFilter(selectedContent);
              mapState.setToolbarMediaFilter(selectedMedia);
            }

            Widget sectionTitle(String title) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: BenTokens.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                );

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Harita filtreleri',
                            style: TextStyle(
                              color: BenTokens.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setSheetState(() {
                            selectedContent = 'all';
                            selectedMedia = 'all';
                          }),
                          child: const Text(
                            'Temizle',
                            style: TextStyle(
                              color: BenTokens.cyanBright,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionTitle('İÇERİK'),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      children: [
                        _mapFilterChoice(
                          label: 'Tümü',
                          value: 'all',
                          selectedValue: selectedContent,
                          onSelected: (value) => setSheetState(
                            () => selectedContent = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Story',
                          value: 'story',
                          selectedValue: selectedContent,
                          onSelected: (value) => setSheetState(
                            () => selectedContent = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Kalıcı anılar',
                          value: 'memory',
                          selectedValue: selectedContent,
                          onSelected: (value) => setSheetState(
                            () => selectedContent = value,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    sectionTitle('MEDYA TÜRÜ'),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      children: [
                        _mapFilterChoice(
                          label: 'Tümü',
                          value: 'all',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Fotoğraf',
                          value: 'photo',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Video',
                          value: 'video',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Müzik',
                          value: 'music',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Konum',
                          value: 'location',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                        _mapFilterChoice(
                          label: 'Yazı',
                          value: 'text',
                          selectedValue: selectedMedia,
                          onSelected: (value) => setSheetState(
                            () => selectedMedia = value,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    sectionTitle('HARİTA ARAÇLARI'),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              applySelectedFilters();
                              Navigator.of(sheetContext).pop();
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) {
                                  mapState.openMapLayersFromToolbar();
                                }
                              });
                            },
                            icon: const Icon(Icons.layers_outlined, size: 17),
                            label: const Text('Katmanlar'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: BenTokens.white,
                              side: BorderSide(
                                color: BenTokens.cyan.withValues(alpha: .32),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              applySelectedFilters();
                              Navigator.of(sheetContext).pop();
                              WidgetsBinding.instance.addPostFrameCallback((_) async {
                                await mapState.toggleStreetModeFromToolbar();
                                if (mounted) setState(() {});
                              });
                            },
                            icon: Icon(
                              Icons.directions_walk_rounded,
                              size: 17,
                              color: streetMode
                                  ? BenTokens.cyanBright
                                  : BenTokens.white,
                            ),
                            label: Text(
                              streetMode ? 'Sokak modunu kapat' : 'Sokak keşfi',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: BenTokens.white,
                              side: BorderSide(
                                color: streetMode
                                    ? BenTokens.cyan.withValues(alpha: .48)
                                    : Colors.white.withValues(alpha: .11),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        onPressed: () {
                          applySelectedFilters();
                          Navigator.of(sheetContext).pop();
                          if (mounted) setState(() {});
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: BenTokens.cyan,
                          foregroundColor: BenTokens.ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Filtreleri uygula',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _mapTopBar() {
    final mapState = _mapScreenKey.currentState;
    final contentLabel = mapState?.toolbarContentFilter ?? 'Tümü';
    final mediaLabel = mapState?.toolbarMediaFilter ?? 'Tür';
    final placeLabel = mapState?.toolbarLocationLabel;
    final streetMode = mapState?.toolbarStreetMode ?? false;
    final layersCustomized = mapState?.toolbarLayersCustomized ?? false;
    final selectedContent = switch (contentLabel) {
      'Story' => 'story',
      'Kalıcı' => 'memory',
      _ => 'all',
    };
    final filtersActive =
        contentLabel != 'Tümü' || mediaLabel != 'Tür';

    return BenTopBarSurface(
      height: 94,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                _topBarBrand(),
                const SizedBox(width: 6),
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => mapState?.openLocationOverviewFromToolbar(),
                      child: _toolbarChip(
                        label: placeLabel?.trim().isNotEmpty == true
                            ? placeLabel!
                            : 'Bölgeyi keşfet',
                        icon: Icons.location_on_rounded,
                        active: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                _mapToolbarAction(
                  tooltip: 'Haritada yer ara',
                  icon: Icons.search_rounded,
                  onPressed: _openMapPlaceSearch,
                ),
                const SizedBox(width: 5),
                _mapToolbarAction(
                  tooltip: 'Harita filtreleri',
                  icon: Icons.tune_rounded,
                  active: filtersActive,
                  onPressed: _showMapFilters,
                ),
                const SizedBox(width: 5),
                _mapToolbarAction(
                  tooltip: 'Konumuma git',
                  icon: Icons.my_location_rounded,
                  onPressed: () async {
                    await mapState?.locateUserFromToolbar();
                  },
                ),


              ],
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 2, right: 8),
                child: Text(
                  'GÖSTER',
                  style: TextStyle(
                    color: BenTokens.muted,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .8,
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .045),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .07),
                    ),
                  ),
                  child: Row(
                    children: [
                      _mapContentSegment(
                        label: 'Tümü',
                        value: 'all',
                        selectedValue: selectedContent,
                      ),
                      _mapContentSegment(
                        label: 'Story',
                        value: 'story',
                        selectedValue: selectedContent,
                      ),
                      _mapContentSegment(
                        label: 'Kalıcı',
                        value: 'memory',
                        selectedValue: selectedContent,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _profileSectionChip(String label, int section, IconData icon) {
    final active = _profileSection == section;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('ben-profile-topbar-$section'),
            borderRadius: BorderRadius.circular(11),
            onTap: () => setState(() => _profileSection = section),
            child: AnimatedContainer(
              duration: BenTokens.motionFast,
              curve: BenTokens.motionCurve,
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                color: active
                    ? BenTokens.cyan.withValues(alpha: .15)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: active
                      ? BenTokens.cyan.withValues(alpha: .36)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: active ? BenTokens.cyanBright : BenTokens.muted,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? BenTokens.white : BenTokens.muted,
                        fontSize: 10.5,
                        fontWeight:
                            active ? FontWeight.w900 : FontWeight.w700,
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

  Widget _profileTopBar() {
    return BenTopBarSurface(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          _topBarBrand(),
          const SizedBox(width: 7),
          Expanded(
            child: Container(
              height: 46,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .045),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: .075),
                ),
              ),
              child: Row(
                children: [
                  _profileSectionChip(
                    'Anılar',
                    0,
                    Icons.auto_awesome_mosaic_rounded,
                  ),
                  _profileSectionChip(
                    'Harita',
                    1,
                    Icons.public_rounded,
                  ),
                  _profileSectionChip(
                    'Gelişim',
                    2,
                    Icons.insights_rounded,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 5),
          PopupMenuButton<String>(
            tooltip: 'Profil işlemleri',
            padding: EdgeInsets.zero,
            onSelected: (value) {
              switch (value) {
                case 'edit':
                  _profileScreenKey.currentState?.startEditing();
                  break;
                case 'share':
                  unawaited(
                    _profileScreenKey.currentState?.shareProfile() ??
                        Future<void>.value(),
                  );
                  break;
                case 'settings':
                  unawaited(
                    _profileScreenKey.currentState?.showProfileOptions() ??
                        Future<void>.value(),
                  );
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Profili düzenle'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'share',
                child: Row(
                  children: [
                    Icon(Icons.share_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Profili paylaş'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'settings',
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Profil ayarları'),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .045),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: .075),
                ),
              ),
              child: const Icon(
                Icons.more_horiz_rounded,
                color: BenTokens.white,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showGlobalSearch(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GlobalSearchScreen(
          socialRepository: widget.dependencies.social,
          trustRepository: widget.dependencies.trust,
          memoryRepository: widget.dependencies.memories,
          discoverySearch: widget.dependencies.discoverySearch,
          mediaRepository: widget.dependencies.media,
          connectRepository: widget.dependencies.connect,
          discoveryRepository: widget.dependencies.world is WorldDiscoveryRepositoryContract
              ? widget.dependencies.world as WorldDiscoveryRepositoryContract
              : null,
          unreadNotificationCount: _unreadNotifications,
          onSelectFeedTab: _selectHomeFeedTab,
          onOpenNotifications: () => unawaited(_openNotifications()),
          onOpenMemoryMap: _openPublicMemoryOnWorldMap,
        ),
      ),
    );
  }




}
