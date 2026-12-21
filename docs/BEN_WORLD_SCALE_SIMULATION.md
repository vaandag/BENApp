# BEN World — 1M scale simulation

## Purpose
A debug-only visual acceptance fixture for the 3D map, sponsored pins and
immersive feed. It represents one million virtual accounts globally, but is
not a network load or concurrency test.

## Dataset
- One million virtual users are aggregated across 35 city regions.
- The map uses 980 representative synthetic memories for city detail.
- The BEN feed shows 70 posts including Story and permanent-memory examples.
- Six sponsor examples are available; two Istanbul campaigns share one
  coordinate to verify they remain independently visible.
- Synthetic identities use `demo-world-` and `demo-ad-` prefixes.

## Isolation
- Toggle exists only in Flutter debug builds.
- All samples are client-side only; there is no seed API, account creation,
  SQLite write, or permanent storage.
- Profile's personal map is excluded.
- The bounded sample does not allocate one million Flutter objects.

## Acceptance
1. Enable **1M DEMO** in the feed or map-layer sheet.
2. Zoom out to inspect city counts; tap a city to zoom into representative pins.
3. Inspect memory pins at detail zoom and ensure they fan apart.
4. Enable sponsored layer; two co-located Istanbul sample ads must stay two pins.
5. Review Stories and the vertical feed, then disable the demo.
