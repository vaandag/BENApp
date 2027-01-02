import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_surface.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../features/memories/domain/memory_repository_contract.dart';
import '../features/memories/domain/local_memory_visibility.dart';
import '../features/memories/domain/memory_events.dart';
import '../core/events/app_event.dart';
import '../core/events/app_event_bus.dart';
import '../features/progression/domain/progression_preview.dart';
import '../features/progression/domain/progression_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/identity/domain/identity_repository_contract.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/world/domain/world_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import 'world_discovery_hub_screen.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../features/world/domain/world_map_featured_places_repository_contract.dart';
import '../features/world/domain/world_map_events_repository_contract.dart';
import '../core/theme/app_tokens.dart';
import '../widgets/ben_cosmic_backdrop.dart';
import '../widgets/ben_memory_tree.dart';
import '../widgets/ben_social_icons.dart';
import '../models/memory.dart';
import '../services/auth_service.dart';
import 'community_screen.dart';
import 'memory_detail_screen.dart';
import 'admin_control_center_screen.dart';
import 'trust_safety_screen.dart';
import 'user_search_screen.dart';

const _night = BenTokens.night;
const _panel = BenTokens.panel;
const _panelRaised = BenTokens.panel2;
const _line = BenTokens.line;
const _teal = BenTokens.cyan;
const _tealSoft = BenTokens.cyanSoft;
const _gold = BenTokens.gold;
const _white = BenTokens.white;
const _muted = BenTokens.muted;

class ProfileScreen extends StatefulWidget {
  final List<Memory> memories;
  final VoidCallback onLogout;
  final BenUser? currentUser;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenCollections;
  final Uint8List? mapPreviewImage;
  final bool useLiveMapBackground;
  final Future<bool> Function(Memory memory)? onDeleteMemory;
  final Future<void> Function()? onRefreshMemories;
  final AppEventBus eventBus;
  final MemoryRepositoryContract memoryRepository;
  final SocialRepositoryContract socialRepository;
  final TrustRepositoryContract trustRepository;
  final IdentityRepositoryContract identityRepository;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldRepositoryContract worldRepository;
  final ProgressionRepositoryContract progressionRepository;
  final int selectedSection;
  final ValueChanged<int> onSectionChanged;

  const ProfileScreen({
    super.key,
    required this.memories,
    required this.onLogout,
    this.currentUser,
    required this.onOpenMap,
    required this.onOpenNotifications,
    required this.onOpenCollections,
    this.mapPreviewImage,
    this.useLiveMapBackground = false,
    this.onDeleteMemory,
    this.onRefreshMemories,
    required this.eventBus,
    required this.memoryRepository,
    required this.socialRepository,
    required this.trustRepository,
    required this.identityRepository,
    required this.mediaRepository,
    required this.connectRepository,
    required this.worldRepository,
    required this.progressionRepository,
    required this.selectedSection,
    required this.onSectionChanged,
  });

  @override
  State<ProfileScreen> createState() => ProfileScreenState();
}

class ProfileScreenState extends State<ProfileScreen> {
  final GlobalKey<_ProfileExperienceState> _experienceKey =
      GlobalKey<_ProfileExperienceState>();

  void selectSection(int section) =>
      _experienceKey.currentState?.selectSection(section);

  void startEditing() => _experienceKey.currentState?.startEditing();

  Future<void> shareProfile() async {
    await _experienceKey.currentState?.shareProfile();
  }

  Future<void> showProfileOptions() async {
    await _experienceKey.currentState?.showProfileOptions();
  }
  int followers = 0;
  int followingCount = 0;
  late final MemoryRepositoryContract _memoryRepository;
  List<Memory> _remoteOwnMemories = const <Memory>[];
  bool _ownMemoriesLoaded = false;
  int _memoryLoadGeneration = 0;
  List<Memory> _likedMemories = const <Memory>[];
  int _likedLoadGeneration = 0;
  late final StreamSubscription<AppEvent> _coreEventSubscription;

  Future<void> _refreshProfileMemoryData() async {
    await widget.onRefreshMemories?.call();
    await _loadOwnMemories();
    await _loadLikedMemories();
  }

  void _onCoreEvent(AppEvent event) {
    final userId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    if (userId == null || userId <= 0) return;

    if (event is MemoryReactionChanged) {
      if (event.actorUserId == userId &&
          event.kind == MemoryReactionKind.like) {
        unawaited(_loadLikedMemories());
      }
      return;
    }

    if (event is MemoryLifecycleEvent && event.ownerUserId == userId) {
      unawaited(_loadOwnMemories());
    }
  }

  Future<void> _loadLikedMemories() async {
    final generation = ++_likedLoadGeneration;
    final userId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    if (userId == null || userId <= 0) {
      if (mounted && generation == _likedLoadGeneration) {
        setState(() => _likedMemories = const <Memory>[]);
      }
      return;
    }

    try {
      final memories = await _memoryRepository.list(
        scope: 'liked',
        limit: 100,
      );
      if (!mounted || generation != _likedLoadGeneration) return;
      setState(() {
        _likedMemories = memories
            .where((memory) => !memory.isExpired)
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      });
    } catch (_) {
      // Keep the last successful list when the network is temporarily unavailable.
    }
  }

  Future<void> _loadOwnMemories() async {
    final generation = ++_memoryLoadGeneration;
    final userId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    if (userId == null || userId <= 0) {
      if (mounted && generation == _memoryLoadGeneration) {
        setState(() => _ownMemoriesLoaded = true);
      }
      return;
    }
    try {
      final memories = await _memoryRepository.list(
        scope: 'discover',
        userId: userId,
        limit: 100,
      );
      if (!mounted || generation != _memoryLoadGeneration) return;
      setState(() {
        _remoteOwnMemories = memories
            .where((memory) => !memory.isExpired)
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _ownMemoriesLoaded = true;
      });
    } catch (_) {
      if (mounted && generation == _memoryLoadGeneration) {
        setState(() => _ownMemoriesLoaded = true);
      }
    }
  }

  List<Memory> get _profileMemories {
    final userId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    if (!_ownMemoriesLoaded) {
      return widget.memories
          .where((memory) =>
              !memory.isExpired &&
              (memory.ownerId == null || memory.ownerId == userId))
          .toList();
    }
    final byId = <String, Memory>{};
    for (final memory in widget.memories) {
      if (!memory.isExpired && memory.ownerId == null) {
        byId[memory.id] = memory;
      }
    }
    for (final memory in _remoteOwnMemories) {
      byId[memory.id] = memory;
    }
    return byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  late final SocialRepositoryContract _socialRepository;

  @override
  void initState() {
    super.initState();
    _socialRepository = widget.socialRepository;
    _memoryRepository = widget.memoryRepository;
    _loadSocial();
    _loadOwnMemories();
    _loadLikedMemories();
    _coreEventSubscription = widget.eventBus.stream.listen(_onCoreEvent);
  }

  Future<void> _loadSocial() async {
    final userId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    if (userId == null || userId <= 0) return;

    try {
      final data = await _socialRepository.getUser(
        userId,
        viewerId: userId,
      );
      if (!mounted) return;
      setState(() {
        followers = int.tryParse('${data['followers'] ?? 0}') ?? 0;
        followingCount = int.tryParse('${data['following'] ?? 0}') ?? 0;
      });
    } catch (_) {
      // Profil arayüzü çevrimdışıyken de kullanılabilir.
    }
  }

  @override
  void dispose() {
    _coreEventSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ProfileExperience(
      key: _experienceKey,
      memories: _profileMemories,
      likedMemories: _likedMemories,
      memoryRepository: widget.memoryRepository,
      socialRepository: widget.socialRepository,
      trustRepository: widget.trustRepository,
      identityRepository: widget.identityRepository,
      mediaRepository: widget.mediaRepository,
      connectRepository: widget.connectRepository,
      worldRepository: widget.worldRepository,
      progressionRepository: widget.progressionRepository,
      selectedSection: widget.selectedSection,
      onSectionChanged: widget.onSectionChanged,
      followers: followers,
      followingCount: followingCount,
      onLogout: widget.onLogout,
      username: widget.currentUser?.username ??
          AuthService.currentUser?.username ??
          'Bican',
      currentUserId: widget.currentUser?.id ?? AuthService.currentUser?.id,
      onOpenMap: widget.onOpenMap,
      onOpenNotifications: widget.onOpenNotifications,
      onOpenCollections: widget.onOpenCollections,
      mapPreviewImage: widget.mapPreviewImage,
      useLiveMapBackground: widget.useLiveMapBackground,
      onDeleteMemory: widget.onDeleteMemory,
      onRefreshMemories: _refreshProfileMemoryData,
    );
  }
}

class _ProfileExperience extends StatefulWidget {
  final List<Memory> memories;
  final List<Memory> likedMemories;
  final MemoryRepositoryContract memoryRepository;
  final SocialRepositoryContract socialRepository;
  final TrustRepositoryContract trustRepository;
  final IdentityRepositoryContract identityRepository;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldRepositoryContract worldRepository;
  final ProgressionRepositoryContract progressionRepository;
  final int selectedSection;
  final ValueChanged<int> onSectionChanged;
  final int followers;
  final int followingCount;
  final VoidCallback onLogout;
  final String username;
  final int? currentUserId;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenCollections;
  final Uint8List? mapPreviewImage;
  final bool useLiveMapBackground;
  final Future<bool> Function(Memory memory)? onDeleteMemory;
  final Future<void> Function()? onRefreshMemories;

