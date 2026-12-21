<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/map_ads.php';
require __DIR__ . '/../modules/world/featured_places.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$utc = new DateTimeZone('UTC');
$offset = new DateTimeZone('+03:00');
$startsAt = (new DateTimeImmutable('now', $utc))
  ->modify('-1 hour')->setTimezone($offset)->format('Y-m-d\TH:i:sP');
$endsAt = (new DateTimeImmutable('now', $utc))
  ->modify('+30 days')->setTimezone($offset)->format('Y-m-d\TH:i:sP');

$base = [
  'title' => 'Galata Keşif Noktası',
  'kind' => 'featured_place',
  'category' => 'Kültür',
  'address' => 'Galata, Beyoğlu, İstanbul, Türkiye',
  'description' => 'BEN World editoryal keşif noktası.',
  'lat' => 41.0256,
  'lng' => 28.9741,
  'image_url' => 'https://example.com/galata.jpg',
  'action_label' => 'Mekânı keşfet',
  'action_url' => 'https://example.com/galata',
  'starts_at' => $startsAt,
  'ends_at' => $endsAt,
];

$validated = ben_world_featured_place_validate($base);
$expectedStart = (new DateTimeImmutable($startsAt))
  ->setTimezone($utc)->format('Y-m-d H:i:s');
if ($validated['starts_at'] !== $expectedStart) {
  throw new RuntimeException('Featured place dates were not normalized to UTC.');
}

$id = ben_world_admin_create_featured_place($pdo, 12, $base);
if ($id <= 0) throw new RuntimeException('Featured place draft was not created.');
$drafts = ben_world_admin_featured_places($pdo);
if (count($drafts) !== 1 || $drafts[0]['status'] !== 'draft') {
  throw new RuntimeException('New featured place must be a draft.');
}

ben_world_admin_set_featured_place_status($pdo, $id, 'active');
$visible = ben_world_map_featured_places($pdo, [
  'south' => 40.9,
  'west' => 28.8,
  'north' => 41.2,
  'east' => 29.1,
]);
if (count($visible) !== 1 ||
    $visible[0]['title'] !== 'Galata Keşif Noktası' ||
    ($visible[0]['is_featured_place'] ?? false) !== true) {
  throw new RuntimeException('Active featured place was not returned in its viewport.');
}

$outside = ben_world_map_featured_places($pdo, [
  'south' => 35, 'west' => 30, 'north' => 36, 'east' => 31,
]);
if ($outside !== []) {
  throw new RuntimeException('Featured place leaked outside its geographic bounds.');
}

ben_world_admin_set_featured_place_status($pdo, $id, 'paused');
$paused = ben_world_map_featured_places($pdo, [
  'south' => 40.9, 'west' => 28.8, 'north' => 41.2, 'east' => 29.1,
]);
if ($paused !== []) {
  throw new RuntimeException('Paused featured place appeared on the public map.');
}

$invalidKindRejected = false;
try {
  ben_world_featured_place_validate(array_replace($base, ['kind' => 'arbitrary']));
} catch (DomainException $error) {
  $invalidKindRejected = (int)$error->getCode() === 422;
}
if (!$invalidKindRejected) {
  throw new RuntimeException('Unknown featured place kind was accepted.');
}

$unsafeUrlRejected = false;
try {
  ben_world_featured_place_validate(array_replace($base, ['action_url' => 'http://example.com']));
} catch (DomainException $error) {
  $unsafeUrlRejected = (int)$error->getCode() === 422;
}
if (!$unsafeUrlRejected) {
  throw new RuntimeException('Non-HTTPS featured place action URL was accepted.');
}

$invalidCoordinateRejected = false;
try {
  ben_world_featured_place_validate(array_replace($base, ['lng' => 181]));
} catch (DomainException $error) {
  $invalidCoordinateRejected = (int)$error->getCode() === 422;
}
if (!$invalidCoordinateRejected) {
  throw new RuntimeException('Invalid featured place coordinates were accepted.');
}

$antiMeridianId = ben_world_admin_create_featured_place($pdo, 12, array_replace($base, [
  'title' => 'Pasifik Kamusal Noktası',
  'kind' => 'public_point',
  'lat' => 0,
  'lng' => 179,
]));
ben_world_admin_set_featured_place_status($pdo, $antiMeridianId, 'active');
$crossing = ben_world_map_featured_places($pdo, [
  'south' => -1, 'west' => 170, 'north' => 1, 'east' => -170,
]);
if (count($crossing) !== 1 ||
    $crossing[0]['title'] !== 'Pasifik Kamusal Noktası') {
  throw new RuntimeException('Antimeridian-crossing featured place viewport was not handled.');
}

echo "BEN World featured places validate, remain draft until activated, respect bounds and UTC dates.\n";
