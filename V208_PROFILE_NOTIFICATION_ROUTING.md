# BENApp V208 — Profile and Notification Routing

## Profile surface
- The draggable profile sheet now uses an opaque BEN dark-teal surface, so the 3D map preview does not bleed through profile content.
- The profile notification action reuses the refreshed custom BEN header glyph.

## Notification destinations and lifecycle
- Notification responses now include the destination type, destination ID, actor ID, and optional comment ID.
- Like notifications open the related memory. Comment and reply notifications open that memory with the comments view expanded. Follow notifications open the actor's profile. Live notifications open the related live session.
- Comment notifications created after this update store the relevant comment ID. New message notifications store the sender as their conversation destination. Legacy comment notifications without a precise comment destination are removed during migration.
- Inbox and unread-count reads prune notifications when their target is deleted, expired, blocked, or no longer visible to the recipient.
- Deleting a memory or comment thread removes its related notifications in the same database transaction.
- If a target disappears between inbox refresh and tap, the app deletes that notification instead of opening a notification-detail fallback.
- Added a user-scoped DELETE endpoint for explicit removal of stale notification rows.

## Verification
The CI workflow on this branch runs PHP syntax checks, backend tests, Flutter analysis, and Flutter tests. The notification test covers private-target pruning and deleted-comment cleanup.

## In-app notification UX follow-up
- Destination parsing is isolated in `BenNotificationDestination` and covered by Flutter unit tests for likes, comments, replies, comment likes, follows, messages, live gifts, announcements, and invalid destinations.
- Comment notifications now pass their exact `target_comment_id` through the memory viewer into the comments screen. The relevant comment thread is moved to the top and the target comment is visibly highlighted.
- The inbox reads the server unread count, so the badge does not undercount when older notifications exist beyond the visible 100-row list.
- Added a one-tap “mark all as read” action with optimistic UI and rollback feedback if the API request fails.
