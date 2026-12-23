# BEN Live Economy — Product & Technical Blueprint (V1)

> Product scope update (2026-12-24): Live broadcasting, live gifts and creator earnings are deferred beyond BENApp V1. This document is retained as historical design exploration only; its planned features are not current V1 delivery requirements.

## Goal

Turn BEN Live into a creator-and-viewer economy, inspired by the interaction pattern in the supplied live-stream recording, while retaining BEN's teal/dark visual identity and global live-stream scope.

This is a product/engineering blueprint, not a claim that payments or creator payouts are already implemented.

## Reference interaction observed

The supplied recording shows:
- A full-screen live video with host identity, follow/join affordances and viewer count at the top.
- Chat and viewer activity layered over the video.
- Persistent bottom actions for comment, reactions, gifts and sharing.
- A gift drawer with categories, illustrated gifts, visible coin prices and a prominent top-up action.
- Gift/reward progress messaging and live-event style affordances.

BEN should reproduce the interaction model, not copy another product's branding or artwork.

## Current implementation audit

Existing code already provides a useful foundation:
- `backend/modules/economy/coins.php` atomically transfers internal coins for live gifts.
- The first implementation expanded the server-owned catalogue to nine gifts across Popular, Basic, Premium, Special and Legendary categories; prices remain server-defined.
- A live gift debits the sender's `users.coins`, writes `coin_transactions` and `live_gifts`, creates a separate pending `creator_earnings_ledger` reward and notifies the host in one transaction. It no longer credits the host's spendable `users.coins` balance.
- The operation is idempotent when the client supplies a request key.
- The live viewer now loads the server catalogue into a category-filtered gift drawer, displays current balance and total price, supports quantities from 1 to 99, and retains the pending-gift retry store to avoid accidental double charging.
- New live gifts create separate pending creator reward-coin records; they do not increase the host's spendable coin wallet.
- Existing historical gift rows are backfilled into the reward table as `legacy`, so old transfers are not counted as new rewards.
- The authenticated `GET creator/earnings` endpoint returns total, pending, settled and legacy gift-coin counts, always with `withdrawable_amount=0` and `cash_payout_enabled=false`.
- The live studio shows the creator's gift-coin total in its header and opens a breakdown sheet; this is explicitly labeled non-cash and non-withdrawable.
- Live chat polling now returns recent gift events including quantity and total coin amount.
- The economy repository exposes server catalogue retrieval, coin transfer and quantity-aware live-gift calls.

Not yet implemented/verified:
- Apple App Store / Google Play in-app purchase products and server-side purchase receipt/token verification.
- A top-up package catalogue, purchase history and refund/revocation reconciliation.
- Cash conversion and payout. New gifts create a separate creator reward-coin ledger; cash payout is explicitly disabled.
- Platform commission, creator share, settlement rules, payout eligibility, identity/tax checks and payout execution.
- Animated full-screen gift assets/effects, multi-send bursts, live rankings and event mechanics.
- Production payment-provider configuration and real-device purchase sandbox tests.

## Product modules

### 1. Live room experience
- Full-screen video; host avatar/name, follow action, live title/category, viewer count and room status.
- Scrolling chat with join, follow, like and gift activity events.
- Bottom actions: comment, tap-to-like, gift, share, guest/connection request.
- Gift drawer slides up without closing or interrupting the stream.
- Host controls: mute/remove viewer, block, report, slow mode, moderator assignment and end-live confirmation.
- Multi-guest/co-host mode is a later capability and must not destabilize the one-host stream.

### 2. Gift catalogue and sending
- Server-owned catalogue: stable key, localized name, category, coin price, asset/animation reference, effect tier, availability window and enabled flag.
- Initial categories: Popular, Basic, Premium, Animated, Seasonal and BEN Exclusive.
- Gift card shows animation/illustration, name and exact coin cost.
- Quantity selector and send confirmation show total cost before debit.
- Gift event appears in chat and as an overlay/effect for all participants.
- High-tier gifts may trigger full-screen effects, but effects must be rate-limited and have reduced-motion/low-bandwidth fallbacks.
- Gift sending remains server-authoritative, atomic and idempotent.