  const _ProfileExperience({
    super.key,
    required this.memories,
    required this.likedMemories,
    required this.memoryRepository,
    required this.socialRepository,
    required this.trustRepository,
    required this.identityRepository,
    required this.mediaRepository,
    required this.connectRepository,
    required this.worldRepository,
    required this.progressionRepository,
    required this.selectedSection,
    required this.onSectionChanged,
    required this.followers,
    required this.followingCount,
    required this.onLogout,
    required this.username,
    required this.currentUserId,
    required this.onOpenMap,
    required this.onOpenNotifications,
    required this.onOpenCollections,
    this.mapPreviewImage,
    this.useLiveMapBackground = false,
    this.onDeleteMemory,
    this.onRefreshMemories,
  });

  @override
  State<_ProfileExperience> createState() => _ProfileExperienceState();
}

class _ProfileExperienceState extends State<_ProfileExperience> {
  final ImagePicker _picker = ImagePicker();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  String _name = '';
  bool _editing = false;
  bool _isAdmin = false;
  bool _saving = false;
  String _avatarPath = '';
  String _bio = '';
  String _bioFont = 'default';
  int _bioColor = 0xFFF4F4F4;

  void selectSection(int section) {
    if (section < 0 || section > 2 || section == widget.selectedSection) return;
    widget.onSectionChanged(section);
  }

  void startEditing() {
    if (mounted) setState(() => _editing = true);
  }

  Future<void> shareProfile() => _showProfileShareSheet();

  Future<void> showProfileOptions() => _showProfileOptions();

  @override
  void initState() {
    super.initState();
    _syncUser();
    _loadAdminStatus();
  }

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  Future<void> _loadAdminStatus() async {
    try {
      final isAdmin = await widget.trustRepository.isCurrentUserAdmin();
      if (mounted && isAdmin != _isAdmin) {
        setState(() => _isAdmin = isAdmin);
      }
    } catch (_) {
      // Yönetici girişi doğrulanamazsa yönetim bağlantısı gösterilmez.
    }
  }

  void _syncUser() {
    final user = AuthService.currentUser;
    _name = user?.username ?? widget.username;
    _avatarPath = user?.avatarUrl ?? '';
    _bio = user?.bio ?? 'Anılar biriktikçe büyüyen kendi dünyam. 🌍';
    _bioFont = user?.bioFont ?? 'default';
    _bioColor = user?.bioColor ?? 0xFFF4F4F4;
  }

  List<Memory> get _personalMemories =>
      LocalMemoryVisibility.ownedByAccount(
        memories: widget.memories,
        userId: widget.currentUserId,
      )..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<Memory> get _pins => _personalMemories.where((memory) {
    if (!memory.hasLocation ||
        !memory.latitude!.isFinite ||
        !memory.longitude!.isFinite ||
        memory.latitude!.abs() > 90 ||
        memory.longitude!.abs() > 180) {
      return false;
    }
    // The profile receives the discover feed too. Only account-owned pins
    // belong on this private map; drafts are saved with their owner ID.
    return memory.ownerId == widget.currentUserId;
  }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<_RouteGroup> get _routes {
    final groups = <String, List<Memory>>{};
    for (final memory in _pins) {
      final date = memory.createdAt;
      final key = '${date.year}-${date.month}-${date.day}';
      groups.putIfAbsent(key, () => <Memory>[]).add(memory);
    }
    return groups.entries
        .map((entry) => _RouteGroup(dateKey: entry.key, memories: entry.value))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  TextStyle _bioStyle({double size = 13}) {
    final family = switch (_bioFont) {
      'serif' => 'serif',
      'mono' => 'monospace',
      _ => null,
    };
    return TextStyle(
      fontSize: size,
      height: 1.35,
      fontWeight: _bioFont == 'bold' ? FontWeight.w800 : FontWeight.w500,
      fontFamily: family,
      color: Color(_bioColor),
    );
  }

  Future<void> _pickAvatar(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 1200,
      );
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final avatars = Directory('${dir.path}/ben_avatars');
      if (!await avatars.exists()) {
        await avatars.create(recursive: true);
      }
      final target =
          File('${avatars.path}/avatar_${AuthService.currentUser?.id ?? 0}.jpg');
      await File(picked.path).copy(target.path);
      if (!mounted) return;
      setState(() => _avatarPath = target.path);
      _snack('Profil fotoğrafı hazır. Kaydetmeyi unutma.');
    } catch (_) {
      _snack('Fotoğraf seçilemedi.');
    }
  }

  Future<void> _showPhotoOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: _panel,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Profil fotoğrafı',
                  style: TextStyle(
                    color: _white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: _teal),
                title: const Text('Galeriden seç', style: TextStyle(color: _white)),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickAvatar(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, color: _teal),
                title: const Text('Şimdi fotoğraf çek', style: TextStyle(color: _white)),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickAvatar(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showBioEditor() async {
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _BioEditorPage(
          initialBio: _bio,
          initialFont: _bioFont,
          initialColor: _bioColor,
        ),
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      _bio = '${result['bio'] ?? ''}';
      _bioFont = '${result['font'] ?? 'default'}';
      _bioColor = result['color'] is int
          ? result['color'] as int
          : int.tryParse('${result['color']}') ?? _bioColor;
    });
  }

