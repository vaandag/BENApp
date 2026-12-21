# BEN WORLD — Public Events

## Independent event model

Public BEN WORLD events are separate from private/open clan activities.
The service uses world_events and world_event_attendees; clan_events and
clan_event_attendees remain unchanged.

## API

- GET /api/world/events?south=...&west=...&north=...&east=... — active events in
  the visible map viewport, capped at 120. A west value greater than east
  represents an antimeridian-crossing viewport. An optional category narrows
  the result.
- POST /api/world/events — authenticated proposal. The server accepts title,
  description, category, location_name, latitude, longitude, starts_at,
  ends_at and optional capacity. The status field supplied by a client is
  ignored; every proposal starts as pending.
- GET /api/world/events/{id} — an active public event or the organizer's own
  pending proposal.
- POST /api/world/events/{id}/rsvp — status is going, interested or cancel.
  Capacity is checked inside a transaction after acquiring SQLite's write
  reservation.
- POST /api/world/events/{id}/edit — organizer-only update for a future pending
  or active event. Every edit returns the event to pending moderation.
- POST /api/world/events/{id}/cancel — organizer or administrator cancellation.
- GET /api/admin/world-events?status=pending — bounded administrator queue.
- POST /api/admin/world-events/{id}/status — status is active, rejected or
  cancelled. Decisions record reviewer identity, time and optional note.

## Server policy

- Event categories are concert, festival, meetup, exhibition, sports, walking,
  workshop, community and other.
- Titles are 3–90 characters; descriptions are capped at 2,000 characters;
  location names are 2–160 characters.
- Coordinates are range-checked. Starts must be in the next 365 days and
  duration cannot exceed seven days.
- Capacity is optional; when supplied it must be between 2 and 100,000.
- Only active, not-yet-ended events are returned to public map discovery.
- The map response contains attendance aggregates and the signed-in viewer's
  own RSVP state, never a list of attendee identities.
- Mutual block relationships suppress the organizer's event from the viewer
  and prevent RSVP.
- User submissions are rate-limited and pass the configured BEN text filter.
- An administrator must approve a proposal before it becomes a public pin.

## Database

Append-only migration 032_world_events creates the event and attendee tables,
the partial active-location index used by map viewport queries, a moderation
queue index, organizer lookup index and attendee lookup index.

## Flutter map integration

The initial client integration is connected to the existing 3D MapLibre event
overlay and shared collision/cluster layout:

- The existing "Topluluk etkinlikleri" layer switch controls both clan
  activities and public BEN WORLD events. The clan endpoint and detail flow
  remain independent.
- Public events use the current cyan event-pin geometry, projection,
  collision handling and cluster navigation. Source-qualified IDs keep a
  public event distinct from a clan event even when numeric IDs match.
- Selecting a place from the existing geocoder opens its place-context sheet.
  Signed-in users can propose an event at that named place; its coordinates
  are taken from the selected place result rather than manually typed.
- The proposal form supports title, description, category, start date/time,
  duration and optional capacity. All proposals remain pending until an
  administrator approves them.
- Public event detail shows organizer, location, category, schedule and
  attendance totals. Going/interested RSVP and cancellation use the dedicated
  event endpoint, without exposing attendee identities.
- Selecting the event's nearby-memory action reuses the existing map memory
  discovery path.

## BEN Control review queue

BEN Control Center includes a dedicated "Etkinlikler" section. It retrieves up
to 200 entries per status and supports:

- Reviewing pending proposals with organizer, category, place, schedule,
  description, capacity and attendee aggregate counts.
- Publishing an eligible proposal after an explicit admin action, with an
  optional review note.
- Rejecting a proposal with an optional reason.
- Cancelling a published event with an optional cancellation note.
- Filtering records by pending, active, rejected and cancelled status.

The server re-checks administrator authorization and publication eligibility;
the client screen is not an authorization boundary. Existing profile access
and BEN's five primary tabs remain unchanged.

## Reminders and event group chat

- Users with a `going` RSVP and the event organizer are scheduled for two
  in-app reminders: 24 hours and one hour before the event starts.
- Reminder rows are unique per event, account and reminder window. The worker
  claims each due row and inserts its notification in one transaction, so
  worker retries do not duplicate the same alert.
- Due reminders are added to BEN's existing notification feed with a
  `world_event` destination. The existing foreground notification polling
  discovers them; the backend does not currently send APNs/FCM native push.
- The reminder worker is
  `backend/tools/dispatch_world_event_reminders.php`. Production scheduling
  requires a server cron entry, for example:
  `*/5 * * * * /usr/bin/php /path/to/BENApp/backend/tools/dispatch_world_event_reminders.php`.
  The repository change does not install that cron entry on a server.
- Event chat uses its own `world_event_chat_messages` table and API. Only the
  organizer and users whose RSVP is `going` can read/write; interested or
  cancelled users cannot. Event status, end time and bilateral Trust blocks
  are checked server-side.
- Group messages create one unread event-chat notification per recipient
  until that person opens the event chat. Opening the chat clears the group's
  outstanding event-chat alert, and a later message can create a fresh alert.
- Event cancellation clears pending reminders and notifies the organizer and
  attendees. Approval/rejection also creates an organizer status notification.

- Organizers can edit their own pending or active future events. Any update
  resets reviewer metadata and returns the event to pending, removing the map
  pin and closing event chat until approval. Existing RSVP identities are kept;
  stale reminder rows are cleared and fresh reminders are scheduled after
  reapproval. Existing attendees receive an in-app status notification.
- The edit form retains the original map pin coordinates; changing the event's
  physical location still requires a new place selection flow and is not
  exposed as free-form coordinate entry.

Still outstanding: native APNs/FCM push transport, event cover/media uploads,
abuse reporting, moderation workflow QA in staging and physical device QA. No production migration or server cron installation is implied by
these source changes.


## Trust reporting

- Event details expose a report action for users other than the organizer.
- Incoming event-chat messages expose a report action; a user's own messages
  do not show the action.
- Both target types use the existing BEN Trust `content_reports` queue:
  `world_event` and `world_event_chat_message`. No parallel report store or
  separate moderation dashboard is introduced.
- The API verifies that the target exists and rejects self-reports. The admin
  queue displays the event title/place or reported chat text and author, plus
  the parent event title for chat-message reports.
- Moderators resolve or reject these reports through the existing Trust
  workflow. Reporting does not automatically delete content or suspend users.