### 3. Coin wallet and top-up
- Wallet shows available coin balance, top-up entry, transaction history and pending/refunded purchase states.
- Packages and localized prices are configured server-side and mapped to App Store / Google Play product IDs.
- Client initiates native store purchase; backend verifies the signed Apple transaction or Google Play purchase token before crediting coins.
- Purchase token/order ID is unique and idempotent. Never credit coins based only on a client-supplied success flag.
- Handle pending, cancelled, failed, refunded, revoked and duplicate purchase notifications.
- Do not sell coins through an external payment flow inside iOS/Android where store policy requires in-app purchase.

### 4. Creator earnings and settlement
- Keep viewer coins separate from creator earnings.
- On a successful gift, debit viewer coins and credit a creator-earnings ledger in the same database transaction; record gross coin value, platform share, creator share, gift, sender, host and live room.
- Creator dashboard: estimated earnings, settled earnings, pending balance, gift history and live-session summary.
- Payout is a separate, auditable process with eligibility checks, identity/tax information, minimum threshold, hold/reversal handling and a supported payout provider.
- Platform fee and creator share are configuration/business decisions; do not hard-code a percentage before approval and legal/accounting review.
- Refunded purchases, fraud, chargebacks and policy violations must be handled without silently creating negative or duplicate balances.

### 5. Retention and creator tools
- Live goals (e.g. community target), session gift milestones and opt-in event campaigns.
- Weekly/daily live leaderboards and top supporters, with privacy controls and anti-manipulation rules.
- Follow reminders and notification preferences; no spammy forced notifications.
- Creator analytics: unique viewers, watch duration, follows, chat activity, gifts and net earnings.
- All leaderboards must use server-calculated, abuse-resistant data.

## Data and API design direction

Introduce a ledger-first model rather than treating the `users.coins` field as the full economy:
- `coin_products`: package/product mapping and availability.
- `coin_purchases`: store, product ID, transaction/order ID, token hash/reference, status, credited amount and verification timestamps.
- `coin_ledger`: immutable credit/debit/refund entries with unique idempotency reference and source.
- `live_gift_catalog`: server-owned gift definitions and pricing.
- `live_gifts`: gift event, quantity, total coin debit, host and room; extend existing table compatibly.
- `creator_earnings_ledger`: gross, platform share, creator share, status and source gift.
- `creator_payouts`: request, eligibility/status, provider reference and audit trail.
- Store notification/webhook inbox with unique provider event IDs to make purchase/refund processing idempotent.

Suggested API groups:
- `GET economy/wallet`
- `GET economy/coin-products`
- `POST economy/purchases/verify` (store-specific verification, server authoritative)
- `GET economy/transactions`
- `GET live/gifts/catalog`
- `POST live/{id}/gift` (gift key + quantity + idempotency key)
- `GET creator/earnings`
- `GET creator/payouts`
- `POST creator/payouts` (only after compliance/provider work is complete)

The existing `live/{id}/gift` route should be evolved compatibly; do not break existing clients during migration.

## Security, compliance and reliability gates

- Never trust client-provided coin balances, gift prices, package prices, creator share or payment success.
- Every balance mutation is server-side, transactional, ledger-backed and idempotent.
- Verify store purchase signatures/tokens on the backend; validate app/package identity, product, quantity, environment and transaction state.
- Add refund/revocation processing and reconciliation jobs.
- Rate-limit gifts, top-ups, chat and repeated high-value actions; detect self-gifting, collusion and abnormal velocity.
- Protect account deletion, blocked-user rules, reporting and moderation across all new tables.
- Publish clear coin expiry/refund, virtual item, creator earnings and payout terms before enabling real-money transactions.
- Do not launch creator cash-out until legal, tax, identity and provider requirements are resolved.

## Delivery sequence