  Future<void> _saveProfile() async {
    final user = AuthService.currentUser;
    if (user == null) {
      _snack('Profil kaydetmek için yeniden giriş yapmalısın.');
      return;
    }
    final username = _name.trim();
    if (username.length < 3) {
      _snack('Kullanıcı adı en az 3 karakter.');
      return;
    }

    setState(() => _saving = true);
    try {
      var avatarUrl = _avatarPath;
      if (avatarUrl.isNotEmpty && !avatarUrl.startsWith('http')) {
        final file = File(avatarUrl);
        if (await file.exists()) {
          avatarUrl = await widget.mediaRepository.uploadAvatar(
            filePath: avatarUrl,
          );
        }
      }
      final userData = await widget.socialRepository.updateOwnProfile(
        username: username,
        bio: _bio,
        avatarUrl: avatarUrl,
        bioFont: _bioFont,
        bioColor: _bioColor,
      );
      final updatedUser = BenUser.fromJson(userData);
      await widget.identityRepository.updateCachedUser(updatedUser);
      _avatarPath = updatedUser.avatarUrl.isNotEmpty
          ? updatedUser.avatarUrl
          : avatarUrl;
      if (!mounted) return;
      setState(() {
        _editing = false;
        _saving = false;
        _syncUserFromForm(username, avatarUrl);
      });
      _snack('Profil güncellendi.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e.toString().replaceFirst('ApiException: ', ''));
    }
  }

  void _syncUserFromForm(String username, String avatarUrl) {
    _name = username;
    _avatarPath = AuthService.currentUser?.avatarUrl ?? avatarUrl;
    // Keep the just-edited biography visible even if the response omits fields.
  }

  Future<void> _showProfileShareSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: _panel,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Profili paylaş',
                  style: TextStyle(
                    color: _white,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.ios_share_rounded, color: _teal),
                title: const Text('Profili paylaş', style: TextStyle(color: _white)),
                subtitle: Text('@$_name', style: const TextStyle(color: _muted)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await SharePlus.instance.share(
                    ShareParams(text: 'BEN profili: @$_name\n$_bio'),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: _teal),
                title: const Text('Kullanıcı adını kopyala', style: TextStyle(color: _white)),
                subtitle: Text('@$_name', style: const TextStyle(color: _muted)),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: '@$_name'));
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  _snack('Kullanıcı adı kopyalandı.');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showProfileOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (sheetContext) => Stack(
        children: [
          const Positioned.fill(child: BenCosmicBackdrop(dark: true)),
          SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Profil ayarları',
                style: TextStyle(
                  color: _white,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.groups_2_outlined, color: _teal),
                title: const Text('Topluluk', style: TextStyle(color: _white)),
                subtitle: const Text(
                  'BEN topluluğunu keşfet',
                  style: TextStyle(color: _muted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CommunityScreen(
                        worldRepository: widget.worldRepository,
                        connectRepository: widget.connectRepository,
                        socialRepository: widget.socialRepository,
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.travel_explore_rounded, color: _teal),
                title: const Text('BEN WORLD Keşif', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
                subtitle: const Text(
                  'Bölgeler · mekânlar · paylaşılan listeler · görevler',
                  style: TextStyle(color: _muted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  final WorldDiscoveryRepositoryContract? discoveryRepository =
                      widget.worldRepository is WorldDiscoveryRepositoryContract
                          ? widget.worldRepository as WorldDiscoveryRepositoryContract
                          : null;
                  if (discoveryRepository == null) {
                    _snack('BEN WORLD keşif hizmeti şu anda kullanılamıyor.');
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WorldDiscoveryHubScreen(
                        worldRepository: widget.worldRepository,
                        discoveryRepository: discoveryRepository,
                      ),
                    ),
                  );
                },
              ),
              if (_isAdmin)
                ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                  leading: const Icon(Icons.admin_panel_settings_outlined, color: _gold),
                  title: const Text('BEN Yönetim Merkezi', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
                  subtitle: const Text('Harita kampanyaları · moderasyon · duyurular', style: TextStyle(color: _muted)),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AdminControlCenterScreen(
                          trustRepository: widget.trustRepository,
                          connectRepository: widget.connectRepository,
                          placeSearchRepository: widget.worldRepository is WorldPlaceSearchRepositoryContract
                              ? widget.worldRepository as WorldPlaceSearchRepositoryContract
                              : null,
                          featuredPlacesRepository: widget.worldRepository is WorldMapFeaturedPlacesRepositoryContract
                              ? widget.worldRepository as WorldMapFeaturedPlacesRepositoryContract
                              : null,
                          worldEventsRepository: widget.worldRepository is WorldMapEventsRepositoryContract
                              ? widget.worldRepository as WorldMapEventsRepositoryContract
                              : null,
                          growthRepository: widget.worldRepository is WorldDiscoveryRepositoryContract
                              ? widget.worldRepository as WorldDiscoveryRepositoryContract
                              : null,
                        ),
                      ),
                    );
                  },
                ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.fingerprint_rounded, color: _teal),
                title: const Text('Hesap ID', style: TextStyle(color: _white)),
                subtitle: Text(
                  widget.currentUserId != null && widget.currentUserId! > 0
                      ? '${widget.currentUserId}'
                      : 'Henüz alınamadı',
                  style: const TextStyle(color: _muted),
                ),
                trailing: const Icon(Icons.copy_rounded, color: _teal),
                onTap: () async {
                  final id = widget.currentUserId;
                  if (id == null || id <= 0) {
                    _snack('Hesap ID bilgisi bulunamadı. Yeniden giriş yapmayı dene.');
                    return;
                  }
                  await Clipboard.setData(ClipboardData(text: id.toString()));
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  _snack('Hesap ID kopyalandı: $id');
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.edit_outlined, color: _teal),
                title: const Text('Profili düzenle', style: TextStyle(color: _white)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setState(() => _editing = true);
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.workspace_premium_outlined, color: _gold),
                title: const Text('Rozetlerim', style: TextStyle(color: _white)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showBadges();
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.shield_outlined, color: _teal),
                title: const Text('Güvenlik ve gizlilik', style: TextStyle(color: _white)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TrustSafetyScreen(
                        repository: widget.trustRepository,
                        connectRepository: widget.connectRepository,
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.delete_forever_outlined, color: BenTokens.redBright),
                title: const Text('Hesabımı sil', style: TextStyle(color: BenTokens.redBright)),
                subtitle: const Text(
                  'Hesabını ve ilişkili verilerini kalıcı olarak kaldır',
                  style: TextStyle(color: _muted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _deleteAccount();
                },
              ),
              ListTile(
                tileColor: BenTokens.profileOverlaySurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: _teal.withValues(alpha: .10)),
                ),
                leading: const Icon(Icons.logout_rounded, color: BenTokens.redBright),
                title: const Text('Çıkış yap', style: TextStyle(color: _white)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      backgroundColor: _panel,
                      title: const Text('Çıkış yapılsın mı?', style: TextStyle(color: _white)),
                      content: const Text(
                        'BEN hesabından çıkış yapacaksın.',
                        style: TextStyle(color: _muted),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Vazgeç'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Çıkış yap'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) widget.onLogout();
                },
              ),
              ],
            ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccount() async {
    final passwordController = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: const Text(
          'BEN hesabını sil',
          style: TextStyle(color: _white, fontWeight: FontWeight.w900),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Hesabın, anıların, yorumların, mesajların ve takip bağlantıların kalıcı olarak silinecek. Bu işlem geri alınamaz.',
              style: TextStyle(color: _muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: passwordController,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Hesap şifren',
                hintText: 'Silme işlemini doğrulamak için şifreni gir',
              ),
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) {
                  Navigator.pop(dialogContext, value);
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: BenTokens.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final value = passwordController.text;
              if (value.trim().isNotEmpty) {
                Navigator.pop(dialogContext, value);
              }
            },
            child: const Text('Hesabımı kalıcı sil'),
          ),
        ],
      ),
    );
    passwordController.dispose();
    if (password == null || password.isEmpty || !mounted) return;

    try {
      await widget.identityRepository.deleteAccount(password: password);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hesabın ve ilişkili verilerin silindi.')),
      );
      widget.onLogout();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Hesap silinemedi: $error')),
      );
    }
  }

  Future<void> _showConnections({required bool showFollowers}) async {
    final userId = widget.currentUserId;
    if (userId == null || userId <= 0) {
      _snack('Takip listesi için hesap bilgisi alınamadı.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ProfileConnectionsSheet(
        userId: userId,
        showFollowers: showFollowers,
        repository: widget.socialRepository,
        trustRepository: widget.trustRepository,
        memoryRepository: widget.memoryRepository,
        mediaRepository: widget.mediaRepository,
        connectRepository: widget.connectRepository,
        discoveryRepository: widget.worldRepository is WorldDiscoveryRepositoryContract
            ? widget.worldRepository as WorldDiscoveryRepositoryContract
            : null,
      ),
    );
  }

  Future<void> _showBadges() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _panel,
      builder: (_) => SizedBox(
        height: 560,
        child: _BadgesTab(repository: widget.progressionRepository),
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message),
        ),
      );
  }

  ImageProvider? _avatarProvider() {
    final path = _avatarPath;
    if (path.isNotEmpty && path.startsWith('http')) {
      return NetworkImage(path);
    }
    if (path.isNotEmpty && File(path).existsSync()) {
      return FileImage(File(path));
    }
    return null;
  }

  Widget _avatar({double size = 46}) {
    final provider = _avatarProvider();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: _teal.withValues(alpha: .72), width: 1.6),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BenTokens.panel2, BenTokens.ink],
        ),
        image: provider == null
            ? null
            : DecorationImage(image: provider, fit: BoxFit.cover),
      ),
      child: provider == null
          ? Icon(Icons.person_rounded, size: size * .55, color: _teal)
          : null,
    );
  }

  Widget _profileIdentityCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BenTokens.panel2, BenTokens.panel, BenTokens.night2],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: BenTokens.white.withValues(alpha: .07),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _showPhotoOptions,
                child: _avatar(size: 54),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _editing ? 'Profili düzenliyorsun' : _name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${_name.toLowerCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _tealSoft,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              _profileMiniAction(
                icon: Icons.edit_outlined,
                tooltip: 'Profili düzenle',
                onTap: () => setState(() => _editing = true),
              ),
              const SizedBox(width: 6),
              _profileMiniAction(
                icon: Icons.tune_rounded,
                tooltip: 'Profil ayarları',
                onTap: _showProfileOptions,
              ),
            ],
          ),
          if (_bio.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _bio,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _bioStyle(size: 12),
            ),
          ],
          if (_editing)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _showBioEditor,
                icon: const Icon(Icons.edit_note_rounded, size: 16),
                label: const Text('Bioyu düzenle'),
                style: TextButton.styleFrom(
                  foregroundColor: _tealSoft,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _profileMiniAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          foregroundColor: _tealSoft,
          backgroundColor: _teal.withValues(alpha: .075),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: BorderSide(
              color: _teal.withValues(alpha: .14),
            ),
          ),
        ),
        icon: Icon(icon, size: 18),
      ),
    );
  }

  Future<void> _refreshProfileMemories() async {
    await widget.onRefreshMemories?.call();
  }

  Future<void> _showMemory(Memory memory) async {
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MemoryDetailScreen(
          memory: memory,
          onDelete: widget.onDeleteMemory,
          onRefresh: _refreshProfileMemories,
          socialRepository: widget.socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: widget.memoryRepository,
          connectRepository: widget.connectRepository,
          trustRepository: widget.trustRepository,
        ),
      ),
    );
    if (deleted == true && mounted) await widget.onRefreshMemories?.call();
  }

  Future<void> _showMemoryGroup(String title, List<Memory> memories) async {
    if (memories.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _MemoryGroupSheet(
        title: title,
        memories: memories,
        mediaRepository: widget.mediaRepository,
        onOpen: (memory) {
          Navigator.pop(sheetContext);
          _showMemory(memory);
        },
      ),
    );
  }

  List<_RouteGroup> _makeRoutes() => _routes;

  @override
  Widget build(BuildContext context) {
    final pins = _pins;
    final routes = _makeRoutes();
    final storyMemories =
        _personalMemories.where((memory) => memory.isStory).toList();
    final permanentMemories =
        _personalMemories.where((memory) => !memory.isStory).toList();
    return Stack(
        fit: StackFit.expand,
        children: [
          if (!widget.useLiveMapBackground)
            const Positioned.fill(
              child: ColoredBox(color: _night),
            ),
          if (!widget.useLiveMapBackground)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenMap,
                child: widget.mapPreviewImage != null
                    ? Image.memory(
                        widget.mapPreviewImage!,
                        fit: BoxFit.cover,
                        alignment: Alignment.center,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.high,
                      )
                    : DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              BenTokens.panel2,
                              BenTokens.night,
                              BenTokens.panel,
                            ],
                          ),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.public_rounded, size: 42, color: _teal),
                              const SizedBox(height: 10),
                              const Text(
                                '3D BEN DÜNYASI',
                                style: TextStyle(color: _white, fontWeight: FontWeight.w900, letterSpacing: 1.1),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                pins.isEmpty ? 'Konumlu anıların burada görünecek' : '${pins.length} konumlu anın',
                                style: const TextStyle(color: _muted, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          Positioned(
            left: 46,
            right: 24,
            top: 14,
            child: _ProfileMapLegend(
              pinCount: pins.length,
            ),
          ),
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: .43,
            minChildSize: .34,
            maxChildSize: .94,
            snap: true,
            snapSizes: const [.43, .68, .94],
            builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      BenTokens.panel2,
                      BenTokens.panel,
                      BenTokens.night2,
                    ],
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border.all(color: _teal.withValues(alpha: .18), width: .8),
                  boxShadow: const [
                    BoxShadow(
                      color: BenTokens.scrimShadow,
                      blurRadius: 28,
                      offset: Offset(0, -8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const _MapAtmosphere(),
                      SingleChildScrollView(
                    controller: scrollController,
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 52,
                            height: 5,
                            decoration: BoxDecoration(
                              color: _teal.withValues(alpha: .65),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _profileIdentityCard(),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'KİŞİSEL DÜNYAN',
                                    style: TextStyle(
                                      color: _tealSoft,
                                      fontSize: 10,
                                      letterSpacing: 1.25,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Anıların ve izlerin',
                                    style: TextStyle(
                                      color: _white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton.icon(
                              onPressed: widget.onOpenMap,
                              icon: const Icon(Icons.map_outlined, size: 15),
                              label: const Text('Haritada aç'),
                              style: TextButton.styleFrom(
                                foregroundColor: _teal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                minimumSize: const Size(0, 34),
                                textStyle: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_editing) ...[
                          _ProfileEditPanel(
                            name: _name,
                            bio: _bio,
                            saving: _saving,
                            onNameChanged: (value) => setState(() => _name = value),
                            onEditBio: _showBioEditor,
                            onPhoto: _showPhotoOptions,
                            onSave: _saveProfile,
                            onCancel: () {
                              setState(() {
                                _editing = false;
                                _syncUser();
                              });
                            },
                          ),
                          const SizedBox(height: 16),
                        ],
                        _StatsPanel(
                          items: [
                            _ProfileMetric(
                              '${_personalMemories.length}',
                              'ANILAR',
                              onTap: () => _showMemoryGroup(
                                'Tüm anılarım',
                                _personalMemories,
                              ),
                            ),
                            _ProfileMetric(
                              '${pins.length}',
                              'KONUM',
                              onTap: widget.onOpenMap,
                            ),
                            _ProfileMetric(
                              '${widget.followers}',
                              'TAKİPÇİ',
                              onTap: () => _showConnections(showFollowers: true),
                            ),
                            _ProfileMetric(
                              '${widget.followingCount}',
                              'TAKİP',
                              onTap: () => _showConnections(showFollowers: false),
                            ),
                          ],
                        ),

                        if (widget.selectedSection == 0) ...[

                        const SizedBox(height: 12),
                        _MemoryTypeSummary(
                          storyCount: storyMemories.length,
                          permanentCount: permanentMemories.length,
                          onStoriesTap: () => _showMemoryGroup(
                            'Story arşivim',
                            storyMemories,
                          ),
                          onPermanentTap: () => _showMemoryGroup(
                            'Kalıcı anılarım',
                            permanentMemories,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _CompactProfileAction(
                                icon: const BENDartIcon(
                                  size: 21,
                                  active: true,
                                  color: BenTokens.cyanBright,
                                ),
                                title: 'Beğendiklerim',
                                detail: '${widget.likedMemories.length} kayıt · Gizli',
                                onTap: () {
                                  if (widget.likedMemories.isEmpty) {
                                    _snack('Henüz beğendiğin bir paylaşım yok.');
                                  } else {
                                    _showMemoryGroup(
                                      'Beğendiklerim',
                                      widget.likedMemories,
                                    );
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _CompactProfileAction(
                                icon: const Icon(
                                  Icons.collections_bookmark_outlined,
                                  size: 20,
                                  color: BenTokens.cyanBright,
                                ),
                                title: 'Koleksiyonlar',
                                detail: 'Anılarını düzenle',
                                onTap: widget.onOpenCollections,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        BenMemoryTreeSection(
                          memories: permanentMemories,
                          mediaRepository: widget.mediaRepository,
                          onOpenMemory: _showMemory,
                          onOpenMap: widget.onOpenMap,
                          progressionRepository: widget.progressionRepository,
                        ),
                        ],
                        if (widget.selectedSection == 1) ...[
                        const SizedBox(height: 23),
                        _SectionHeading(
                          title: 'Anı rotaları',
                          icon: Icons.flight_takeoff_rounded,
                          count: '${routes.length}',
                        ),
                        const SizedBox(height: 12),
                        if (routes.isEmpty)
                          const _EmptyFeature(
                            icon: Icons.route_outlined,
                            title: 'Rotan henüz oluşmadı',
                            subtitle: 'Konum eklediğin anılar burada tarihe göre gruplanır.',
                          )
                        else
                          SizedBox(
                            height: 176,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: routes.length > 8 ? 8 : routes.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 12),
                              itemBuilder: (context, index) {
                                final route = routes[index];
                                return _RouteCard(
                                  route: route,
                                  mediaRepository: widget.mediaRepository,
                                  onTap: () => _showMemoryGroup(
                                    'Anı rotası • ${_formatDate(route.date)}',
                                    route.memories,
                                  ),
                                );
                              },
                            ),
                          ),
                        const SizedBox(height: 22),
                        _SectionHeading(
                          title: 'Harita pinleri',
                          icon: Icons.location_on_rounded,
                          count: '${pins.length}',
                        ),
                        const SizedBox(height: 12),
                        if (pins.isEmpty)
                          const _EmptyFeature(
                            icon: Icons.location_searching_rounded,
                            title: 'Haritanda henüz pin yok',
                            subtitle: 'Bir anıya konum eklediğinde burada görebileceksin.',
                          )
                        else
                          SizedBox(
                            height: 137,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: pins.length > 10 ? 10 : pins.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 10),
                              itemBuilder: (context, index) {
                                final memory = pins[index];
                                return _PinCard(
                                  memory: memory,
                                  mediaRepository: widget.mediaRepository,
                                  onTap: () => _showMemory(memory),
                                );
                              },
                            ),
                          ),
                        ],
                        if (widget.selectedSection == 2) ...[
                        const SizedBox(height: 23),
                        _SectionHeading(
                          title: 'Rozetler',
                          icon: Icons.workspace_premium_rounded,
                          count: 'GÖR',
                          onTap: _showBadges,
                        ),
                        const SizedBox(height: 11),
                        _BadgePreview(onTap: _showBadges, repository: widget.progressionRepository),
                        ],
                        const SizedBox(height: 18),
                        Align(
                          alignment: Alignment.center,
                          child: TextButton.icon(
                            onPressed: _showProfileShareSheet,
                            icon: const Icon(Icons.ios_share_rounded, size: 17),
                            label: const Text('Profili paylaş'),
                            style: TextButton.styleFrom(foregroundColor: _tealSoft),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      );
  }
}


class _MapAtmosphere extends StatelessWidget {
  const _MapAtmosphere();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _night.withValues(alpha: .17),
                  _night.withValues(alpha: .07),
                  _night.withValues(alpha: .13),
                  _night.withValues(alpha: .34),
                ],
                stops: const [0, .28, .62, 1],
              ),
            ),
          ),
          const CustomPaint(
            painter: _CosmicAtmospherePainter(),
            child: SizedBox.expand(),
          ),
        ],
      ),
    );
  }
}

/// Subtle cosmic texture for the live map: dust, distant nebula glow and
/// orbital arcs. Kept deliberately low-contrast so pins and profile content
/// remain the visual focus.
class _CosmicAtmospherePainter extends CustomPainter {
  const _CosmicAtmospherePainter();

  static const _stars = <(double, double, double, double)>[
    (.08, .12, 1.0, .34), (.19, .22, .7, .25), (.34, .09, .8, .22),
    (.47, .18, 1.1, .28), (.62, .08, .7, .24), (.79, .17, 1.0, .30),
    (.91, .10, .7, .24), (.13, .39, .8, .22), (.29, .48, 1.0, .20),
    (.43, .37, .7, .25), (.72, .42, .9, .22), (.88, .53, .8, .20),
    (.07, .66, .7, .18), (.24, .76, .9, .20), (.57, .69, .8, .18),
    (.83, .79, 1.0, .20), (.94, .68, .7, .18), (.39, .88, .7, .16),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final nebulae = [
      (Offset(size.width * .18, size.height * .24), size.width * .43,
          BenTokens.cyanDeep.withValues(alpha: .075)),
      (Offset(size.width * .86, size.height * .47), size.width * .38,
          BenTokens.cyanDeep.withValues(alpha: .055)),
      (Offset(size.width * .58, size.height * .82), size.width * .32,
          BenTokens.gold.withValues(alpha: .035)),
    ];

    for (final nebula in nebulae) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [nebula.$3, nebula.$3.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: nebula.$1, radius: nebula.$2));
      canvas.drawCircle(nebula.$1, nebula.$2, paint);
    }

    final orbitPaint = Paint()
      ..color = BenTokens.cyanBright.withValues(alpha: .075)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final orbitGold = Paint()
      ..color = BenTokens.gold.withValues(alpha: .045)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;

    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .80, size.height * .28),
        width: size.width * 1.08,
        height: size.height * .30,
      ),
      2.95,
      2.12,
      false,
      orbitPaint,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .16, size.height * .56),
        width: size.width * .86,
        height: size.height * .24,
      ),
      5.18,
      1.72,
      false,
      orbitGold,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .72, size.height * .73),
        width: size.width * .72,
        height: size.height * .19,
      ),
      3.35,
      1.45,
      false,
      orbitPaint,
    );

    for (final star in _stars) {
      final center = Offset(size.width * star.$1, size.height * star.$2);
      final radius = star.$3;
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: star.$4);
      canvas.drawCircle(center, radius, paint);
      if (radius > .95) {
        final glint = Paint()
          ..color = BenTokens.cyanBright.withValues(alpha: star.$4 * .38)
          ..strokeWidth = .55
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(center.dx - radius * 2.1, center.dy),
          Offset(center.dx + radius * 2.1, center.dy),
          glint,
        );
        canvas.drawLine(
          Offset(center.dx, center.dy - radius * 2.1),
          Offset(center.dx, center.dy + radius * 2.1),
          glint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CosmicAtmospherePainter oldDelegate) => false;
}

