<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * Update editable fields on a memory after verifying the authenticated owner.
 * Media, coordinates, post type and expiry are intentionally immutable here.
 */
function ben_update_memory(PDO $pdo, int $memoryId, int $userId, array $input): void {
  if ($memoryId <= 0 || $userId <= 0) {
    throw new DomainException('Geçerli anı ve kullanıcı gerekli.', 422);
  }

  $title = trim((string)($input['title'] ?? ''));
  $body = trim((string)($input['body'] ?? ''));
  $privacy = trim((string)($input['privacy'] ?? 'public'));
  $rawTags = $input['tags'] ?? [];

  if ($title === '' || strlen($title) > 160 || strlen($body) > 10000) {
    throw new DomainException('Anı başlığı veya metni geçersiz.', 422);
  }
  if (!in_array($privacy, ['public', 'followers', 'private'], true)) {
    throw new DomainException('Gizlilik seçimi geçersiz.', 422);
  }
  if (!is_array($rawTags) || count($rawTags) > 12) {
    throw new DomainException('Bir anıya en fazla 12 etiket ekleyebilirsin.', 422);
  }

  $tags = [];
  $seen = [];
  foreach ($rawTags as $rawTag) {
    if (!is_string($rawTag)) {
      throw new DomainException('Etiket biçimi geçersiz.', 422);
    }
    $tag = trim((string)(preg_replace('/^#+/u', '', $rawTag) ?? ''));
    if ($tag === '') continue;
    if (!preg_match('/^[\p{L}\p{N}_-]{1,32}$/u', $tag)) {
      throw new DomainException('Etiketler 1-32 karakter olmalı.', 422);
    }
    $normalized = function_exists('mb_strtolower')
      ? mb_strtolower($tag, 'UTF-8')
      : strtolower($tag);
    if (isset($seen[$normalized])) continue;
    $seen[$normalized] = true;
    $tags[] = $normalized;
  }

  $owner = $pdo->prepare('SELECT id,text_card_style,entry_format,privacy FROM memories WHERE id=? AND user_id=?');
  $owner->execute([$memoryId, $userId]);
  $ownerRow = $owner->fetch(PDO::FETCH_ASSOC);
  if (!$ownerRow) {
    throw new DomainException('Anı bulunamadı veya düzenleme yetkin yok.', 404);
  }

  if (($ownerRow['entry_format'] ?? 'post') === 'journal') {
    $privacy = 'private';
  } elseif ($privacy !== 'private') {
    ben_trust_moderation_check_text($title, 'memory title');
    ben_trust_moderation_check_text($body, 'memory body');
    foreach ($tags as $tag) ben_trust_moderation_check_text($tag, 'memory tag');
  }

  $textCardStyle = strtolower(trim((string)($input['text_card_style'] ?? ($ownerRow['text_card_style'] ?? 'paper'))));
  if (!in_array($textCardStyle, ['paper', 'midnight', 'ocean', 'rose'], true)) {
    throw new DomainException('Yazı kartı teması geçersiz.', 422);
  }

  $update = $pdo->prepare(
    'UPDATE memories SET title=?, body=?, privacy=?, tags=?, text_card_style=? WHERE id=? AND user_id=?'
  );
  $update->execute([
    $title,
    $body,
    $privacy,
    json_encode($tags, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
    $textCardStyle,
    $memoryId,
    $userId,
  ]);
}
