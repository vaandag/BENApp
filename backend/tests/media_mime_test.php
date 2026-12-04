<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/http.php';
require __DIR__ . '/../public/lib/media_access.php';

$keyA = ben_media_upload_filename(7, 'memory-local-123', 'jpg');
$keyARepeat = ben_media_upload_filename(7, 'memory-local-123', 'jpg');
$keyDifferentUser = ben_media_upload_filename(8, 'memory-local-123', 'jpg');
$keyDifferentMemory = ben_media_upload_filename(7, 'memory-local-124', 'jpg');
$keyDifferentType = ben_media_upload_filename(7, 'memory-local-123', 'mp4');
if ($keyA !== $keyARepeat) {
  throw new RuntimeException('Media upload filename is not deterministic for a retry.');
}
if ($keyA === $keyDifferentUser || $keyA === $keyDifferentMemory || $keyA === $keyDifferentType) {
  throw new RuntimeException('Media upload filename did not isolate user, memory or file type.');
}
foreach ([
  [0, 'memory-local-123', 'jpg'],
  [7, '', 'jpg'],
  [7, str_repeat('x', 129), 'jpg'],
  [7, 'bad/key', 'jpg'],
  [7, 'memory-local-123', 'exe'],
] as [$userId, $uploadId, $extension]) {
  try {
    ben_media_upload_filename($userId, $uploadId, $extension);
    throw new RuntimeException('Invalid upload idempotency data was accepted.');
  } catch (InvalidArgumentException $expected) {
    // Expected validation rejection.
  }
}

$cases = [
  'jpeg' => ["\xFF\xD8\xFF\xE0BEN", 'image/jpeg'],
  'png' => ["\x89PNG\r\n\x1A\nBEN", 'image/png'],
  'webp' => ['RIFF' . pack('V', 4) . 'WEBP', 'image/webp'],
  'webm' => ["\x1A\x45\xDF\xA3BEN", 'video/webm'],
  'mp4' => [pack('N', 16) . 'ftypisom', 'video/mp4'],
  'quicktime' => [pack('N', 16) . 'ftypqt  ', 'video/quicktime'],
  'mp3' => ['ID3' . str_repeat("\0", 12), 'audio/mpeg'],
  'wav' => ['RIFF' . pack('V', 36) . 'WAVEfmt ', 'audio/wav'],
  'ogg' => ['OggS' . str_repeat("\0", 12), 'audio/ogg'],
  'flac' => ['fLaC' . str_repeat("\0", 12), 'audio/flac'],
  'm4a' => [pack('N', 16) . 'ftypM4A ', 'audio/mp4'],
  'aac' => ["\xFF\xF1" . str_repeat("\0", 12), 'audio/aac'],
];

foreach ($cases as $label => [$bytes, $expected]) {
  $path = tempnam(sys_get_temp_dir(), 'ben_mime_');
  if ($path === false) {
    throw new RuntimeException('Temporary file could not be created.');
  }

  try {
    if (file_put_contents($path, $bytes) === false) {
      throw new RuntimeException("Could not write $label fixture.");
    }

    $actual = ben_detect_mime($path);
    if ($actual !== $expected) {
      throw new RuntimeException("$label MIME mismatch: expected $expected, got " . ($actual !== '' ? $actual : '(empty)'));
    }
  } finally {
    @unlink($path);
  }
}

echo "BEN MIME detection tests passed (" . count($cases) . " cases)." . PHP_EOL;
