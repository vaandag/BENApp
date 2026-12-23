<?php
declare(strict_types=1);

final class BenLiveV1RouteResponse extends RuntimeException {
  public function __construct(
    public readonly int $status,
    public readonly string $errorCode
  ) {
    parent::__construct($errorCode);
  }
}

function ben_error(
  string $message,
  int $status = 400,
  string $code = 'ERROR'
): void {
  throw new BenLiveV1RouteResponse($status, $code);
}

require __DIR__ . '/../modules/connect/live_sessions.php';
require __DIR__ . '/../modules/connect/routes.php';
require __DIR__ . '/../modules/economy/routes.php';

function assert_live_v1_disabled(callable $dispatch, string $label): void {
  try {
    $dispatch();
  } catch (BenLiveV1RouteResponse $response) {
    if ($response->status !== 410 || $response->errorCode !== 'LIVE_FEATURE_DISABLED') {
      throw new RuntimeException("$label returned the wrong disabled response.");
    }
    return;
  }
  throw new RuntimeException("$label was not disabled by the V1 feature gate.");
}

putenv('BEN_LIVE_BROADCASTING_ENABLED=0');
if (ben_live_broadcasting_enabled()) {
  throw new RuntimeException('Live broadcasting must default to disabled for BEN V1.');
}

$pdo = new PDO('sqlite::memory:');
assert_live_v1_disabled(
  fn() => ben_dispatch_connect_live_routes($pdo, 'live', 'GET', [], []),
  'Live discovery'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_connect_live_routes($pdo, 'live/12/join', 'POST', [], []),
  'Live join'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_connect_live_routes($pdo, 'live/12/chat', 'GET', [], []),
  'Live chat'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_connect_aux_routes($pdo, 'live/ice-servers', 'GET', [], []),
  'Live ICE configuration'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_economy_routes($pdo, 'live/gifts/catalog', 'GET', [], []),
  'Live gift catalogue'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_economy_routes($pdo, 'live/12/gift', 'POST', [], []),
  'Live gift sending'
);
assert_live_v1_disabled(
  fn() => ben_dispatch_economy_routes($pdo, 'creator/earnings', 'GET', [], []),
  'Creator earnings'
);

// The guard is path-specific: ordinary Connect and Economy endpoints are not
// rejected merely because live broadcasting is disabled.
ben_dispatch_connect_live_routes($pdo, 'messages/conversations', 'GET', [], []);
ben_dispatch_connect_aux_routes($pdo, 'regional/messages', 'OPTIONS', [], []);
ben_dispatch_economy_routes($pdo, 'coins/wallet', 'OPTIONS', [], []);

putenv('BEN_LIVE_BROADCASTING_ENABLED=1');
if (!ben_live_broadcasting_enabled()) {
  throw new RuntimeException('A future release must be able to opt in explicitly.');
}

echo "BEN V1 live-broadcast disable tests passed\n";