class _ProfileMapLegend extends StatelessWidget {
  final int pinCount;

  const _ProfileMapLegend({required this.pinCount});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Kişisel harita, $pinCount konumlu anı',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: BenTokens.ink.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: _gold.withValues(alpha: .38)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .24),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.person_pin_circle_rounded,
              color: BenTokens.gold,
              size: 15,
            ),
            const SizedBox(width: 7),
            const Text(
              'KİŞİSEL HARİTA',
              style: TextStyle(
                color: BenTokens.white,
                fontSize: 9,
                letterSpacing: .65,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: BenTokens.gold.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '$pinCount pin',
                style: const TextStyle(
                  color: BenTokens.goldBright,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactProfileAction extends StatelessWidget {
  const _CompactProfileAction({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final Widget icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: BenTokens.panel2.withValues(alpha: .72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: BenTokens.white.withValues(alpha: .065),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: BenTokens.cyan.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(child: icon),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileMetric {
  final String value;
  final String label;
  final VoidCallback? onTap;
  const _ProfileMetric(this.value, this.label, {this.onTap});
}

class _StatsPanel extends StatelessWidget {
  final List<_ProfileMetric> items;
  const _StatsPanel({required this.items});

  @override
  Widget build(BuildContext context) {
    return BenSurface(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 13),
      radius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
      customDecoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
        border: Border.all(
          color: BenTokens.white.withValues(alpha: .065),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(width: 1, height: 38, color: _line),
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: items[i].onTap,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            items[i].value,
                            style: const TextStyle(
                              color: _teal,
                              fontSize: 21,
                              height: 1.1,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          items[i].label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _tealSoft,
                            fontSize: 10,
                            letterSpacing: .35,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}


class _MemoryGroupSheet extends StatefulWidget {
  final String title;
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpen;

  const _MemoryGroupSheet({
    required this.title,
    required this.memories,
    required this.mediaRepository,
    required this.onOpen,
  });

  @override
  State<_MemoryGroupSheet> createState() => _MemoryGroupSheetState();
}

class _MemoryGroupSheetState extends State<_MemoryGroupSheet> {
  late final TextEditingController _searchController;
  String _query = '';
  bool _newestFirst = true;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Memory> get _filteredMemories {
    final query = _query.trim().toLowerCase();
    final result = widget.memories.where((memory) {
      if (query.isEmpty) return true;
      final searchable = [
        memory.title ?? '',
        memory.text ?? '',
        memory.type.name,
        memory.isStory ? 'story geçici' : 'kalıcı anı',
      ].join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList()
      ..sort((a, b) => _newestFirst
          ? b.createdAt.compareTo(a.createdAt)
          : a.createdAt.compareTo(b.createdAt));
    return result;
  }

  String _titleFor(Memory memory) {
    final title = memory.title?.trim() ?? '';
    if (title.isNotEmpty) return title;
    if (memory.hasText && memory.text!.trim().isNotEmpty) {
      final text = memory.text!.trim().replaceAll('\n', ' ');
      return text.length > 48 ? '${text.substring(0, 45)}…' : text;
    }
    return switch (memory.type) {
      MemoryType.photo => 'Fotoğraf anısı',
      MemoryType.video => 'Video anısı',
      MemoryType.text => 'Yazılı anı',
      MemoryType.music => 'Müzik anısı',
      MemoryType.location => 'Konum anısı',
    };
  }

  String _subtitleFor(Memory memory) {
    if (memory.hasText && memory.text!.trim().isNotEmpty) {
      final text = memory.text!.trim().replaceAll('\n', ' ');
      return text.length > 90 ? '${text.substring(0, 87)}…' : text;
    }
    return switch (memory.type) {
      MemoryType.photo => 'Fotoğraf',
      MemoryType.video => 'Video',
      MemoryType.text => 'Yazılı anı',
      MemoryType.music => 'Müzik',
      MemoryType.location => 'Konum',
    };
  }

  String _dateLabel(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final memories = _filteredMemories;
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * .82,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [BenTokens.panel2, BenTokens.panel, BenTokens.night],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: BenTokens.cyan.withValues(alpha: .20)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white30,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: BenTokens.cyan.withValues(alpha: .12),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: BenTokens.cyan.withValues(alpha: .28),
                      ),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_mosaic_rounded,
                      color: BenTokens.cyan,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: BenTokens.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${memories.length} / ${widget.memories.length} anı',
                          style: const TextStyle(
                            color: BenTokens.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Arşivi kapat',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                style: const TextStyle(
                  color: BenTokens.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: 'Anılarında ara…',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: BenTokens.cyan,
                    size: 19,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Aramayı temizle',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(
                            Icons.close_rounded,
                            color: BenTokens.muted,
                            size: 17,
                          ),
                        ),
                  filled: true,
                  fillColor: BenTokens.ink.withValues(alpha: .58),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: BenTokens.cyan.withValues(alpha: .11),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: BenTokens.cyan.withValues(alpha: .11),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      memories.isEmpty
                          ? 'Eşleşen anı yok'
                          : '${memories.length} sonuç',
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _newestFirst = !_newestFirst),
                    icon: Icon(
                      _newestFirst
                          ? Icons.south_rounded
                          : Icons.north_rounded,
                      size: 14,
                    ),
                    label: Text(_newestFirst ? 'En yeni' : 'En eski'),
                    style: TextButton.styleFrom(
                      foregroundColor: BenTokens.cyan,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: memories.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.search_off_rounded,
                              color: BenTokens.muted,
                              size: 34,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Bu aramayla eşleşen anı bulunamadı.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: BenTokens.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              child: const Text('Aramayı temizle'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 22),
                      itemCount: memories.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 9),
                      itemBuilder: (context, index) {
                        final memory = memories[index];
                        return _ArchiveMemoryCard(
                          memory: memory,
                          title: _titleFor(memory),
                          subtitle: _subtitleFor(memory),
                          dateLabel: _dateLabel(memory.createdAt),
                          mediaRepository: widget.mediaRepository,
                          onTap: () => widget.onOpen(memory),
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

class _ArchiveMemoryCard extends StatelessWidget {
  final Memory memory;
  final String title;
  final String subtitle;
  final String dateLabel;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  const _ArchiveMemoryCard({
    required this.memory,
    required this.title,
    required this.subtitle,
    required this.dateLabel,
    required this.mediaRepository,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = memory.isStory ? BenTokens.cyan : BenTokens.gold;
    final typeLabel = memory.isStory ? 'STORY' : 'KALICI';
    final fallbackIcon = switch (memory.type) {
      MemoryType.photo => Icons.photo_rounded,
      MemoryType.video => Icons.play_circle_fill_rounded,
      MemoryType.text => Icons.article_rounded,
      MemoryType.music => Icons.music_note_rounded,
      MemoryType.location => Icons.place_rounded,
    };

    return Material(
      color: BenTokens.panel,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: BenSurface(
          padding: const EdgeInsets.all(9),
          radius: const BorderRadius.all(Radius.circular(BenTokens.radiusMd)),
          customDecoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(BenTokens.radiusMd)),
            border: Border.all(color: accent.withValues(alpha: .20)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 88,
                height: 88,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _MemoryCover(
                        memory: memory,
                        mediaRepository: mediaRepository,
                        fallback: _ScenicFallback(icon: fallbackIcon),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [BenTokens.scrimLow, BenTokens.scrimMedium],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 5,
                        top: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: BenTokens.overlayPill,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: accent.withValues(alpha: .52),
                            ),
                          ),
                          child: Text(
                            typeLabel,
                            style: TextStyle(
                              color: accent,
                              fontSize: 7,
                              letterSpacing: .35,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 10,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      dateLabel,
                      style: TextStyle(
                        color: accent.withValues(alpha: .92),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.chevron_right_rounded,
                color: accent.withValues(alpha: .88),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemoryTypeSummary extends StatelessWidget {
  final int storyCount;
  final int permanentCount;
  final VoidCallback onStoriesTap;
  final VoidCallback onPermanentTap;

  const _MemoryTypeSummary({
    required this.storyCount,
    required this.permanentCount,
    required this.onStoriesTap,
    required this.onPermanentTap,
  });

  @override
  Widget build(BuildContext context) {
    final total = storyCount + permanentCount;
    final storyRatio = total == 0 ? 0.0 : storyCount / total;
    final storyPercent = total == 0 ? 0 : (storyRatio * 100).round();
    final permanentPercent = total == 0 ? 0 : 100 - storyPercent;
    return BenSurface(
      padding: const EdgeInsets.all(13),
      radius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
      customDecoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BenTokens.panel2, BenTokens.panel, BenTokens.night2],
        ),
        borderRadius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .11)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_mosaic_rounded,
                size: 16,
                color: BenTokens.cyan,
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'ANI ARŞİVİN',
                  style: TextStyle(
                    color: BenTokens.cyanSoft,
                    fontSize: 10,
                    letterSpacing: 1.05,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '$total içerik',
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: total == 0
                ? 'Henüz arşiv içeriği yok'
                : 'Arşiv dağılımı: Story yüzde $storyPercent, Kalıcı Anı yüzde $permanentPercent',
            child: ExcludeSemantics(
              child: Container(
                height: 8,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: BenTokens.ink.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: BenTokens.white.withValues(alpha: .06)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: storyRatio,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [BenTokens.cyan, BenTokens.cyanBright],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Container(width: 6, height: 6, decoration: const BoxDecoration(color: BenTokens.cyan, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(
                'Story $storyPercent%',
                style: const TextStyle(color: BenTokens.cyanSoft, fontSize: 9, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              Text(
                'Kalıcı Anı $permanentPercent%',
                style: const TextStyle(color: BenTokens.gold, fontSize: 9, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 5),
              Container(width: 6, height: 6, decoration: const BoxDecoration(color: BenTokens.gold, shape: BoxShape.circle)),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _MemoryTypeTile(
                  icon: Icons.bolt_rounded,
                  label: 'STORY',
                  description: 'Geçici paylaşımlar',
                  count: storyCount,
                  color: BenTokens.cyan,
                  onTap: storyCount > 0 ? onStoriesTap : null,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _MemoryTypeTile(
                  icon: Icons.bookmark_rounded,
                  label: 'KALICI ANI',
                  description: 'Dünyanda saklanır',
                  count: permanentCount,
                  color: BenTokens.gold,
                  onTap: permanentCount > 0 ? onPermanentTap : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MemoryTypeTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final int count;
  final Color color;
  final VoidCallback? onTap;

  const _MemoryTypeTile({
    required this.icon,
    required this.label,
    required this.description,
    required this.count,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: .055),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: BenSurface(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          radius: const BorderRadius.all(Radius.circular(BenTokens.radiusSm)),
          customDecoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(BenTokens.radiusSm)),
            border: Border.all(color: color.withValues(alpha: .20)),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 9,
                        letterSpacing: .45,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$count',
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 20,
                        height: 1,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: color.withValues(alpha: .8),
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final IconData icon;
  final String count;
  final VoidCallback? onTap;

  const _SectionHeading({
    required this.title,
    required this.icon,
    required this.count,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        Icon(icon, color: _teal, size: 20),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: _white,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _teal.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            count,
            style: const TextStyle(color: _teal, fontSize: 11, fontWeight: FontWeight.w900),
          ),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 5),
          const Icon(Icons.chevron_right_rounded, color: _tealSoft, size: 22),
        ],
      ],
    );
    if (onTap == null) return row;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: row,
        ),
      ),
    );
  }
}

class _RouteGroup {
  final String dateKey;
  final List<Memory> memories;
  const _RouteGroup({required this.dateKey, required this.memories});

  DateTime get date {
    final parts = dateKey.split('-').map(int.parse).toList();
    return DateTime(parts[0], parts[1], parts[2]);
  }

  Memory? get coverMemory {
    for (final memory in memories) {
      if (memory.photo != null && memory.photo!.existsSync()) return memory;
      if (memory.type == MemoryType.photo &&
          memory.mediaUrl?.trim().isNotEmpty == true) {
        return memory;
      }
    }
    return null;
  }
}

class _MemoryCover extends StatelessWidget {
  final Memory? memory;
  final Widget fallback;
  final MediaRepositoryContract mediaRepository;

  const _MemoryCover({
    required this.memory,
    required this.fallback,
    required this.mediaRepository,
  });

  @override
  Widget build(BuildContext context) {
    final item = memory;
    if (item == null || item.type != MemoryType.photo) return fallback;
    final localPhoto = item.photo;
    if (localPhoto != null && localPhoto.existsSync()) {
      return Image.file(
        localPhoto,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      );
    }
    final mediaUrl = item.mediaUrl?.trim();
    if (mediaUrl == null || mediaUrl.isEmpty) return fallback;
    try {
      final request = mediaRepository.resolveProtectedMedia(mediaUrl);
      return Image.network(
        request.uri.toString(),
        headers: request.headers,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      );
    } catch (_) {
      return fallback;
    }
  }
}

class _RouteCard extends StatelessWidget {
  final _RouteGroup route;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  const _RouteCard({
    required this.route,
    required this.mediaRepository,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cover = route.coverMemory;
    return SizedBox(
      width: 208,
      child: Material(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(23),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: _teal.withValues(alpha: .20)),
              borderRadius: BorderRadius.circular(23),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _MemoryCover(
                        memory: cover,
                        mediaRepository: mediaRepository,
                        fallback: const _ScenicFallback(icon: Icons.route_rounded),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [BenTokens.scrimSoft, BenTokens.scrimStrong],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: _MiniTag(text: '${route.memories.length} durak'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 9, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Anı rotası',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatDate(route.date),
                        style: const TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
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

class _PinCard extends StatelessWidget {
  final Memory memory;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  const _PinCard({
    required this.memory,
    required this.mediaRepository,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 165,
      child: Material(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(21),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: _teal.withValues(alpha: .18)),
              borderRadius: BorderRadius.circular(21),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _MemoryCover(
                        memory: memory,
                        mediaRepository: mediaRepository,
                        fallback: const _ScenicFallback(icon: Icons.location_on_rounded),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [BenTokens.scrimFaint, BenTokens.scrimStrong],
                          ),
                        ),
                      ),
                      const Positioned(
                        left: 9,
                        top: 9,
                        child: Icon(Icons.location_on_rounded, color: _teal, size: 20),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 8, 9),
                  child: Text(
                    _memoryCardTitle(memory),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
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

class _ScenicFallback extends StatelessWidget {
  final IconData icon;
  const _ScenicFallback({required this.icon});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BenTokens.panel2, BenTokens.ink, BenTokens.night2],
        ),
      ),
      child: Center(
        child: Icon(icon, size: 35, color: _teal.withValues(alpha: .85)),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String text;
  const _MiniTag({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: BenTokens.overlayHeavy,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _teal.withValues(alpha: .35)),
      ),
      child: Text(
        text,
        style: const TextStyle(color: _white, fontSize: 10, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _EmptyFeature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyFeature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 21),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _teal.withValues(alpha: .17)),
      ),
      child: Row(
        children: [
          Icon(icon, color: _teal, size: 27),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: _white, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(color: _muted, fontSize: 11, height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

IconData _progressionBadgeIcon(String id) => switch (id) {
      'first_memory' => Icons.flag_rounded,
      'memory_10' => Icons.collections_bookmark_rounded,
      'memory_50' => Icons.auto_awesome_rounded,
      'first_story' => Icons.bolt_rounded,
      'first_comment' => Icons.forum_rounded,
      'comment_25' => Icons.record_voice_over_rounded,
      'local_voice' => Icons.campaign_rounded,
      'explorer_10' => Icons.travel_explore_rounded,
      'time_keeper' => Icons.history_rounded,
      'world_mapper' => Icons.public_rounded,
      _ => Icons.workspace_premium_rounded,
    };

class _BadgePreview extends StatefulWidget {
  final VoidCallback onTap;
  final ProgressionRepositoryContract repository;

  const _BadgePreview({
    required this.onTap,
    required this.repository,
  });

  @override
  State<_BadgePreview> createState() => _BadgePreviewState();
}

class _BadgePreviewState extends State<_BadgePreview> {
  ProgressionPreview? _summary;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _loadProgression();
  }

  Future<void> _loadProgression() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.repository.getProgression();
      if (!mounted) return;
      setState(() {
        _summary = result;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  IconData _iconForBadge(String id) => _progressionBadgeIcon(id);

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Material(
      color: BenTokens.panel,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loading)
                const Row(
                  children: [
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _teal,
                      ),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Başarıların yükleniyor…',
                      style: TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                )
              else if (_failed || summary == null)
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Rozet bilgisi şu an alınamıyor.',
                        style: TextStyle(color: _muted, fontSize: 11),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Tekrar dene',
                      onPressed: _loadProgression,
                      icon: const Icon(Icons.refresh_rounded, color: _teal),
                    ),
                  ],
                )
              else ...[
                Row(
                  children: [
                    Text(
                      '${summary.xp} XP',
                      style: const TextStyle(
                        color: _white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Seviye ${summary.level}',
                      style: const TextStyle(
                        color: _tealSoft,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${summary.earnedBadges}/${summary.totalBadges} rozet',
                      style: const TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w700,
                        fontSize: 10,
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: _tealSoft),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: summary.progress,
                    minHeight: 4,
                    backgroundColor: Colors.white.withValues(alpha: .10),
                    valueColor: const AlwaysStoppedAnimation<Color>(_teal),
                  ),
                ),
                if (summary.badges.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final badge in summary.badges.take(4))
                        Expanded(
                          child: Column(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: badge.earned
                                      ? _teal.withValues(alpha: .16)
                                      : _panelRaised,
                                  border: Border.all(
                                    color: (badge.earned ? _teal : _muted)
                                        .withValues(alpha: .55),
                                  ),
                                ),
                                child: Icon(
                                  _iconForBadge(badge.id),
                                  color: badge.earned ? _teal : _muted,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                badge.name,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: badge.earned ? _tealSoft : _muted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileEditPanel extends StatelessWidget {
  final String name;
  final String bio;
  final bool saving;
  final ValueChanged<String> onNameChanged;
  final VoidCallback onEditBio;
  final VoidCallback onPhoto;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  const _ProfileEditPanel({
    required this.name,
    required this.bio,
    required this.saving,
    required this.onNameChanged,
    required this.onEditBio,
    required this.onPhoto,
    required this.onSave,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Profil bilgilerini düzenle',
            style: TextStyle(color: _white, fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: name,
            onChanged: onNameChanged,
            style: const TextStyle(color: _white),
            decoration: const InputDecoration(
              labelText: 'Kullanıcı adı',
              labelStyle: TextStyle(color: _muted),
              prefixIcon: Icon(Icons.alternate_email_rounded, color: _teal),
              enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: _line)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: _teal)),
            ),
          ),
          const SizedBox(height: 9),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.photo_camera_outlined, color: _teal),
            title: const Text('Profil fotoğrafını değiştir', style: TextStyle(color: _white, fontSize: 13)),
            onTap: onPhoto,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_note_rounded, color: _teal),
            title: const Text('Bio ve yazı stilini düzenle', style: TextStyle(color: _white, fontSize: 13)),
            subtitle: Text(bio, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 11)),
            onTap: onEditBio,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onCancel,
                  child: const Text('Vazgeç'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: saving ? null : onSave,
                  icon: saving
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: Text(saving ? 'Kaydediliyor' : 'Kaydet'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BioEditorPage extends StatefulWidget {
  final String initialBio;
  final String initialFont;
  final int initialColor;

  const _BioEditorPage({
    required this.initialBio,
    required this.initialFont,
    required this.initialColor,
  });

  @override
  State<_BioEditorPage> createState() => _BioEditorPageState();
}

class _BioEditorPageState extends State<_BioEditorPage> {
  late String _bio;
  late String _font;
  late int _color;

  @override
  void initState() {
    super.initState();
    _bio = widget.initialBio;
    _font = widget.initialFont;
    _color = widget.initialColor;
  }

  TextStyle _previewStyle() {
    return TextStyle(
      fontSize: 13,
      height: 1.35,
      fontWeight: _font == 'bold' ? FontWeight.w800 : FontWeight.w500,
      fontFamily: _font == 'serif'
          ? 'serif'
          : _font == 'mono'
              ? 'monospace'
              : null,
      color: Color(_color),
    );
  }

  Widget _fontChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: _font == value,
      onSelected: (_) => setState(() => _font = value),
    );
  }

  void _save() {
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    Navigator.of(context).pop(<String, dynamic>{
      'bio': _bio.trim(),
      'font': _font,
      'color': _color,
    });
  }

  @override
  Widget build(BuildContext context) {
    const colors = <int>[
      0xFFF4F4F4,
      0xFFFFFFFF,
      0xFFDADADA,
      0xFFBDBDBD,
      0xFFA6A6A6,
      0xFF888888,
      0xFF606060,
    ];

    return BENPageScaffold(
      showBottomNavigation: false,
      backgroundColor: _night,
      appBar: BENAppBar(
        backgroundColor: _panel,
        foregroundColor: _white,
        title: const Text('Bio düzenle'),
        leading: IconButton(
          tooltip: 'Kapat',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            TextFormField(
              initialValue: _bio,
              onChanged: (value) => setState(() => _bio = value),
              minLines: 4,
              maxLines: 7,
              textInputAction: TextInputAction.newline,
              style: const TextStyle(color: _white),
              decoration: InputDecoration(
                hintText: 'Kendinden biraz bahset...',
                hintStyle: const TextStyle(color: _muted),
                filled: true,
                fillColor: _panel,
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Icon(Icons.edit_note_rounded, color: _teal),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: _line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: _line),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text('Yazı tipi', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _fontChip('Standart', 'default'),
                _fontChip('Serif', 'serif'),
                _fontChip('Mono', 'mono'),
                _fontChip('Kalın', 'bold'),
              ],
            ),
            const SizedBox(height: 18),
            const Text('Renk', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: colors.map((color) {
                return GestureDetector(
                  onTap: () => setState(() => _color = color),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(color),
                      border: Border.all(
                        color: _color == color ? _teal : Colors.white24,
                        width: _color == color ? 3 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: _panel,
                border: Border.all(color: _line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Önizleme', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Text(_bio.isEmpty ? 'BEN dünyam...' : _bio, style: _previewStyle()),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Bioyu kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgesTab extends StatefulWidget {
  final ProgressionRepositoryContract repository;

  const _BadgesTab({required this.repository});

  @override
  State<_BadgesTab> createState() => _BadgesTabState();
}

class _BadgesTabState extends State<_BadgesTab> {
  ProgressionPreview? _rank;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRank();
  }

  Future<void> _loadRank() async {
    try {
      final result = await widget.repository.getProgression();
      if (!mounted) return;
      setState(() {
        _rank = result;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  int _number(Object? value) =>
      value is num ? value.toInt() : int.tryParse('${value ?? 0}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final xp = _rank?.xp ?? 0;
    final level = _rank?.level ?? 0;
    final nextXp = _rank?.nextXp ?? 0;
    final progress = _rank?.progress ?? 0.0;
    final counts = _rank?.counts ?? const <String, int>{};
    final badges = (_rank?.badges ?? const <ProgressionBadgePreview>[])
        .where((badge) => badge.id != 'first_live' && badge.id != 'live_5')
        .toList(growable: false);
    final earnedBadges = badges.where((badge) => badge.earned).length;
    final xpBreakdown = _rank?.xpBreakdown ?? const <String, int>{};

    return Material(
      color: _panel,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const Text(
            'BEN Başarılarım',
            style: TextStyle(color: _white, fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'Katılımın, ürettiğin anılar ve topluluğa katkın burada birikir.',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [BenTokens.panel2, BenTokens.night2],
              ),
              border: Border.all(color: _teal.withValues(alpha: .28)),
            ),
            child: _loading
                ? const Center(child: Padding(
                    padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator(color: _teal),
                  ))
                : _error != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('İlerleme yüklenemedi', style: TextStyle(color: _white, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          Text(_error!, style: const TextStyle(color: _muted, fontSize: 11)),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _loadRank,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Tekrar dene'),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _teal.withValues(alpha: .15),
                                  border: Border.all(color: _teal, width: 1.5),
                                ),
                                child: Center(
                                  child: Text(
                                    'Lv.$level',
                                    style: const TextStyle(color: _white, fontWeight: FontWeight.w900, fontSize: 13),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('$xp XP', style: const TextStyle(color: _white, fontSize: 25, fontWeight: FontWeight.w900)),
                                    const SizedBox(height: 3),
                                    Text(
                                      nextXp > 0 ? 'Sonraki seviye: $nextXp XP' : 'İlk seviyen',
                                      style: const TextStyle(color: _tealSoft, fontSize: 11, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: Colors.white.withValues(alpha: .12),
                              valueColor: const AlwaysStoppedAnimation<Color>(_teal),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            xp == 0
                                ? 'İlk anını paylaşarak XP yolculuğunu başlat.'
                                : '${(progress * 100).round()}% • Bir sonraki seviyeye ilerliyorsun.',
                            style: const TextStyle(color: _muted, fontSize: 11),
                          ),
                        ],
                      ),
          ),
          const SizedBox(height: 18),
          const Text('Katkıların', style: TextStyle(color: _white, fontSize: 15, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _RankCount(label: 'Anı', value: _number(counts['memories'])),
              _RankCount(label: 'Story', value: _number(counts['stories'])),
              _RankCount(label: 'Yorum', value: _number(counts['comments'])),
              _RankCount(label: 'Beğeni', value: _number(counts['likes'])),
              _RankCount(label: 'Takip', value: _number(counts['following'])),
              _RankCount(label: 'Mesaj', value: _number(counts['regional_messages'])),
            ],
          ),
          if (xpBreakdown.isNotEmpty) ...[
            const SizedBox(height: 15),
            const Text('XP kaynakları', style: TextStyle(color: _white, fontSize: 13, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                _RankCount(label: 'Anı XP', value: _number(xpBreakdown['memories'])),
                _RankCount(label: 'Story XP', value: _number(xpBreakdown['stories'])),
                _RankCount(label: 'Yorum XP', value: _number(xpBreakdown['comments'])),
                _RankCount(label: 'Beğeni XP', value: _number(xpBreakdown['likes'])),
                _RankCount(label: 'Takip XP', value: _number(xpBreakdown['following'])),
                _RankCount(label: 'Mesaj XP', value: _number(xpBreakdown['regional_messages'])),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(child: Text('Rozet koleksiyonu', style: TextStyle(color: _white, fontSize: 15, fontWeight: FontWeight.w900))),
              Text('$earnedBadges / ${badges.length} kazanıldı', style: const TextStyle(color: _tealSoft, fontSize: 11, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          if (!_loading && _error == null && badges.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: BenTokens.panel,
                border: Border.all(color: _line),
              ),
              child: const Text(
                "İlk rozetini kazanmak için anı paylaş, yorum yap veya BEN World'ü keşfet.",
                style: TextStyle(color: _muted, fontSize: 12, height: 1.4),
              ),
            ),
          if (!_loading && _error == null)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: badges.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 9,
                mainAxisSpacing: 11,
                childAspectRatio: .76,
              ),
              itemBuilder: (context, index) {
                final badge = badges[index];
                final badgeId = badge.id;
                final name = badge.name;
                final description = badge.description;
                final earned = badge.earned;
                final current = badge.current;
                final target = badge.target;
                final badgeProgress = badge.progress;
                return Container(
                  padding: const EdgeInsets.fromLTRB(8, 11, 8, 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: earned ? BenTokens.panel2 : BenTokens.night2,
                    border: Border.all(
                      color: earned ? _gold.withValues(alpha: .48) : _line.withValues(alpha: .85),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        earned
                            ? _progressionBadgeIcon(badgeId)
                            : Icons.lock_outline_rounded,
                        color: earned ? _gold : Colors.white38,
                        size: 27,
                      ),
                      const SizedBox(height: 7),
                      Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: earned ? _white : Colors.white70, fontSize: 10, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(description, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 8.5, height: 1.2)),
                      const Spacer(),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: earned ? 1 : badgeProgress,
                          minHeight: 4,
                          backgroundColor: Colors.white.withValues(alpha: .10),
                          valueColor: AlwaysStoppedAnimation<Color>(earned ? _gold : _teal),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        earned ? 'KAZANILDI' : (target > 0 ? '$current / $target' : 'KİLİTLİ'),
                        style: TextStyle(
                          color: earned ? _gold : _muted,
                          fontSize: 8,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .4,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          if (!_loading && _error == null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _loadRank,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('İlerlemeyi yenile'),
              ),
            ),
        ],
      ),
    );
  }
}

class _RankCount extends StatelessWidget {
  final String label;
  final int value;
  const _RankCount({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: BenTokens.line),
        ),
        child: Text(
          '$label  $value',
          style: const TextStyle(color: BenTokens.white, fontSize: 10, fontWeight: FontWeight.w800),
        ),
      );
}

String _memoryTypeLabel(MemoryType type) {
  switch (type) {
    case MemoryType.photo:
      return 'Fotoğraf anısı';
    case MemoryType.video:
      return 'Video anısı';
    case MemoryType.text:
      return 'Yazı anısı';
    case MemoryType.music:
      return 'Müzik anısı';
    case MemoryType.location:
      return 'Konum anısı';
  }
}

String _memoryCardTitle(Memory memory) {
  if (memory.title?.trim().isNotEmpty == true) return memory.title!.trim();
  if (memory.hasText) return memory.text!.trim();
  return _memoryTypeLabel(memory.type);
}

String _formatDate(DateTime date) {
  const months = [
    'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
    'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}



class _ProfileConnectionsSheet extends StatefulWidget {
  final int userId;
  final bool showFollowers;
  final SocialRepositoryContract repository;
  final TrustRepositoryContract trustRepository;
  final MemoryRepositoryContract memoryRepository;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldDiscoveryRepositoryContract? discoveryRepository;

  const _ProfileConnectionsSheet({
    required this.userId,
    required this.showFollowers,
    required this.repository,
    required this.trustRepository,
    required this.memoryRepository,
    required this.mediaRepository,
    required this.connectRepository,
    required this.discoveryRepository,
  });

  @override
  State<_ProfileConnectionsSheet> createState() =>
      _ProfileConnectionsSheetState();
}

class _ProfileConnectionsSheetState extends State<_ProfileConnectionsSheet> {
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;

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
      final users = widget.showFollowers
          ? await widget.repository.listFollowers(widget.userId)
          : await widget.repository.listFollowing(widget.userId);
      if (!mounted) return;
      setState(() {
        _users = users
            .where((user) =>
                (int.tryParse(user['id']?.toString() ?? '') ?? 0) > 0)
            .toList(growable: false);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Liste şu anda yüklenemedi. Yeniden deneyebilirsin.';
      });
    }
  }

  void _openProfile(int userId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PublicProfileScreen(
          userId: userId,
          repository: widget.repository,
          trustRepository: widget.trustRepository,
          memoryRepository: widget.memoryRepository,
          mediaRepository: widget.mediaRepository,
          connectRepository: widget.connectRepository,
          discoveryRepository: widget.discoveryRepository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.showFollowers ? 'Takipçiler' : 'Takip ettiklerim';
    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          border: Border.all(color: BenTokens.cyan.withValues(alpha: .20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Yenile',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _loading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(28),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: BenTokens.muted),
                                ),
                                const SizedBox(height: 10),
                                TextButton.icon(
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Tekrar dene'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _users.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Text(
                                  widget.showFollowers
                                      ? 'Henüz takipçin yok.'
                                      : 'Henüz takip ettiğin kimse yok.',
                                  style: const TextStyle(color: BenTokens.muted),
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                              itemCount: _users.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 4),
                              itemBuilder: (context, index) {
                                final user = _users[index];
                                final id = int.tryParse(user['id']?.toString() ?? '') ?? 0;
                                final username = user['username']?.toString() ?? 'BEN';
                                final avatar = user['avatar_url']?.toString() ?? '';
                                final initial = username.isEmpty
                                    ? 'B'
                                    : username.substring(0, 1).toUpperCase();
                                return ListTile(
                                  key: ValueKey('profile-connection-$id'),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: BenTokens.panel2,
                                    backgroundImage: avatar.startsWith('http')
                                        ? NetworkImage(avatar)
                                        : null,
                                    child: avatar.startsWith('http')
                                        ? null
                                        : Text(initial),
                                  ),
                                  title: Text(
                                    '@$username',
                                    style: const TextStyle(
                                      color: BenTokens.white,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: BenTokens.cyan,
                                  ),
                                  onTap: id > 0 ? () => _openProfile(id) : null,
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
