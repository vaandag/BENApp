# BEN WORLD — Unified map layers

## Product direction

The primary MapLibre 3D surface is BENApp's spatial discovery canvas. It must
remain calm and readable while personal memories, Stories, sponsor campaigns,
community events, place discovery and future panel-managed content share the
same geographic viewport.

## Layer contract

A map layer must provide:
- a stable key and a canonical item identifier;
- validated latitude/longitude from an authorized API response;
- a layer kind and visual footprint;
- a priority used only for screen-space collision resolution;
- its own tap action and detail destination.

The client projects canonical coordinates with MapLibre. The shared
`WorldMapOverlayLayout` then arranges the visual footprints, preserves the
highest-priority anchors, and shifts collisions into nearby free screen space.
Displaced markers can show a subtle connector back to their exact geographic
anchor. The layout never changes stored coordinates and never removes an item
because the viewport is crowded.

## Current integration

- Memory singles and memory clusters retain the existing zoom-aware
  `MapClusterProjection` and Story/permanent-memory composition.
- Story pins use BEN turquoise; permanent-memory pins use the warm gold accent.
  Personal ownership is shown as a separate badge, so content type remains
  legible in the personal map as well.
- Cluster rings show the relative Story/permanent-memory mix; cluster diameter
  scales gently with its item count.
- Sponsored campaigns retain their API eligibility and viewport bounds.
- Clan community events retain their existing event groups and detail flow. The separate public BEN WORLD Events feed is merged into the same 3D event overlay after source qualification; its visibility does not inherit clan membership rules. The `map/clan-events` feed still covers upcoming events from open clans and private clans only when the viewer is an active member.
- Map event discovery uses its own partial spatial index over active, geolocated clan events; cancelled or unlocated records are excluded from that viewport index.
- Density glows remain a low-priority city-scale discovery layer. On the public map they come from privacy-filtered `memories/map-density` aggregates; the personal preview derives density only from the signed-in user's own memories.
- `WorldMapZoomLevelPolicy` coordinates the density → cluster → individual-pin hand-off: density begins fading at zoom 12.8, memory clusters start above 13.5, density finishes fading at 14.25, and individual memory pins appear from zoom 15. The 13.5–14.25 overlap keeps city context visible while actionable clusters take over; it does not alter sponsor identity or event/place clustering.
- Density-glow footprints are calculated once from zoom and authorized cell count,
  bounded to 40–68 screen pixels, and shared by the rendered circle and
  collision layout. Very dense cells therefore stay readable without
  covering nearby memory pins; memory pins retain the higher overlay priority.
- Memory, density, sponsored, curated-place and community-event visuals use one collision layout in the 3D map overlay.
- On the public map, tapping a memory cluster zooms into its geographic extent so the next detail level can render. A co-located cluster that cannot be separated by zoom opens its gallery; long-press opens the cluster gallery directly. Personal "Ağacım" previews retain tap-to-open and long-press-to-zoom behavior.
- Community-event clusters use the same screen-spread navigation rule: a spatially spread group zooms into its area on tap, a co-located group opens its event list, and long-press always opens the list. Single events still open their detail sheet directly.
- Organic memories, curated places and community events may form zoom-aware
  discovery clusters. Sponsored campaigns are excluded: two nearby ads remain
  two separate gold pins. The collision layout offsets overlapping pins without
  turning ads into numeric clusters.
- Density glows remain a separate low-priority background layer and are not absorbed into actionable content clusters.
- Mixed organic clusters open a regional discovery sheet that lists each
  original item/group and routes selection to its existing detail flow.
- Mixed-cluster rings show the relative share of memories, community events, curated places and supported editorial points around the total count. The center count and existing discovery label remain unchanged; sponsored pins stay independent and are not represented in these rings.
- From zoom 15 onward, memory aggregates expand into individual pins. The
  overlay collision layout fans co-located markers outward with leader lines.
- Aggregated marker counts (for example, a memory tile containing twelve memories) are preserved when that tile joins a larger mixed cluster.
- Cached sponsored and event coordinates are reprojected during camera motion;
  API refresh remains tied to camera idle/debounced viewport changes.
- MapLibre screen-coordinate conversion is processed in batches of up to 32
  points, with one shared permit pool across all layers. Memory tiles, density
  cells, sponsor pins, curated places and community events cannot multiply that
  native bridge concurrency when their refreshes overlap. Results preserve
  input order and isolate a failed point without flooding the native map
  bridge with hundreds of calls.
- Camera projection requests are single-flight and coalesced: when a projection
  is still running, the next gesture-timer tick owns the refresh instead of
  immediately launching another full pass on completion. Camera-idle requests
  still receive a follow-up pass when necessary.
