# BENApp V227 — Unified Memory UI

## Purpose
A consistency repair across feed memory cards, the immersive memory viewer, comment threads and legacy memory lists. This is a UI consolidation pass, not a navigation or map rewrite.

## Changes
- Feed and full-screen memory actions now use one shared action bar with the same labels, icons, spacing, active states and hit areas.
- Pinning is labelled consistently as **Sabitle**. Like and comment counts remain visible, and map navigation remains available from feed cards.
- The full-screen text-memory card now reuses the same BENTextCardFrame and typography as the feed card.
- Removed the decorative, non-interactive heart/comment/share row from inside the text-memory artwork. Real actions remain only in the shared action bar.
- Removed the undefined `sans` theme font-family reference so text styles inherit Flutter's actual platform typography rather than a font family that is not bundled by the app.
- Reduced visual noise in comment cards and unified the comment composer surface and send control.
- Replaced the legacy red/purple outer memory-card treatment with BEN's dark teal surface palette.
- Preserved the 3D MapLibre map, the five-item navigation structure and the turquoise center create action.

## Validation
A focused widget test covers the shared action labels and callbacks. Full Flutter analysis, test suite and PHP checks are expected from the repository CI workflow.
