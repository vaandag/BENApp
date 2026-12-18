<?php
declare(strict_types=1);

/**
 * Shared BEN Trust pre-publication text filter.
 *
 * The moderation list is supplied by the deployment operator as a JSON array
 * in BEN_MODERATION_BLOCKED_TERMS_JSON. It is intentionally not hard-coded:
 * the operator must review the list for the languages and communities served.
 *
 * Production defaults to fail-closed. Local development and automated tests
 * may explicitly set BEN_MODERATION_REQUIRED=0.
 */

function ben_trust_moderation_required(): bool {
  $value = getenv('BEN_MODERATION_REQUIRED');
  if ($value === false || trim($value) === '') return true;
  return !in_array(strtolower(trim($value)), ['0', 'false', 'no', 'off'], true);
}

/**
 * Convert text into searchable Unicode tokens. Punctuation, invisible
 * separators and markup cannot split a configured phrase into a bypass.
 */
function ben_trust_moderation_normalize(string $value): string {
  $value = html_entity_decode(strip_tags($value), ENT_QUOTES | ENT_HTML5, 'UTF-8');
  // Turkish dotted capital İ lowercases to i + combining dot in Unicode.
  // Collapse that form explicitly so reviewed lowercase phrases still match.
  $value = str_replace("\u{0130}", 'i', $value);
  if (function_exists('mb_strtolower')) {
    $value = mb_strtolower($value, 'UTF-8');
  } else {
    $value = strtolower($value);
  }
  $normalized = preg_replace('/[^\p{L}\p{N}]+/u', ' ', $value);
  if (!is_string($normalized)) {
    throw new DomainException(
      'İçerik güvenliği şu anda kullanılamıyor. Lütfen daha sonra tekrar dene.',
      503
    );
  }
  $normalized = preg_replace('/\s+/u', ' ', $normalized);
  if (!is_string($normalized)) {
    throw new DomainException(
      'İçerik güvenliği şu anda kullanılamıyor. Lütfen daha sonra tekrar dene.',
      503
    );
  }
  return trim($normalized);
}

/**
 * @return list<string>
 */
function ben_trust_moderation_terms(): array {
  $raw = getenv('BEN_MODERATION_BLOCKED_TERMS_JSON');
  $raw = $raw === false ? '' : trim($raw);
  $required = ben_trust_moderation_required();

  if ($raw === '') {
    if (!$required) return [];
    throw new DomainException(
      'İçerik güvenliği henüz yapılandırılmadığı için paylaşım geçici olarak kullanılamıyor.',
      503
    );
  }

  $decoded = json_decode($raw, true);
  if (!is_array($decoded) || !array_is_list($decoded) ||
      count($decoded) < 1 || count($decoded) > 250) {
    throw new DomainException(
      'İçerik güvenliği yapılandırması geçersiz. Paylaşım geçici olarak kullanılamıyor.',
      503
    );
  }

  $terms = [];
  $seen = [];
  foreach ($decoded as $term) {
    if (!is_string($term) || !preg_match('/^.{2,120}$/us', trim($term))) {
      throw new DomainException(
        'İçerik güvenliği yapılandırması geçersiz. Paylaşım geçici olarak kullanılamıyor.',
        503
      );
    }
    $normalized = ben_trust_moderation_normalize($term);
    if ($normalized === '') {
      throw new DomainException(
        'İçerik güvenliği yapılandırması geçersiz. Paylaşım geçici olarak kullanılamıyor.',
        503
      );
    }
    $key = strtolower($normalized);
    if (isset($seen[$key])) continue;
    $seen[$key] = true;
    $terms[] = $normalized;
  }

  if ($terms === [] && $required) {
    throw new DomainException(
      'İçerik güvenliği yapılandırması boş. Paylaşım geçici olarak kullanılamıyor.',
      503
    );
  }
  return $terms;
}

/**
 * Throws 422 when a configured whole-word or phrase rule matches.
 * Throws 503 when production requires filtering but no valid list is supplied.
 */
function ben_trust_moderation_check_text(string $text, string $field = 'content'): void {
  if ($text === '') return;
  if (strlen($text) > 20000) {
    throw new DomainException('Metin içerik sınırını aşıyor.', 422);
  }

  $terms = ben_trust_moderation_terms();
  if ($terms === []) return;

  $normalizedText = ben_trust_moderation_normalize($text);
  if ($normalizedText === '') return;

  foreach ($terms as $term) {
    $quoted = preg_quote($term, '~');
    // Text and terms share the same single-space normalization.
    $pattern = '~(?<![\p{L}\p{N}])' . $quoted . '(?![\p{L}\p{N}])~iu';
    if (preg_match($pattern, $normalizedText) === 1) {
      throw new DomainException(
        'Bu metin BEN topluluk kurallarına uygun görünmüyor. İfadeyi düzenleyip tekrar dene.',
        422
      );
    }
  }
}

/**
 * Route-friendly guard that preserves one user-facing error contract.
 * The matched term is never returned to the client.
 */
function ben_trust_moderation_enforce(string $text, string $field = 'content'): void {
  try {
    ben_trust_moderation_check_text($text, $field);
  } catch (DomainException $error) {
    $status = (int)$error->getCode();
    if ($status !== 422 && $status !== 503) $status = 503;
    ben_error(
      $error->getMessage(),
      $status,
      $status === 503 ? 'CONTENT_FILTER_UNAVAILABLE' : 'CONTENT_REJECTED'
    );
  }
}