1. **Audit and foundation:** schema compatibility, ledger invariants, catalogue endpoint and tests.
2. **Gift experience:** catalogue UI, quantity, animations, overlay events and reliable retry.
3. **Wallet:** balance/history and store product catalogue.
4. **Store purchases:** Apple/Google sandbox verification, duplicate/refund/revoke tests.
5. **Creator earnings:** separate ledger, creator dashboard and accounting reconciliation.
6. **Payouts:** compliance/provider integration and end-to-end settlement tests.
7. **Retention/live polish:** goals, rankings, events, moderation and performance.

## Acceptance criteria

A module is not complete until automated tests cover success, insufficient balance, duplicate request, replay, concurrent sends, ended room, blocked users, refund/revocation and account deletion as applicable; UI tests cover loading/error/empty states; and real-device sandbox tests validate Apple and Google purchase flows. Live media still requires a two-device, cross-network test with TURN configured.

APK/IPA generation and physical-device acceptance remain with the project owner; this workstream should not interrupt feature implementation by repeatedly requesting store builds.


## Implementation progress — 13 December 2026

Completed in the first implementation slice:
- Added a server-owned nine-item gift catalogue and authenticated `GET live/gifts/catalog` endpoint.
- Added quantity support (1–99) and server-calculated total price to `POST live/{id}/gift`; the client cannot set the price.
- Added a schema migration for the gift quantity field using a globally unique migration version.
- Preserved atomic sender debit, host credit, transaction ledger, live gift event and host notification.
- Idempotency now validates the room, receiver, gift key, total amount and quantity before returning an earlier receipt.
- The chat feed returns quantity, and the gift drawer renders catalogue categories, current coin balance, unit price, quantity controls and total price.
- Added/expanded PHP and Flutter tests for multi-quantity gift accounting, catalog retrieval, chat-feed quantity and request validation.

Still not implemented:
- Real-money top-ups through Apple/Google in-app purchase with backend receipt verification, refund and revocation handling.
- Real-money creator settlement/payout, eligibility, identity/tax checks and the supported payout provider. Creator rewards remain non-cash pending gift coins.
- Animated full-screen gift effects, multi-send visual bursts, live goals, rankings and creator analytics.
- Production device and store-sandbox acceptance.

This progress entry describes code committed to the development branch; it does not mean it is deployed to the production server.


## Implementation progress — 13 December 2026 (creator reward separation)

- Added `creator_earnings_ledger` with one unique reward record per live gift, creator/sender/room references, gift key, quantity, gross gift-coin amount and status.
- The migration backfills old live gifts as `legacy`, keeping prior wallet transfers separate from the new rewards model.
- New live gifts now debit the viewer's spendable coins and write pending creator gift coins atomically; the host's spendable `users.coins` is no longer credited.
- Added authenticated `GET creator/earnings`; it exposes total, pending, settled and legacy gift coins, while cash payout remains explicitly disabled.
- Account deletion removes creator reward records linked to the deleted account or its live rooms.
- The Live Studio header now displays the pending gift-coin total and opens a breakdown with a clear non-cash/non-withdrawable disclaimer.

This is still an internal gift-coin reward ledger, not money owed in a fiat currency, and no withdrawal operation exists. Do not expose cash conversion or enable payout until business, legal, tax, identity and payout-provider work is complete.

## Implementation progress — 13 December 2026 (profile economy access)

- Added a BEN Economy section to the personal profile with direct navigation to the coin wallet and creator reward dashboard.
- Injected the existing economy repository from the application dependency graph; screens do not create their own API clients.
- Added a dedicated creator earnings screen showing total, pending, settled and legacy gift-coin amounts, the recent gift ledger, sender, quantity, status and date.
- The screen explicitly states that these are virtual gift coins, not cash, and that cash withdrawal/conversion is disabled.
- Added widget tests for populated history, an empty history and recoverable API errors.
- This profile integration does not enable store purchases or cash payouts. The purchase verification endpoint remains closed until trusted Apple/Google server verification is configured.
