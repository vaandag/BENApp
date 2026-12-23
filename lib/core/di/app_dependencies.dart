import '../events/app_event_bus.dart';
import '../../features/collections/data/api_collection_repository.dart';
import '../../features/collections/domain/collection_repository_contract.dart';
import '../network/api_client.dart';
import '../network/auth_token_store.dart';
import '../../features/memories/data/php_memory_repository.dart';
import '../../features/memories/data/event_publishing_memory_repository.dart';
import '../../features/memories/domain/memory_repository_contract.dart';
import '../../features/messages/data/api_connect_repository.dart';
import '../../features/messages/domain/connect_repository_contract.dart';
import '../../features/social/data/api_social_repository.dart';
import '../../features/progression/data/api_progression_repository.dart';
import '../../features/progression/domain/progression_repository_contract.dart';
import '../../features/social/domain/social_repository_contract.dart';
import '../../features/trust/data/api_trust_repository.dart';
import '../../features/trust/domain/trust_repository_contract.dart';
import '../../features/economy/data/api_economy_repository.dart';
import '../../features/economy/domain/economy_repository_contract.dart';
import '../../features/world/data/api_world_repository.dart';
import '../../features/world/domain/world_repository_contract.dart';
import '../../features/intelligence/domain/discovery_search_service.dart';
import '../../features/identity/domain/identity_repository_contract.dart';
import '../../features/media/data/device_media_capture.dart';
import '../../features/media/domain/media_capture_contract.dart';
import '../../features/media/data/api_media_repository.dart';
import '../../features/media/domain/media_repository_contract.dart';
import '../../services/auth_service.dart';
import '../../services/memory_repository.dart';
import '../../services/memory_storage_service.dart';
import '../../services/push_notification_service.dart';

/// Application composition root.
///
/// A single graph of long-lived services avoids creating a fresh HTTP client
/// or repository inside every screen and makes the app easier to test.
final class AppDependencies {
  AppDependencies._({
    required this.api,
    required this.eventBus,
    required this.auth,
    required this.memories,
    required this.collections,
    required this.connect,
    required this.social,
    required this.progression,
    required this.trust,
    required this.economy,
    required this.world,
    required this.discoverySearch,
    required this.mediaCapture,
    required this.media,
    required this.localMemoryRepository,
    required this.pushNotifications,
  });

  factory AppDependencies.create() {
    final eventBus = AppEventBus();
    final tokenStore = AuthTokenStore();
    final api = ApiClient(tokenStore: tokenStore);
    final auth = AuthService(api, tokenStore: tokenStore);
    final pushNotifications = PushNotificationService(api);
    final rawMemories = PhpMemoryRepository(api);
    final memories = EventPublishingMemoryRepository(
      delegate: rawMemories,
      eventBus: eventBus,
      currentUserId: () => AuthService.currentUser?.id,
    );
    final collections = ApiCollectionRepository(api);
    final connect = ApiConnectRepository(api);
    final social = ApiSocialRepository(api);
    final progression = ApiProgressionRepository(api);
    final trust = ApiTrustRepository(api);
    final economy = ApiEconomyRepository(api);
    final world = ApiWorldRepository(api);

    return AppDependencies._(
      api: api,
      eventBus: eventBus,
      auth: auth,
      memories: memories,
      collections: collections,
      connect: connect,
      social: social,
      progression: progression,
      trust: trust,
      economy: economy,
      world: world,
      mediaCapture: DeviceMediaCapture(),
      media: ApiMediaRepository(api),
      discoverySearch: DiscoverySearchService(
        socialRepository: social,
        memoryRepository: memories,
      ),
      localMemoryRepository: MemoryRepository(
        storageService: MemoryStorageService(),
      ),
      pushNotifications: pushNotifications,
    );
  }

  final ApiClient api;
  final AppEventBus eventBus;
  final IdentityRepositoryContract auth;
  final MemoryRepositoryContract memories;
  final CollectionRepositoryContract collections;
  final ConnectRepositoryContract connect;
  final SocialRepositoryContract social;
  final ProgressionRepositoryContract progression;
  final TrustRepositoryContract trust;
  final EconomyRepositoryContract economy;
  final WorldRepositoryContract world;
  final DiscoverySearchService discoverySearch;
  final MediaCaptureContract mediaCapture;
  final MediaRepositoryContract media;
  final MemoryRepository localMemoryRepository;
  final PushNotificationService pushNotifications;
}
