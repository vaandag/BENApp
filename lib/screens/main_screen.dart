import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'dart:ui';

import '../core/theme/app_tokens.dart';
import '../core/di/app_dependencies.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/memories/domain/local_memory_visibility.dart';
import '../features/messages/presentation/messages_screen.dart';
import '../features/messages/domain/notification_destination.dart';

import '../models/memory.dart';
import '../services/auth_service.dart';
import '../services/memory_repository.dart';
import '../services/pending_memory_sync.dart';
import '../widgets/memory_menu.dart';
import '../widgets/ben_nav_icons.dart';
import '../widgets/ben_brand_header.dart';
import '../widgets/ben_mark.dart';
import '../widgets/ben_header_action.dart';
import '../widgets/ben_social_icons.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import 'user_search_screen.dart';
import 'live_viewer_screen.dart';
import 'memory_fullscreen_viewer.dart';
import 'create_memory_screen.dart';
import 'edit_memory_screen.dart';
import 'journal_screen.dart';
import 'home_screen.dart';
import 'ben_3d_map_screen.dart';
import 'profile_screen.dart';
import 'notifications_screen.dart';
import 'notification_detail_screen.dart';
import 'settings_screen.dart';
import 'live_screen.dart';
import 'global_search_screen.dart';
import 'trust_safety_screen.dart';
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
  Timer? _notificationTimer;
  int _unreadNotifications = 0;
  int _unreadMessages = 0;

  int _selectedIndex = 0;
  int _homeFeedTab = 2;
  bool _mapInitialized = false;
  bool _mapSearchActive = false;
  final FocusNode _mapSearchFocusNode = FocusNode(debugLabel: 'ben-map-search');
  final GlobalKey<Ben3DMapScreenState> _mapScreenKey =
      GlobalKey<Ben3DMapScreenState>(debugLabel: 'ben-world-map-3d');

  List<Memory> _memories = [];
  List<Memory> _connectionMemories = [];
  Memory? _mapFocusMemory;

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
    BENNavigationBridge.selectedTab.addListener(_onBridgeTabChanged);
    BENNavigationBridge.openCreate = _openMemoryMenu;
    WidgetsBinding.instance.addObserver(this);
    _loadMemories();
    _loadUnreadNotifications();
    _loadUnreadMessages();
    _startNotificationPolling();
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    BENNavigationBridge.selectedTab.removeListener(_onBridgeTabChanged);
    if (BENNavigationBridge.openCreate == _openMemoryMenu) BENNavigationBridge.openCreate = null;
    WidgetsBinding.instance.removeObserver(this);
    _mapSearchFocusNode.dispose();
    super.dispose();
  }

  void _startNotificationPolling() {
    _notificationTimer?.cancel();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _notificationTimer = null;
      return;
    }
    _notificationTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_loadUnreadNotifications());
        unawaited(_loadUnreadMessages());
      }
    });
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
      _startNotificationPolling();
      unawaited(_syncPendingMemories());
      unawaited(_loadUnreadNotifications());
      unawaited(_loadUnreadMessages());
    } else {
      _notificationTimer?.cancel();
      _notificationTimer = null;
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
        ),
      ),
    );
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(
          onOpenNotification: _openNotificationDestination,
          repository: widget.dependencies.connect,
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
            ),
          ),
        );
        return;

      case NotificationDestinationKind.live:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LiveViewerScreen(
              liveId: destination.id!,
              connect: widget.dependencies.connect,
              economy: widget.dependencies.economy,
              trustRepository: widget.dependencies.trust,
            ),
          ),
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
    if (action == MemoryAction.live) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(
          connect: widget.dependencies.connect,
          economy: widget.dependencies.economy,
          trustRepository: widget.dependencies.trust,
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
      MemoryAction.live => MemoryActionType.text,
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
    final dark = theme.brightness == Brightness.dark;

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
      onOpenLive: _openLiveScreen,
      onOpenMap: (memory) {
        setState(() {
          _mapFocusMemory = memory;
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
            embedded: true,
            profilePreview: _selectedIndex == 4,
            onDelete: _deleteMemory,
            onRefresh: _refreshMemories,
          )
        : const SizedBox.shrink(key: PageStorageKey('ben-world-map-placeholder'));

    final messagesPage = MessagesScreen(
      key: const PageStorageKey('ben-messages'),
      repository: widget.dependencies.connect,
    );
    final profilePage = ProfileScreen(
      key: const PageStorageKey('ben-profile'),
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
      economyRepository: widget.dependencies.economy,
      progressionRepository: widget.dependencies.progression,
      onLogout: widget.onLogout,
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
            // Profil ekranı kendi harita üstü profil başlığını çizer.
            // Ortak BEN başlığını burada gizlemek, iki başlığın üst üste binmesini önler.
            if (_selectedIndex != 4 && _selectedIndex != 3) _globalTopBar(context),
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
                          child: homePage,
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
            bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          10,
          0,
          10,
          8,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            BenTokens.radiusXl,
          ),
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: 22,
              sigmaY: 22,
            ),
            child: Container(
              height: 70,
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [BenTokens.panel, BenTokens.navy, BenTokens.ink],
                ),
                borderRadius: BorderRadius.circular(
                  BenTokens.radiusXl,
                ),
                border: Border.all(
                  color: BenTokens.cyan.withValues(
                    alpha: dark ? .14 : .10,
                  ),
                  width: BenTokens.borderThin,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: dark ? .26 : .08,
                    ),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _navigationItem(
                    BENNavIconType.ben,
                    'BEN',
                    0,
                  ),
                  _navigationItem(
                    BENNavIconType.map,
                    'Harita',
                    1,
                  ),
                  _createNavigationItem(),
                  _navigationItem(
                    BENNavIconType.messages,
                    'Mesajlar',
                    3,
                  ),
                  _navigationItem(
                    BENNavIconType.profile,
                    'Profil',
                    4,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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

  void _openLiveScreen() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          connect: widget.dependencies.connect,
          economy: widget.dependencies.economy,
          trustRepository: widget.dependencies.trust,
        ),
      ),
    );
  }

  Widget _liveFeedAction() {
    return Tooltip(
      message: 'Canlı yayınlar',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _openLiveScreen,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 34,
            height: 42,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(
                    Icons.live_tv_rounded,
                    size: 22,
                    color: BenTokens.cyanBright,
                  ),
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: BenTokens.danger,
                        shape: BoxShape.circle,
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

  Widget _homeFeedTabButton(String label, int index) {
    final selected = _homeFeedTab == index;
    return InkWell(
      onTap: () {
        if (_homeFeedTab == index || !mounted) return;
        setState(() => _homeFeedTab = index);
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white.withValues(alpha: .58),
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                letterSpacing: -.25,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: selected ? 24 : 0,
              height: 2.5,
              decoration: BoxDecoration(
                color: BenTokens.cyanBright,
                borderRadius: BorderRadius.circular(99),
                boxShadow: selected
                    ? [BoxShadow(color: BenTokens.cyan.withValues(alpha: .55), blurRadius: 8)]
                    : const [],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _globalTopBar(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final showSearch = _selectedIndex == 0 || _selectedIndex == 1 || _selectedIndex == 3;
    final showNotifications = _selectedIndex == 0;
    final showMenu = _selectedIndex == 4;

    if (_selectedIndex == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 8, 0),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              const BENHeaderLogo(),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(child: _homeFeedTabButton('Topluluk', 0)),
                    Flexible(child: _homeFeedTabButton('Takipte', 1)),
                    Flexible(child: _homeFeedTabButton('Sizin İçin', 2)),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              _liveFeedAction(),
              _topAction(BenHeaderActionType.search, () => _showGlobalSearch(context)),
              _topAction(BenHeaderActionType.notifications, _openNotifications),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [BenTokens.panel, BenTokens.navy, BenTokens.ink],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .18 : .06),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                if (_selectedIndex == 1 && _mapSearchActive) ...[
                  const SizedBox(width: 8),
                  const BENSearchIcon(size:20,color:BenTokens.white,accentColor:BenTokens.cyan),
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
                    icon: const Icon(Icons.arrow_forward_rounded, color: BenTokens.cyan, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Aramayı kapat',
                    onPressed: _closeMapPlaceSearch,
                    visualDensity: VisualDensity.compact,
                    splashRadius: 20,
                    icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 19),
                  ),
                ] else ...[
                  const SizedBox(width: 6),
                  const BENBrandHeader(),
                  const Spacer(),
                  if (showNotifications)
                    _topAction(
                      BenHeaderActionType.notifications,
                      _openNotifications,
                    ),
                  if (showSearch)
                    _topAction(
                      BenHeaderActionType.search,
                      _selectedIndex == 1
                          ? _openMapPlaceSearch
                          : () => _showGlobalSearch(context),
                    ),
                        if (showMenu)
                    _topAction(BenHeaderActionType.more, () => _showGlobalMenu(context)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topAction(BenHeaderActionType type, VoidCallback onTap) {
    final action = BenHeaderAction(type: type, onTap: onTap);
    final badgeCount = switch (type) {
      BenHeaderActionType.notifications => _unreadNotifications,
      _ => 0,
    };
    if (badgeCount <= 0) return action;
    final label = badgeCount > 99 ? '99+' : '$badgeCount';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        action,
        Positioned(
          right: -3,
          top: -4,
          child: Container(
            constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: BenTokens.danger,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: BenTokens.night, width: 1.2),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showGlobalSearch(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GlobalSearchScreen(
          socialRepository: widget.dependencies.social,
          trustRepository: widget.dependencies.trust,
          memoryRepository: widget.dependencies.memories,
          discoverySearch: widget.dependencies.discoverySearch,
          mediaRepository: widget.dependencies.media,
          connectRepository: widget.dependencies.connect,
        ),
      ),
    );
  }

  void _showGlobalMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('Ayarlar'), onTap: () { Navigator.pop(sheetContext); Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsScreen(
                      trustRepository: widget.dependencies.trust,
                      connectRepository: widget.dependencies.connect,
                      identityRepository: widget.dependencies.auth,
                    ))); }),
            ListTile(
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('Gizlilik ve güvenlik'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TrustSafetyScreen(
                      repository: widget.dependencies.trust,
                      connectRepository: widget.dependencies.connect,
                    ),
                  ),
                );
              },
            ),
            ListTile(leading: const Icon(Icons.logout_rounded), title: const Text('Çıkış yap'), onTap: () { Navigator.pop(sheetContext); widget.onLogout(); }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _createNavigationItem() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Semantics(
        button: true,
        label: 'Yeni anı oluştur',
        hint: 'Anı, Story veya canlı yayın oluşturma seçeneklerini açar.',
        onTap: _openMemoryMenu,
        child: ExcludeSemantics(
          child: Center(
            child: GestureDetector(
              onTap: _openMemoryMenu,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      BenTokens.cyanSoft,
                      BenTokens.cyanBright,
                      BenTokens.cyanDeep,
                    ],
                  ),
                  border: Border.all(
                    color: BenTokens.cyanSoft.withValues(alpha: .72),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: BenTokens.cyan.withValues(
                        alpha: dark ? .32 : .22,
                      ),
                      blurRadius: 22,
                      spreadRadius: 1.5,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .34),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: BenTokens.ink,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navigationItem(BENNavIconType type, String label, int index) {
    final selected = _selectedIndex == index;
    final unreadMessages = type == BENNavIconType.messages ? _unreadMessages : 0;
    final semanticsLabel = unreadMessages > 0
        ? '$label, $unreadMessages okunmamış mesaj'
        : label;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final selectedColor = BenTokens.cyan;
    final mutedColor = dark
        ? Colors.white.withValues(alpha: .48)
        : Colors.black.withValues(alpha: .42);

    void activate() {
      if (type == BENNavIconType.create) {
        _openMemoryMenu();
        return;
      }
      if (_selectedIndex == index || !mounted) return;
      if (index == 3) unawaited(_loadUnreadMessages());
      if (index != 1 && _mapSearchActive) _closeMapPlaceSearch();
      setState(() {
        if (index != 1) _mapSearchActive = false;
        _selectedIndex = index;
        if (index == 1 || index == 4) _mapInitialized = true;
      });
      BENNavigationBridge.select(index);
    }

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: semanticsLabel,
        hint: selected ? 'Seçili sekme.' : '$label sekmesini açar.',
        onTap: activate,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: activate,
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: selected ? 48 : 42,
                    height: 31,
                    decoration: selected
                        ? BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                BenTokens.cyanDeep.withValues(alpha: .20),
                                BenTokens.cyan.withValues(alpha: .13),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: BenTokens.cyan.withValues(alpha: .26),
                            ),
                          )
                        : null,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Center(
                          child: BENNavIcon(
                            type: type,
                            selected: selected,
                            size: 24,
                          ),
                        ),
                        if (unreadMessages > 0)
                          Positioned(
                            right: -5,
                            top: -4,
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 15,
                                minHeight: 15,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: BenTokens.danger,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: BenTokens.night,
                                  width: 1.2,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                unreadMessages > 99 ? '99+' : '$unreadMessages',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 8,
                                  height: 1,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: selected ? selectedColor : mutedColor,
                      fontWeight:
                          selected ? FontWeight.w900 : FontWeight.w600,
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
