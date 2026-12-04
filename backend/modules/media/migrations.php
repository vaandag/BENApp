<?php
declare(strict_types=1);

/**
 * Move legacy public media files into private storage without overwriting a
 * verified existing private copy. This remains safe to call on each request.
 */
function ben_migrate_legacy_media_files(
  string $legacyMediaDir,
  string $privateMediaDir
): void {
  if (is_dir($legacyMediaDir) && (!is_dir($privateMediaDir) && @mkdir($privateMediaDir, 0775, true) || is_dir($privateMediaDir))) {
    foreach (new DirectoryIterator($legacyMediaDir) as $legacyFile) {
      if ($legacyFile->isDot() || !$legacyFile->isFile()) continue;
      $destination = $privateMediaDir . '/' . basename($legacyFile->getFilename());
      if (!is_file($destination)) {
        @rename($legacyFile->getPathname(), $destination);
        if (!is_file($destination) && @copy($legacyFile->getPathname(), $destination)) {
          if (filesize($destination) === $legacyFile->getSize()) @unlink($legacyFile->getPathname());
        }
      } else {
        // Remove duplicate public copies after the private copy is confirmed.
        if (filesize($destination) === $legacyFile->getSize()) @unlink($legacyFile->getPathname());
      }
    }
  }
}
