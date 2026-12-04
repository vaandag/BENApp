# BENApp V202 — Invisible Spatial Grid for BEN World

Branch: `ui/ben-design-system-v1`

## BEN World spatial layout

- Adds a deterministic Web-Mercator grid for arranging memory pins in the active MapLibre 3D map.
- Grid cells are invisible. No grid lines, squares, or cell boundaries are drawn for users.
- Cell size follows the current map zoom so pins reorganize naturally as the camera zooms.
- Up to nine memories in a cell are arranged into a compact 3×3 visual layout.
- Denser cells become a count marker; tapping it opens a list of the memories in that cell.
- Tapping an individual pin continues to select its memory and show its existing detail card.
- The layout is display-only. Original latitude/longitude values on memories and in the backend are never modified.
- Reflows happen after camera movement settles and when the memory set changes.
- The legacy 2D MapScreen is not changed. Main navigation continues to use the 3D BEN World screen.

## Tests

- A single pin keeps its original display coordinate.
- Co-located pins receive unique, deterministic grid slots.
- Distant locations remain in separate cells.
- Dense cells are grouped into a selectable cluster.

## Device verification

1. Build and install app version `1.0.0+202`.
2. Open BEN > Harita (3D World).
3. Verify that nearby pins are spaced in neat invisible cells, with no visible grid lines.
4. Zoom in and out; verify that the layout refines as cell size changes.
5. Tap an individual pin and verify the existing memory detail flow.
6. Tap a dense-cell count marker and open a memory from its list.
7. Create a new located memory and verify it appears after the map refresh.
8. Confirm the backend coordinates remain unchanged.
