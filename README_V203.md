# BENApp V203 — BEN World Discovery Flow

Branch: `ui/ben-design-system-v1`

## Map-based memory discovery

- Adds a compact horizontal discovery shelf to the active 3D MapLibre world.
- The shelf is populated from memories within the currently visible map viewport, with a small geographic edge buffer.
- Visible memories are ordered by distance from the current camera target; up to eight cards are shown at a time.
- The count reflects all located memories inside the current viewport, even when more than eight are available to browse.
- The shelf refreshes after the camera settles, not on every camera movement frame.
- Selecting a card uses the existing memory selection and detail-card flow. Closing the selected card returns to the discovery shelf.
- When the current viewport has no memories, the user can jump directly to the nearest located memory.
- The existing 3D pin layout, invisible spatial grid, original GPS coordinates, memory model, backend API and active 2D screen are not changed by this feature.
- If the native visible-region query is unavailable, the map remains usable and keeps its existing pin interactions.

## Future sponsored venue treatment

This is a design rule for a future venue-advertising system; sponsored venue records and ad delivery are not implemented in V203.

- Ordinary memory pins retain BEN turquoise styling.
- Paid venue pins should use a distinct red/coral treatment so they stand out among memories.
- Sponsored venues must carry a clear **Sponsorlu Mekân** label when selected; paid placement must never look like an ordinary user memory.
- Sponsored pins should be frequency- and density-limited within a viewport so advertising does not overwhelm organic discovery.
- The sponsored pin style must remain separate from the memory grid and must not modify the original coordinates of a venue or memory.

## Verification checklist

- Pan the 3D map and confirm that the discovery cards change to match the visible area after movement settles.
- Confirm that cards are ordered by distance from the camera target.
- Tap a discovery card and confirm the existing selected-memory card and full-screen viewer still work.
- Close the selected-memory card and confirm the discovery shelf returns.
- Pan to an area without memories and use the nearest-memory action.
- Confirm normal pins remain turquoise and the invisible spatial grid remains invisible.
- Verify Android and iOS native MapLibre behavior separately; CI success does not replace device-level visual testing.
