# BEN World & Live Architecture Notes

## Primary map path

`MainScreen` owns one `Ben3DMapScreen` backed by native MapLibre. The same live map surface is reused on the Profile screen in personal-preview mode; the legacy `MapScreen` / `flutter_map` implementation is deprecated and is not the primary Harita tab.

The 3D MapLibre experience is a product requirement. Do not replace it with a 2D Flutter map while fixing clustering, rendering, or navigation issues.

## Map exploration

- World tiles and location search move between country, city, place, and memory discovery.
- Map viewport memories are fetched through the privacy-aware `memories/map` endpoint.
- Low-zoom density uses the separate privacy-aware `memories/map-density` endpoint.
- Story and permanent-memory filters remain separate from the underlying content type.
- Memory clusters are projected in `MapClusterProjection`; cluster updates should preserve stable selection and avoid radial pin overlap.
- Search is launched from the shared BEN top bar on the Harita tab. Results remain an overlay on the same MapLibre surface.

## Notifications

- `NotificationDestination` interprets notification payload aliases.
- `MainScreen` routes memory, message, user, live, and announcement notifications to their destinations.
- Comment/reply notifications retain both the memory and comment identifiers so the viewer can open the correct comment context.
- Legacy target recovery is deliberately conservative: it only resolves a unique event using actor, recipient, and stored event time.

## Live transport

Publisher: `LiveStudioScreen -> POST live -> peers poll -> create RTCPeerConnection -> SDP/ICE signal`.

Viewer: `LiveViewerScreen -> POST join -> signal poll -> setRemoteDescription -> answer -> remote RTCVideoView`.

PHP signaling is transport-only. STUN is used for connection discovery; public production deployment still needs a TURN service and an appropriate media/SFU layer for reliable internet-scale calls.