- Memory viewport data, density cells, discovery-shelf data, sponsored
  campaigns, curated places and community events share one debounced viewport
  snapshot after camera idle. Server-backed layer queries therefore use the
  same geographic extent and avoid separate bounds reads for every API layer.
  The settled memory-pin projection also consumes this shared snapshot. During
  active gestures, pin positioning keeps its own camera-specific bounds reads
  so visible memories can follow the moving map without waiting for API idle.
- Viewport identity is normalized to four decimal places. Successful memory,
  density and external-layer responses are cached for 45 seconds; raw records
  are reprojected for the current camera rather than reusing stale screen
  coordinates. A failed request does not poison the cache and can be retried
  on the next settled viewport refresh.
- Public memory viewport and density queries use a partial SQLite spatial index
  containing only geolocated `entry_format='post'` records. Journal-only rows
  are excluded from the index used by public map queries.
- The clan-event map viewport uses a separate partial index for active,
  geolocated events. Public BEN WORLD Events use an independent event model,
  moderation API and active-location index; they do not reuse clan events.
- Both event sources use the same existing cyan 3D map pin and cluster layer.
  Their source-qualified IDs keep them distinct in cache and overlay identity.
  The existing community-event layer toggle controls both feeds.
- Public event detail supports going/interested RSVP and cancellation, displays
  organizer and attendance aggregates, and links to nearby-memory discovery.
  Attendee identities are never projected onto the public map.
- Event organizers and going attendees can open the event-scoped group chat.
  The server checks membership and Trust blocks on every read/send; chat
  notifications link back to the event map detail.
- Going attendees and the organizer receive scheduled 24-hour and one-hour
  in-app reminders through BEN's existing notification feed. Actual delivery
  requires the CLI reminder worker to be scheduled on the server; native
  APNs/FCM push is not part of this source change.
- During a pan/zoom gesture, the nearby memory projection is limited to 96
  points and refreshed on a 120 ms cadence. Once the camera settles, the final
  projection can include up to 300 points. The gesture timer is stopped at
  camera idle; the debounced settled-viewport refresh owns the final public-map
  projection, so idle maps do not continuously repeat native coordinate work.
  Cached privacy-filtered density cells are also reprojected on that 120 ms
  gesture cadence. This is a local MapLibre projection only: it starts no extra
  viewport query or density API request; the settled refresh owns fresh data.
  A shared permit pool caps all concurrent MapLibre coordinate conversions at
  32, even when several map layers refresh together.
- Camera movement revisions invalidate in-flight API responses and screen-space
  projections, so results computed against an earlier camera cannot overwrite
  the current pin positions. Projection passes remain single-flight/coalesced
  during gestures; the settled-camera pass restores full detail.
- Place discovery follows a country/region → city → district → neighbourhood → venue zoom hierarchy. Results with meaningful provider bounds are fitted into the usable map area; point-like or degenerate bounds use point navigation and the current visible viewport for discovery.
- Bounds fitting leaves room for map controls and the discovery shelf, then restores BEN's 3D tilt and bearing. The same navigation path is used by explicit place search and the current-region city overview.
- The map's layer sheet can independently hide or show memories/density,
  sponsored businesses, BEN World curated places and community events. Hidden
  layers stop their relevant viewport refresh/projection work.
- Overlay collision scoring uses a screen-space spatial hash sized
  from the largest visible marker footprint. Each candidate placement checks
  only its current and neighbouring cells, while retaining the existing
  priority order, radial alternatives, exact overlap penalty and
  keep-every-item fallback. This avoids rescanning every earlier placement for
  each radial position when a dense viewport contains many memory-density
  glows and map pins.
- Overlay placement avoids the upper map controls and lower discovery shelf.
  Displaced markers animate into position and keep a thin leader line to the
  true geographic coordinate.

## Panel-managed BEN World places

The first panel-managed content layer is now implemented separately from
sponsored campaigns:
- `world_featured_places` stores curated points with the kinds
  `featured_place`, `public_point`, `event_zone` and `editorial`.
- Admin routes use `admin/map/featured-places` for listing/creating
  drafts and `admin/map/featured-places/{id}/status` for publication
  status changes. The server authorizes every write.
- Public map discovery uses `map/featured-places` and returns only
  active, in-date items inside the requested viewport.
- The app's BEN Control centre has a separate Mekânlar screen. Each new item is
  saved as a draft; admins explicitly activate, pause or end it.
- On the map, these points have their own visual identity, details sheet and
  visibility switch. They do not masquerade as sponsored business pins.

