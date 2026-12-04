# BEN Platform — V346 implementation status

**Branch:** `ui/ben-design-system-v1`  
**V346 commit:** [eaf7866](https://github.com/vaandag/BENApp/commit/eaf78661386a5637b3cf6ce457539726f88a6924)

## Completed code changes

- V340: Explore → map-detail protected video playback now goes through `MediaRepositoryContract`; the legacy map route no longer injects `ApiClient`.
- V341: Connect repository no longer exposes generic `get/post/delete` passthroughs; notifications, messages, live sessions and related actions use named operations.
- V342/V344: the deprecated 2D map is documented as out of primary navigation; Media and local sync error handling no longer need screen-level HTTP client imports.
- V343: live gift UI prevents parallel submits; Live Studio/Viewer no longer depend on the concrete ApiClient exception class.
- V345/V346: coin transfer and live gift requests accept sender-scoped idempotency keys. The backend stores unique keys in the coin ledger and live-gift event; retrying the same successful request returns the original result without another debit. Reusing a key for different payload data returns HTTP 409. The live UI holds the same request key across an ambiguous network failure so the user can safely retry.

## Quality verification

- V344 quality gate #127 passed, including PHP checks and Flutter Analyze/tests.
- V345 quality gate #128 passed PHP syntax but failed in the account-deletion test because the initial new migration version sorted before the Connect migration that creates `live_gifts`. The migration was moved to `016_coin_idempotency`, after `013_live_chat_and_notification_targets`.
- V346 quality gate #129 ran the backend behavior checks and the new coin idempotency behavior test successfully, but the schema-migration registry test failed because its expected-version list had not yet been updated. V347 updates that assertion and adds explicit schema-column/index checks.
- The V347 quality gate is required before the new Economy changes can be called verified. No APK/IPA build was started.

## Remaining release dependencies

1. APNs/FCM production credentials and native app registration are deployment-owned; remote push delivery remains unverified until configured and tested.
2. TURN relay credentials/service are deployment-owned; STUN-only signaling can fail on restrictive mobile networks.
3. Real-device checks remain with the app owner: 3D MapLibre camera/location/pin lifecycle, media permissions and upload resume, push delivery/deep links, and wallet balance refresh.
4. BEN Web/desktop and expanded recommendation ranking remain future product scope rather than native Flutter completion gates.

## Product invariants

- Keep only the MapLibre 3D surface active in the five-tab app.
- Preserve BEN | Harita | + | Mesajlar | Profil, turquoise create action, Story/permanent-memory split and Anı Ağacı.
- Only `ui/ben-design-system-v1` is modified; `main` is untouched.
- APK/IPA build workflows remain user-started.

## V352 — Wallet cache consistency

- The live gift flow now consumes the server-confirmed `sender_balance` returned by Economy.
- Authenticated user's cached `BenUser.coins` is updated and persisted after a successful gift.
- Persistence failure does not misreport a confirmed server gift as failed; server balance remains authoritative on next session refresh.

## V354 — Durable live gift retry

- Pending live-gift keys are saved in SharedPreferences using the authenticated account ID and live room ID.
- On reopening a live room, the pending key is restored before another gift can be selected.
- An unresolved request can only be retried with the same gift key; choosing a different gift is blocked until the prior outcome is resolved.
- Definitive 4xx business rejections clear the pending marker; timeouts, rate limits and server errors keep it for safe retry.
