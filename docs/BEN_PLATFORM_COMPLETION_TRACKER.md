# BEN Platform Completion Tracker

This is the working source of truth for implementation and verification. It separates features already present from work still requiring integration or real-device validation.

## Product invariants

- Main navigation remains `BEN | Harita | + | Mesajlar | Profil`.
- The primary map remains the native 3D MapLibre surface and is reused in Profile preview.
- Story lifetime and Kalıcı Anı lifetime remain independent of content type.
- Content types remain Fotoğraf, Video, Müzik, Konum, and Yazı.
- The turquoise/dark BEN design system and round create action remain intact.
- Notification taps must reach the exact memory/comment or relevant message or profile destination. Legacy live notifications remain in history and open an explanatory detail state.

## Existing implementation in the branch

- Notification destination parsing and MainScreen routing exist for memory, message, user, live, and announcement destinations. Comment/reply targets retain memory and comment IDs; legacy recovery is conservative.
- Place search is wired to the shared BEN top bar on the Harita tab and overlays results on the same MapLibre surface.
- Profile includes personal-map preview, Story/permanent archive, Anı Ağacı, badge preview, memory routes and pin cards.
- Explore includes search, content/privacy filters, favorites/pinned filters, collections, and memory opening.
- The five content types have type-specific composer rules. Location publication requires valid coordinates.
- Text memories render as visual cards and support PNG export. Story/permanent lifetime remains independent; the UI keeps one consistent dark/turquoise BEN theme.

## Remaining completion work

### World map and discovery
- Implemented an independent content-type filter for viewport pins, density queries, place discovery and world galleries; physical-device interaction and density stress verification remain.
- Validate clustering at high density and across zoom levels; preserve stable selection, deterministic order, and legible pin layout.
- Recheck country → city → place → memory-cluster transitions, search results, empty states, and back navigation.
- Keep search in the top BEN bar rather than introducing a second permanent search field.

### Notifications and social navigation
- Exact memory/comment notification routing and reply focus are implemented. FCM/APNs device-token registration, server notification outbox, retry worker and OS notification tap routing are now wired; Firebase/APNs account configuration and physical-device delivery verification remain.
- Confirm comment and reply notifications open the precise comment, not only the parent memory.
- Ensure profile, collection, feed, and map cards all open the same canonical memory viewer.
- Verify collection detail deep links, late offline-memory reconciliation, and server-owned item counts on two separate devices.

### Content and memory
- BEN JOURNAL now has a private long-form entry format, dedicated archive/reader/editor, local+server persistence and feed/map isolation. Offline, account-switch and real-device privacy verification remain.
- Collections now have account-scoped server records, ownership-checked memory membership, idempotent opt-in migration from device-only collections, cloud CRUD, detail loading and add/remove flows. CI covers authorization, migration and API parsing; verify cross-device sync and legacy migration on iOS/Android.
- Add further card layout controls only after theme persistence and PNG export pass CI and device testing.
- Improve music metadata/cover presentation without assuming access to unlicensed music catalogs.
- Model place identity and visit context separately from raw coordinates and memory text.

### Product-wide consistency
- Audit persistent bottom navigation and safe-area behavior across full-screen/detail routes.
- Compare iOS and Android logo, typography, profile/map surfaces, and create flow on devices.
- Verify accessibility labels, focus order, dynamic text sizing, loading/empty/error states, and offline draft resync.
- Live host/viewer/studio screens and the Flutter WebRTC dependency are removed from BEN V1. Server live endpoints remain disabled by default for compatibility and future re-evaluation.
- PHP live-session, live-chat, ICE, gift and creator-earnings routes are also server-disabled by default (`HTTP 410 LIVE_FEATURE_DISABLED`); only a future explicit `BEN_LIVE_BROADCASTING_ENABLED=1` opt-in can reactivate them.
- Direct-message history uses backward-compatible cursor paging: first page is the latest 50 messages; scrolling to the top fetches older `before_id` pages, preserves the visible scroll anchor, and merges incoming refreshes without discarding already loaded history. Verify a long conversation on iOS and Android.
- Live broadcast, host studio, viewer, live chat and live gifts are deferred beyond BEN V1. Ordinary notifications now use FCM/APNs push delivery; Firebase client settings, service-account credentials, Apple APNs key, deployment worker and real-device acceptance remain release gates.


### Store release gates
- Android package ID is com.ben.app and target SDK is 36. A signed Google Play App Bundle workflow exists on the feature branch; it requires the owner upload keystore and GitHub Actions secrets, then produces a signed artifact for manual Play Console submission.
- The workflow is not yet on the default main branch, so GitHub does not expose its manual dispatch entry until the branch integration is explicitly reviewed and approved.
- iOS bundle ID remains the placeholder com.example.mobile; current iOS workflow creates an unsigned SideStore IPA, not an App Store distribution build.
- Public privacy/terms pages still contain authoring placeholders. Do not publish them until the operator, contact, data processors, retention/deletion, and legal text are completed and reviewed.
- In-app password-confirmed account deletion and Trust report/block/admin queue exist. A public web deletion page now exists at `https://api.bicanem.store/account-deletion.html`; it sends a short-lived, single-use email code and calls the same account-data cleanup after confirmation. Deploy to the API public root, configure Resend, test the public HTTPS URL, and enter it in Play Console.
- Shared Trust pre-publication text filtering is wired to memory, profile, comment, direct-message, live/regional chat, clan and clan-activity text. Its production term list is an operator-owned `BEN_MODERATION_BLOCKED_TERMS_JSON` setting; `BEN_MODERATION_REQUIRED` defaults to fail-closed. CI/local test runs explicitly bypass the production gate. Image/video moderation, timely human response, published support contact, user appeals and escalation operations are still incomplete App Store UGC gates.
- Firebase/APNs credentials and real-device push acceptance, Resend credentials/email acceptance, production backend deployment/backup/restore, and current iPhone/Android acceptance remain release gates. TURN/SFU and live-stream tests are deferred beyond V1.
- The wallet screen and in-app purchase plugin are removed from BEN V1. Backend coin purchase verification remains fail-closed (`purchases_enabled=false`, HTTP 503) for possible future use; real-money top-ups/refund/revocation are not part of the first release.

### Module integration and ownership
- Progression has its own typed Flutter repository and API adapter; Profile, badge details and Anı Ağacı read from the Progression contract. The existing /rank path remains backward-compatible.
- Keep Social limited to profile, relationship, community and comment responsibilities; keep Collections under Memories and Intelligence as cross-module client orchestration.
- Maintain the module evidence/verification register in docs/BEN_PLATFORM_MODULE_MATRIX.md; code presence and CI do not replace operational or device acceptance.

## Completion rule

A module is complete only after its domain rules, API persistence, navigation, loading/error/empty states, automated tests, and iOS/Android real-device behavior have been checked. Build packaging and Runflow execution are tracked separately.


## Session and password security hardening

- New bearer sessions are stored as prefixed SHA-256 digests, never as raw bearer values.
- Existing sessions upgrade on first successful use; run `php backend/tools/migrate_session_tokens.php` after deployment to migrate inactive legacy rows in safe batches.
- Registration, password change and password recovery share one minimum-eight-Unicode-character policy and a 72-byte bcrypt ceiling. Login remains backward compatible with older passwords.
- Dedicated backend tests cover legacy upgrade, bulk migration, digest-backed sessions, expiry/revocation and password-policy boundaries.
