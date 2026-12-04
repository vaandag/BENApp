# BEN Platform — V355 implementation status

**Branch:** `ui/ben-design-system-v1`  
**Parent:** V354 `771e04705fdc826438dac4591244d97d63fbe50a`

## Identity
- Added `changePassword` to the Identity repository contract and AuthService.
- Settings exposes a current/new/confirmation password dialog.
- Backend requires a valid current bearer session and verifies the current password before updating the hash.
- New password policy is 8–72 bytes, rejects reuse of the current password and uses `PASSWORD_DEFAULT`.
- Password update plus revocation of every other session is one DB transaction. The current session stays active.
- Per-account rate limit: 8 change attempts per hour.
- PHP tests cover wrong current password, weak/reused password, expired session, correct hash update, revocation boundaries and preservation of unrelated sessions.
- Flutter repository tests verify the endpoint payload and local validation.
- Email-verified recovery remains a deployment dependency until a real email provider and verified delivery domain are configured.

## Previously completed in this branch
- Trust bilateral block enforcement on direct profiles and follower/following lists.
- Trust block filtering for legacy/incremental notification feeds and unread counts.
- Economy sender-scoped idempotency for gifts, in-process pending request protection, and cached wallet balance refresh. Durable persistence across app restarts was attempted in V354 but reverted in V356; it remains open.
- Media protected URL retrieval and Connect explicit-operation boundaries.
- MapLibre 3D remains the sole active map. APK/IPA workflows remain user-started.
