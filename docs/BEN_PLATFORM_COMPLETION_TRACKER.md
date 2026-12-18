# BEN Platform Completion Tracker

This is the working source of truth for implementation and verification. It separates features already present from work still requiring integration or real-device validation.

## Product invariants

- Main navigation remains `BEN | Harita | + | Mesajlar | Profil`.
- The primary map remains the native 3D MapLibre surface and is reused in Profile preview.
- Story lifetime and Kalıcı Anı lifetime remain independent of content type.
- Content types remain Fotoğraf, Video, Müzik, Konum, and Yazı.
- The turquoise/dark BEN design system and round create action remain intact.
- Notification taps must reach the exact memory/comment or relevant message, profile, or live destination.

## Existing implementation in the branch

- Notification destination parsing and MainScreen routing exist for memory, message, user, live, and announcement destinations. Comment/reply targets retain memory and comment IDs; legacy recovery is conservative.
- Place search is wired to the shared BEN top bar on the Harita tab and overlays results on the same MapLibre surface.
- Profile includes personal-map preview, Story/permanent archive, Anı Ağacı, badge preview, memory routes and pin cards.
- Explore includes search, content/privacy filters, favorites/pinned filters, collections, and memory opening.
- The five content types have type-specific composer rules. Location publication requires valid coordinates.
- Text memories render as visual cards and support PNG export. Theme selection is persisted independently of Story/permanent lifetime.

## Remaining completion work

### World map and discovery
- Implemented an independent content-type filter for viewport pins, density queries, place discovery and world galleries; physical-device interaction and density stress verification remain.
- Validate clustering at high density and across zoom levels; preserve stable selection, deterministic order, and legible pin layout.
- Recheck country → city → place → memory-cluster transitions, search results, empty states, and back navigation.
- Keep search in the top BEN bar rather than introducing a second permanent search field.

### Notifications and social navigation
- Exact memory/comment notification routing and reply focus are implemented. Real APNs/FCM delivery and device-level tap verification remain.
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
- Host live studio pauses foreground-only signaling/earnings polling while backgrounded, retains heartbeat eligibility where the OS permits, and refreshes peers/signals on resume. Physical-device lifecycle and TURN tests remain.
- Direct-message history uses backward-compatible cursor paging: first page is the latest 50 messages; scrolling to the top fetches older `before_id` pages, preserves the visible scroll anchor, and merges incoming refreshes without discarding already loaded history. Verify a long conversation on iOS and Android.
- Complete live broadcast end-to-end; production transport still needs TURN and an appropriate media/SFU layer. Native APNs/FCM push delivery remains a separate unfinished task.


### Module integration and ownership
- Progression has its own typed Flutter repository and API adapter; Profile, badge details and Anı Ağacı read from the Progression contract. The existing /rank path remains backward-compatible.
- Keep Social limited to profile, relationship, community and comment responsibilities; keep Collections under Memories and Intelligence as cross-module client orchestration.
- Maintain the module evidence/verification register in docs/BEN_PLATFORM_MODULE_MATRIX.md; code presence and CI do not replace operational or device acceptance.

## Completion rule

A module is complete only after its domain rules, API persistence, navigation, loading/error/empty states, automated tests, and iOS/Android real-device behavior have been checked. Build packaging and Runflow execution are tracked separately.
