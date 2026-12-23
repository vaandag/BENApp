# BENApp API compatibility inventory

This checklist tracks the current Flutter API adapters and PHP route dispatchers.
The Flutter client uses an API root ending in /api; endpoint names and response
contracts must be preserved during cutover.

## Identity
- [x] POST auth/register
- [x] POST auth/login
- [x] GET auth/me
- [x] POST auth/logout
- [x] POST account/password
- [ ] POST auth/password/recovery/request
- [ ] POST auth/password/recovery/complete
- [ ] POST account/delete
- [ ] POST account/deletion/request
- [ ] POST account/deletion/confirm

## Memories and map
- [ ] GET memories
- [ ] GET memories/map
- [ ] GET memories/map-density
- [ ] GET memories/{id}
- [ ] POST memories
- [ ] POST memories/{id}/edit
- [ ] DELETE memories/{id}
- [ ] POST memories/{id}/like
- [ ] POST memories/{id}/save
- [ ] memory collection CRUD and ordering

## Media and trust
- [ ] POST uploads/avatar
- [ ] POST uploads/media
- [ ] GET media/{filename} with private authorization and byte-range behavior
- [ ] user block/unblock and blocks list
- [ ] privacy/settings
- [ ] reports and moderation queue
- [ ] media moderation upload quarantine, review and approve/reject

## Social
- [ ] user search/profile/profile edit
- [ ] followers/following/follow actions
- [ ] comments, replies, editing, deletion and reactions
- [ ] clans, members, messages, events, missions and contributions
- [ ] bilateral block filtering on every discovery surface

## Connect
- [ ] conversation and message list/send/read/edit/delete
- [ ] notification list/feed/unread/read/delete/device registration
- [ ] live session create/list/join/peers/heartbeat/leave/stop
- [ ] WebRTC signaling, acknowledgements and ICE/TURN credential delivery
- [ ] live chat and regional messages
- [ ] admin announcement history and delivery

## Economy, progression and World
- [ ] XP, levels, progress and badges
- [ ] coin wallet, gifts, purchases, transaction ledger and creator earnings
- [ ] map ads and admin lifecycle
- [ ] featured places
- [ ] place search and region resolution/cache
- [ ] public World events, moderation, RSVP, chat, reminders and reports

## Acceptance rule

Every unchecked item blocks the production API switch. Each checked route must
have request/response fixtures, authorization/privacy tests, migration coverage,
and an integration test using the exact route called by Flutter.
