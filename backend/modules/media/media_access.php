<?php
declare(strict_types=1);

/**
 * Build a deterministic private filename for a retry-safe media upload.
 * The local upload key is hashed and never appears in the media URL.
 */
function ben_media_upload_filename(
  int $userId,
  string $uploadId,
  string $extension
): string {
  $uploadId = trim($uploadId);
  $allowedExtensions = [
    'jpg', 'png', 'webp', 'mp4', 'mov', 'webm',
    'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac',
  ];
  if (
    $userId <= 0 ||
    $uploadId === '' ||
    strlen($uploadId) > 128 ||
    !preg_match('/^[A-Za-z0-9._:-]+$/', $uploadId) ||
    !in_array($extension, $allowedExtensions, true)
  ) {
    throw new InvalidArgumentException('Invalid media upload idempotency data.');
  }

  return 'u_' . $userId . '_' . hash('sha256', $uploadId) . '.' . $extension;
}

/**
 * Check media visibility using the same ownership/privacy/block rules as the
 * memory feed. Match the exact API path or its suffix for legacy absolute URLs;
 * do not use a substring match that can authorize a similarly named file.
 */
function ben_media_is_visible(PDO $pdo, string $mediaPath, int $viewerId): bool {
  if ($viewerId <= 0 || !preg_match('#^/api/media/[A-Za-z0-9._-]{1,200}$#', $mediaPath)) {
    return false;
  }

  $statement = $pdo->prepare(
    "SELECT 1
       FROM memories m
      WHERE (m.media_url = ? OR substr(m.media_url, -length(?)) = ?)
        AND (m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)
        AND (
          m.privacy = 'public'
          OR m.user_id = ?
          OR (
            m.privacy = 'followers'
            AND EXISTS (
              SELECT 1 FROM follows f
               WHERE f.follower_id = ? AND f.following_id = m.user_id
            )
          )
        )
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id = ? AND b.blocked_id = m.user_id)
              OR (b.blocker_id = m.user_id AND b.blocked_id = ?)
        )
      LIMIT 1"
  );
  $statement->execute([
    $mediaPath,
    $mediaPath,
    $mediaPath,
    $viewerId,
    $viewerId,
    $viewerId,
    $viewerId,
  ]);

  return $statement->fetchColumn() !== false;
}

/**
 * Remove a deleted post's file only after its final database reference is gone.
 * This also supports legacy absolute media URLs by comparing their exact suffix.
 */
function ben_cleanup_unreferenced_media(PDO $pdo, string $mediaUrl, string $mediaDirectory): bool {
  $mediaUrl = trim($mediaUrl);
  if ($mediaUrl === '') return false;

  $path = parse_url($mediaUrl, PHP_URL_PATH);
  if (!is_string($path) || $path === '') $path = $mediaUrl;
  if (!preg_match('#/api/media/([A-Za-z0-9._-]{1,200})$#', $path, $matches)) {
    return false;
  }

  $mediaPath = '/api/media/' . $matches[1];
  $references = $pdo->prepare(
    'SELECT 1 FROM memories
      WHERE media_url = ? OR substr(media_url, -length(?)) = ?
      LIMIT 1'
  );
  $references->execute([$mediaPath, $mediaPath, $mediaPath]);
  if ($references->fetchColumn() !== false) return false;

  $directory = realpath($mediaDirectory);
  if ($directory === false || !is_dir($directory)) return false;
  $file = realpath($directory . DIRECTORY_SEPARATOR . $matches[1]);
  if ($file === false || dirname($file) !== $directory || !is_file($file)) return false;

  $deleted = @unlink($file);
  if ($deleted && function_exists('ben_trust_media_asset_forget')) {
    ben_trust_media_asset_forget($pdo, $matches[1]);
  }
  return $deleted;
}
