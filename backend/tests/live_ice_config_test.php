<?php
declare(strict_types=1);

require __DIR__ . '/../core/http.php';
require __DIR__ . '/../modules/connect/live_sessions.php';

function live_ice_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

function live_ice_set_env(string $key, ?string $value): void {
  if ($value === null) {
    putenv($key);
    return;
  }
  putenv($key . '=' . $value);
}

$originalUrls = getenv('BEN_TURN_URLS');
$originalSecret = getenv('BEN_TURN_SHARED_SECRET');

try {
  live_ice_set_env(
    'BEN_TURN_URLS',
    'turn:turn.example.test:3478?transport=udp, turns:relay.example.test:5349?transport=tcp, stun:ignored.example.test:3478, turn:bad.example.test:70000, turn:turn.example.test:3478?transport=udp'
  );
  live_ice_set_env('BEN_TURN_SHARED_SECRET', 'test-coturn-shared-secret-only-on-server');

  $config = ben_live_ice_server_configuration(42, 1700000000);
  live_ice_expect($config['turn_available'] === true, 'Valid TURN configuration should enable TURN.');
  live_ice_expect(count($config['ice_servers']) === 2, 'The ICE config should contain STUN plus one deduplicated TURN server group.');
  live_ice_expect(
    $config['ice_servers'][0]['urls'] === [
      'stun:stun.l.google.com:19302',
      'stun:stun.cloudflare.com:3478',
    ],
    'Public STUN fallbacks must remain available.'
  );

  $turn = $config['ice_servers'][1];
  live_ice_expect(
    $turn['urls'] === [
      'turn:turn.example.test:3478?transport=udp',
      'turns:relay.example.test:5349?transport=tcp',
    ],
    'Only valid, unique TURN/TURNS URLs should be returned.'
  );
  live_ice_expect($turn['username'] === '1700003600:42', 'TURN username must be short-lived and account-scoped.');
  $expectedCredential = base64_encode(
    hash_hmac('sha1', '1700003600:42', 'test-coturn-shared-secret-only-on-server', true)
  );
  live_ice_expect(
    hash_equals($expectedCredential, (string)$turn['credential']),
    'TURN credential must follow the coturn REST shared-secret HMAC format.'
  );
  live_ice_expect(
    !str_contains(json_encode($config, JSON_UNESCAPED_SLASHES) ?: '', 'test-coturn-shared-secret-only-on-server'),
    'The shared TURN secret must never be included in the client configuration.'
  );

  live_ice_set_env('BEN_TURN_URLS', 'turn:relay.example.test:3478');
  live_ice_set_env('BEN_TURN_SHARED_SECRET', null);
  $withoutSecret = ben_live_ice_server_configuration(42, 1700000000);
  live_ice_expect($withoutSecret['turn_available'] === false && count($withoutSecret['ice_servers']) === 1,
    'TURN must stay disabled when the shared secret is missing.');

  live_ice_set_env('BEN_TURN_URLS', 'stun:relay.example.test:3478,not-a-turn-url,turn:bad.example.test:0');
  live_ice_set_env('BEN_TURN_SHARED_SECRET', 'test-coturn-shared-secret-only-on-server');
  $invalidUrls = ben_live_ice_server_configuration(42, 1700000000);
  live_ice_expect($invalidUrls['turn_available'] === false && count($invalidUrls['ice_servers']) === 1,
    'Invalid TURN URLs must not be exposed as relay servers.');

  $invalidUserRejected = false;
  try {
    ben_live_ice_server_configuration(0, 1700000000);
  } catch (InvalidArgumentException $error) {
    $invalidUserRejected = true;
  }
  live_ice_expect($invalidUserRejected, 'ICE credentials must not be issued for an invalid user ID.');
} finally {
  live_ice_set_env('BEN_TURN_URLS', $originalUrls === false ? null : $originalUrls);
  live_ice_set_env('BEN_TURN_SHARED_SECRET', $originalSecret === false ? null : $originalSecret);
}

echo "Live ICE configuration validates TURN URLs, signs expiring account-scoped credentials and keeps the shared secret private.\\n";
