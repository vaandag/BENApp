<?php
declare(strict_types=1);

require __DIR__ . '/../modules/memories/routes.php';

$now = 1_798_000_000;
$valid = [
  'lat' => 27.9881,
  'lng' => 86.9250,
  'location_accuracy' => 18.5,
  'location_captured_at' => gmdate(DATE_ATOM, $now),
];

$snapshot = ben_memory_validate_world_location($valid, $now);
if ($snapshot['lat'] !== 27.9881 ||
    $snapshot['lng'] !== 86.925 ||
    $snapshot['location_accuracy'] !== 18.5 ||
    $snapshot['location_captured_at'] !== gmdate('Y-m-d H:i:s', $now)) {
  throw new RuntimeException('A valid current location snapshot was not normalized correctly.');
}

$invalidCases = [
  'missing coordinates' => array_diff_key($valid, ['lat' => true, 'lng' => true]),
  'partial coordinates' => array_merge($valid, ['lng' => null]),
  'out of range coordinates' => array_merge($valid, ['lat' => 91]),
  'missing accuracy' => array_diff_key($valid, ['location_accuracy' => true]),
  'inaccurate location' => array_merge($valid, ['location_accuracy' => 151]),
  'invalid accuracy' => array_merge($valid, ['location_accuracy' => 'unknown']),
  'missing capture time' => array_diff_key($valid, ['location_captured_at' => true]),
  'malformed capture time' => array_merge($valid, ['location_captured_at' => 'not-a-date']),
  'stale capture time' => array_merge($valid, [
    'location_captured_at' => gmdate(DATE_ATOM, $now - 121),
  ]),
  'future capture time' => array_merge($valid, [
    'location_captured_at' => gmdate(DATE_ATOM, $now + 16),
  ]),
];

foreach ($invalidCases as $label => $candidate) {
  try {
    ben_memory_validate_world_location($candidate, $now);
  } catch (DomainException $error) {
    if ((int)$error->getCode() !== 422) {
      throw new RuntimeException("$label returned an unexpected error status.");
    }
    continue;
  }
  throw new RuntimeException("$label was accepted by the current-location validator.");
}

$boundary = array_merge($valid, [
  'location_accuracy' => 150,
  'location_captured_at' => gmdate(DATE_ATOM, $now - 120),
]);
ben_memory_validate_world_location($boundary, $now);

echo "World posts require valid, recent, sufficiently accurate device coordinates.\n";
