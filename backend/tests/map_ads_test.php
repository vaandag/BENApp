<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/map_ads.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$base = [
  'business_name' => 'BEN Test Cafe',
  'category' => 'Kafe',
  'address' => 'Test Street 1, Istanbul, Türkiye',
  'description' => 'Coffee and memories.',
  'lat' => 41.0082,
  'lng' => 28.9784,
  'image_url' => 'https://example.com/cafe.jpg',
  'website_url' => 'https://example.com',
  'starts_at' => '2026-01-01 00:00:00',
  'ends_at' => '2030-01-01 00:00:00',
];
// Offset-bearing timestamps are converted to UTC, independent of PHP's
// configured timezone. This prevents local-device time from becoming a
// false future schedule when SQLite compares against CURRENT_TIMESTAMP.
$utc = new DateTimeZone('UTC');
$offset = new DateTimeZone('+03:00');
$offsetStart = (new DateTimeImmutable('now', $utc))
  ->modify('-1 hour')->setTimezone($offset)->format('Y-m-d\\TH:i:sP');
$offsetEnd = (new DateTimeImmutable('now', $utc))
  ->modify('+1 day')->setTimezone($offset)->format('Y-m-d\\TH:i:sP');
$normalizedOffset = ben_world_map_ad_validate(array_replace($base, [
  'starts_at' => $offsetStart,
  'ends_at' => $offsetEnd,
]));
$expectedStart = (new DateTimeImmutable($offsetStart))
  ->setTimezone($utc)->format('Y-m-d H:i:s');
if ($normalizedOffset['starts_at'] !== $expectedStart) {
  throw new RuntimeException('Offset-bearing campaign start was not normalized to UTC.');
}
$normalizedNaive = ben_world_map_ad_validate(array_replace($base, [
  'starts_at' => '2026-05-05 10:00:00',
  'ends_at' => '2026-05-06 10:00:00',
]));
if ($normalizedNaive['starts_at'] !== '2026-05-05 10:00:00') {
  throw new RuntimeException('Timezone-less campaign timestamp must be treated as UTC.');
}

$id = ben_world_admin_create_map_ad($pdo, 7, $base);
if ($id <= 0) throw new RuntimeException('Admin map ad was not created.');
$drafts = ben_world_admin_map_ads($pdo);
if (count($drafts) !== 1 || $drafts[0]['status'] !== 'draft') {
  throw new RuntimeException('New map ad must be saved as a draft.');
}
ben_world_admin_set_map_ad_status($pdo, $id, 'active');
$visible = ben_world_map_ads($pdo, [
  'south' => 40.9, 'west' => 28.8, 'north' => 41.2, 'east' => 29.1,
]);
if (count($visible) !== 1 ||
    $visible[0]['business_name'] !== 'BEN Test Cafe' ||
    $visible[0]['is_sponsored'] !== true) {
  throw new RuntimeException('Active map ad was not returned for its real viewport.');
}
$outside = ben_world_map_ads($pdo, [
  'south' => 35, 'west' => 30, 'north' => 36, 'east' => 31,
]);
if ($outside !== []) throw new RuntimeException('Map ad leaked outside its geographic bounds.');

ben_world_admin_set_map_ad_status($pdo, $id, 'paused');
$paused = ben_world_map_ads($pdo, [
  'south' => 40.9, 'west' => 28.8, 'north' => 41.2, 'east' => 29.1,
]);
if ($paused !== []) throw new RuntimeException('Paused ad appeared on the public map.');

$invalidRejected = false;
try {
  ben_world_admin_create_map_ad($pdo, 7, array_replace($base, ['lat' => 95]));
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode() === 422;
}
if (!$invalidRejected) throw new RuntimeException('Invalid coordinates were accepted.');

$badUrlRejected = false;
try {
  ben_world_map_ad_validate(array_replace($base, ['website_url' => 'http://example.com']));
} catch (DomainException $error) {
  $badUrlRejected = (int)$error->getCode() === 422;
}
if (!$badUrlRejected) throw new RuntimeException('Non-HTTPS website was accepted.');

$antiMeridianId = ben_world_admin_create_map_ad($pdo, 7, array_replace($base, [
  'business_name' => 'Pacific Place',
  'lat' => 0,
  'lng' => 179,
]));
ben_world_admin_set_map_ad_status($pdo, $antiMeridianId, 'active');
$crossing = ben_world_map_ads($pdo, [
  'south' => -1, 'west' => 170, 'north' => 1, 'east' => -170,
]);
if (count($crossing) !== 1 || $crossing[0]['business_name'] !== 'Pacific Place') {
  throw new RuntimeException('Antimeridian-crossing map ad viewport was not handled.');
}

echo "Sponsored map ads validate, stay draft until activated, and respect map bounds and status.\n";
