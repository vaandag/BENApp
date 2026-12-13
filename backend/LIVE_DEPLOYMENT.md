# BEN live deployment notes

## Current transport model

BEN live currently uses WebRTC peer-to-peer fan-out: each viewer has a direct peer connection to the host. The PHP API exchanges offers, answers, and ICE candidates; it is not a media server and does not mix or relay video itself.

This is suitable for controlled tests and small audiences, but host upload and CPU/network load increase with each viewer. Do not treat this topology as a globally scalable broadcast service. For larger audiences, plan an SFU media layer (self-hosted or managed) and keep the PHP API responsible for account, room, and authorization state.

## TURN configuration

STUN alone cannot establish every network path. Configure a TURN service for production and set these server-side environment variables:

- `BEN_TURN_URLS`: comma-separated `turn:` / `turns:` URLs.
- `BEN_TURN_SHARED_SECRET`: the Coturn REST shared secret.

The secret must remain on the PHP server. The API creates short-lived per-user credentials; never add the shared secret to Flutter `--dart-define`, source control, or app configuration.

Without TURN, some mobile carrier, corporate, and restrictive NAT paths will fail.

## Session lifecycle

The host sends heartbeats every 12 seconds. The API ends live rooms after 75 seconds without a fresh host heartbeat, removes expired peers after 90 seconds, and clears orphaned signaling records during live discovery, joins, and viewer polling. The longer host lease tolerates short mobile-network and app-resume gaps; it does not keep a genuinely abandoned room alive indefinitely.

## Reliable signaling and viewer recovery

New Flutter clients request `live/{id}/signals?peer_id=...&ack_mode=1`. In this mode, the API retains offer, answer and ICE-candidate rows until the receiving peer posts their IDs to `live/{id}/signals/ack`. The client acknowledges only after it has applied the description/candidate or safely queued it locally. A failed acknowledgement causes at-least-once redelivery; clients keep recently processed IDs so an HTTP retry does not apply the same SDP/ICE event twice.

Older clients that omit `ack_mode=1` retain the historical read-and-delete behavior. This keeps the endpoint compatible during staged mobile rollouts. Acknowledgements are scoped to the authenticated user, live room and receiving peer; a peer cannot delete another peer's signals.

The viewer now pauses polling while the app is backgrounded, rejoins with a fresh peer ID on resume, and retries transient media/signal failures with bounded backoff. A short `disconnected` state gets an eight-second grace period before rejoining. Host signaling also resumes immediately when the app returns to the foreground. These client retries do not restart a broadcast after the server has ended its room.

Direct messages and live chat still use foreground-aware HTTP polling (rather than WebSockets): conversations poll every five seconds, the inbox every twelve seconds, and live chat every six seconds with a slower interval after HTTP 429. This is near-real-time polling, not instantaneous push delivery. Push notifications remain a separate wake-up/alert channel and should not be treated as the message transport.

## Production checks

1. Set and rotate TURN credentials in the server environment.
2. Confirm HTTPS and valid TLS for the API and TURN/TLS endpoint.
3. Test host/viewer on separate mobile networks, not only the same Wi-Fi.
4. Test host app termination, network loss, viewer leave, and host stop.
5. Load-test audience limits before public promotion; P2P host fan-out is not designed for very large audiences.