Future layer types such as partner locations, temporary notices or other BEN
editorial content should extend this typed contract rather than adding
uncoordinated map overlays. Every new type must retain server authorization,
moderation, scheduling, viewport bounds and status checks.

## Place context and nearby discovery
- Selecting an ordinary geocoder result (for example a named landmark
  or venue) now opens the same place-context experience after preserving the
  existing 3D camera navigation. It queries a compact server-side area around
  the selected coordinates instead of reusing records from the previous
  viewport.
- The place lookup requests at most 300 nearby memories across bounded pages
  within 450 metres and up to 120 authorized clan-event and public World Event
  candidates within 700 metres; the sheet then shows the nearest four memories
  and three events.
- Query extents are antimeridian-aware. A failed content request is reported
  separately and does not prevent the other layer from loading.

- Tapping a BEN-curated place keeps its editorial/public-point identity and
  opens the existing place detail sheet.
- When the corresponding layers have successful data, the place sheet can
  show up to four nearby authorized memories within 450 metres and up to three
  nearby events within 700 metres across the clan and public World Event feeds.
  Results are selected by geographic distance, not marker screen position.
- Signed-in users can submit a public event proposal from the selected place
  sheet. The form uses that geocoder result's name and coordinates; the API
  stores the proposal as pending until administrator review.
- A nearby memory opens its existing memory selection/detail flow; a nearby
  event opens its existing event detail flow. No additional private or
  off-viewport data is fetched for this preview.
- If a layer is hidden, its viewport query has not succeeded, or no nearby
  records exist, that section is omitted instead of showing invented content.
- Sponsored business details remain a separate, explicitly sponsored sheet.
  Sponsor data is never merged into the curated-place context.

## Coordinate and projection safety

- All map-layer API coordinates use the shared
  `WorldMapGeoCoordinate.tryParse` policy. Missing, malformed, non-finite and
  out-of-range latitude/longitude values are discarded before reaching the
  MapLibre bridge.
- Cached gesture projections and settled viewport results use the same
  `WorldMapProjectedPointPolicy` screen buffer, preventing layer-specific
  edge cut-offs as pins cross the viewport boundary during camera movement.
- The policy is MapLibre-independent and tested for geographic bounds,
  malformed input, finite screen positions and inclusive buffer edges.

## Presentation boundary

- The mixed-content cluster badge is an isolated presentation widget. It owns
  only its ring/count rendering, accessibility label and tap/long-press
  affordances; screen-space projection, cluster membership and navigation
  remain in the map screen and domain policies.
- Widget tests cover the mixed-layer label, count overflow and both gestures,
  so future visual refinements do not need to exercise the entire MapLibre
  screen.

## Visual rules

- Organic memories remain the strongest everyday map signal.
- Sponsored content is visibly labelled and uses the existing restrained gold
  accent rather than mimicking a personal memory.
- Community events retain their turquoise identity.
- Density fields sit behind point markers.
- Individual memory, sponsored, curated-place and event pins use bottom-tip
  anchoring: the visible pointer tip, not the card center, is aligned to the
  MapLibre-projected latitude/longitude. Cluster badges and density glows remain
  center-anchored at their aggregate geographic point.
- Pin footprints are defined once by `WorldMapOverlayGeometry` and reused by
  both the collision candidates and the rendered widgets. Geometry tests keep
  the card, pointer tail and full hit target in sync as these visuals evolve.
- Actionable pins scale progressively from a compact city-overview footprint
  to their full street-discovery size. The layout animates both position and
  footprint, while bottom-center fitting keeps each visible tail on its
  geographic anchor throughout the resize.
- Mixed-content and memory clusters use the larger of the zoom-derived radius
  and the scaled pin footprint. This groups markers before their cards collide
  and keeps decluttering calculations aligned with the rendered dimensions.
- Cluster widget keys are derived from sorted member identities, not API
  response order. Reordered viewport results therefore preserve the same
  animated overlay while its membership is unchanged.
- Mixed clusters with meaningful spatial spread zoom toward their geographic
  center on tap, allowing the next zoom level to reveal smaller groups. A
  long-press opens the full mixed-content list immediately. Co-located items
  open that list on tap instead of triggering a pointless camera movement.
- Collision placement compares and connects the rendered pin tip to the true
  coordinate. A displaced pin's leader line terminates at its actual tip, and
  the tip carries a restrained layer-colored glow for precise visual reading.
- A displaced marker keeps a thin, low-contrast leader line to its anchor.
- Map gestures, 3D buildings, camera pitch and the BEN bottom navigation stay
  unchanged.
