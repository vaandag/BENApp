<?php
declare(strict_types=1);

/**
 * Rewrite historical public upload URLs stored by older app versions into
 * the protected BEN media route. Idempotent and safe to run repeatedly.
 */
function ben_migrate_legacy_memory_media_urls(PDO $pdo): void {
  $pdo->exec("UPDATE memories SET media_url=REPLACE(media_url,'/uploads/media/','/api/media/') WHERE media_url LIKE '%/uploads/media/%'");
}
