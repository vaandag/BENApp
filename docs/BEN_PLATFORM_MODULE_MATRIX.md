# BEN Platform — Module Ownership & Verification Matrix

Working branch: ui/ben-design-system-v1

Scope: native Flutter app and PHP modular monolith. This is a module register, not a claim that every module is production-ready.

## Module matrix

| Module | Flutter owner / adapter | Backend owner | Automated evidence | Remaining verification / next action |
|---|---|---|---|---|
| Identity | features/identity; IdentityRepositoryContract; AuthService | backend/modules/identity | auth_service_test.dart; account deletion, password change and password recovery PHP tests | Verify production email sender; test session restore, logout, account switch and account deletion on both platforms. |
| Memories | features/memories; MemoryRepositoryContract; PhpMemoryRepository; local draft/cache and pending sync | backend/modules/memories | PHP memory update/map discovery/map density; Flutter repository, pending sync, local visibility and content-spec tests | Two-device publication, media retry, Story expiry, private Journal isolation and map-pin reconciliation on real devices. |
| Collections | features/collections; CollectionRepositoryContract; ApiCollectionRepository | Memories subdomain: backend/modules/memories/collections.php | collections_test.php; schema migration test; collections_repository_test.dart | Verify cross-device visibility and legacy migration on iOS/Android; reconcile delayed offline uploads and item counts. |
| World | features/world; WorldRepositoryContract; ApiWorldRepository; single 3D MapLibre surface | backend/modules/world plus Memories map discovery | World region/place search/map-ad PHP tests; map projection, cluster, query and region resolver Flutter tests | Real-device camera/pin lifecycle, high-density clusters, country-to-city-to-place transitions and background/resume behavior. |
| Social | features/social; SocialRepositoryContract; ApiSocialRepository | backend/modules/social | Social search/profile privacy, clans/activities/comments PHP tests; Social repo, clan and comment Flutter tests | Device acceptance for profile editing, follow/block effects, comment/reply deep links and privacy changes. |
| Connect | features/messages (Connect capability retained under its compatibility folder); ConnectRepositoryContract; ApiConnectRepository | backend/modules/connect | Messaging cursor authorization/compatibility PHP tests; Connect/chat/notification and live lifecycle Flutter tests | Direct conversation history now loads latest 50 and older cursor pages while preserving scroll position; legacy clients still receive full history. Live host studio, viewer, live peer signaling, live chat and TURN/SFU are retained but dormant beyond V1; live session/chat/ICE, gift and creator-earnings APIs return HTTP 410 by default. Direct messages remain in V1. FCM/APNs token registration, push outbox, retry worker and notification destination routing are implemented; Firebase/APNs credentials and device-level delivery/tap acceptance remain. |
| Trust | features/trust; TrustRepositoryContract; ApiTrustRepository | backend/modules/trust; shared content_filter.php | Report/block/admin, privacy and Trust action tests; trust_content_filter_test.php | Text pre-filter is wired to memory, profile, comments, direct/live/regional chat, clans and clan activities; production term list is operator-owned and fails closed if missing. Image/video moderation, staffed response targets, public contact and appeals remain. |
| Progression | features/progression; ProgressionRepositoryContract; ApiProgressionRepository; typed ProgressionPreview | backend/modules/progression | progression_test.php; progression_preview_test.dart; api_progression_repository_test.dart | Verify XP event accounting and badge refresh after each supported action; preserve /rank compatibility. |
| Media | features/media; MediaRepositoryContract; DeviceMediaCapture; ApiMediaRepository | backend/modules/media | Protected media access, MIME and Flutter API media tests | Production durable private object storage/CDN; test large photo/video/audio uploads, retry, range playback and permission lifecycle. |
| Economy (deferred UI) | Economy API/domain files remain for compatibility; wallet screen and in-app purchase plugin are removed from BEN V1 | backend/modules/economy | Coin idempotency/ledger PHP tests | Wallet/top-ups and live gifts are not exposed in BEN V1; purchase verification remains fail-closed. Creator payout provider, KYC/tax and dispute workflow are not active. |
| Intelligence | features/intelligence; DiscoverySearchService | No separate backend module; orchestration uses Social and Memories APIs | discovery_search_service_test.dart | Keep privacy/authorization filtering ahead of ranking or recommendations; add ranking only with defined product rules and tests. |

## Cross-module and platform boundaries

- PHP remains a modular monolith. Modules are code/ownership boundaries, not separate services or databases.
- Collections belongs to Memories on the backend. The Flutter client has a separate Collections contract and adapter.
- Progression is separate from Social. Profile, badge details and Anı Ağacı consume the Progression contract; /rank stays compatible.
- Connect remains in features/messages for import compatibility. Do not rename until all consumers are migrated safely.
- Intelligence is client-side orchestration today. It is not a PHP backend module.
- Media owns upload and protected retrieval. Memories stores references/metadata and should not duplicate media access policy.
- Remote account content is authoritative. Local storage is an offline workspace/cache; pending operations must remain account-scoped and retry-safe.

## Release gates that CI cannot prove

1. Native FCM/APNs dispatch is implemented in code; production Firebase service-account/APNs setup, cron worker deployment and suspended-app real-device acceptance remain.
2. TURN/SFU and cross-network live-stream acceptance are deferred beyond BEN V1.
3. Production password recovery needs a verified sender and provider credentials.
4. Production storage/database/backup/monitoring and deployment operations need configuration and restore drills.
5. App Store/Google Play product IDs, receipt verification and signing need final operator setup.
6. Camera, uploads, MapLibre, moderation and messaging need iOS/Android device acceptance. Live-stream acceptance is deferred.

## Definition of done

A module is complete only when its domain rules, account ownership/privacy, API persistence, navigation, loading/empty/error states, focused automated tests and iOS/Android acceptance are verified. Green CI is necessary, but it does not mean provider configuration or real-world network behavior has been tested.
