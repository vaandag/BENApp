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

Still outstanding: administrator review UI, event editing, reminders and
notifications, event chat, media/cover uploads, abuse reporting and physical
device QA. The API and first map client flow are not a finished event product
until those remaining lifecycle operations are built and exercised in staging.

