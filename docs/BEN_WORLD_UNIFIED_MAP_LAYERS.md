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
- Community events retain their event groups and detail flow.
- Density glows remain a low-priority city-scale discovery layer.
- All four visual layers use one collision layout in the 3D map overlay.
- Cached sponsored and event coordinates are reprojected during camera motion;
  API refresh remains tied to camera idle/debounced viewport changes.
- The map's layer sheet can independently hide or show memories, sponsored
  businesses and community events. Hidden layers stop their relevant viewport
  refresh/projection work.
- Overlay placement avoids the upper map controls and lower discovery shelf.
  Displaced markers animate into position and keep a thin leader line to the
  true geographic coordinate.

## Future admin-panel content

Future items such as promoted places, public gathering points, featured
locations, temporary event zones, partner locations or BEN editorial markers
must join through a typed layer adapter. The adapter must not bypass API
authorization, moderation, scheduling, viewport bounds or status checks.
The current implementation provides the client-side placement contract; it
does not claim that these future server endpoints or admin controls already
exist.

## Visual rules

- Organic memories remain the strongest everyday map signal.
- Sponsored content is visibly labelled and uses the existing restrained gold
  accent rather than mimicking a personal memory.
- Community events retain their turquoise identity.
- Density fields sit behind point markers.
- A displaced marker keeps a thin, low-contrast leader line to its anchor.
- Map gestures, 3D buildings, camera pitch and the BEN bottom navigation stay
  unchanged.
