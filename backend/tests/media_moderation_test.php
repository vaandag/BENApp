<?php
declare(strict_types=1);

require __DIR__ . '/../modules/trust/media_moderation.php';
require __DIR__ . '/../public/lib/schema.php';

function media_moderation_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

function media_moderation_rejects(callable $action, int $status, string $message): void {
  try {
    $action();
  } catch (DomainException $error) {
    if ((int)$error->getCode() === $status) return;
    throw new RuntimeException($message . ' (unexpected status ' . $error->getCode() . ')');
  }
  throw new RuntimeException($message . ' (request was accepted)');
}

$tmp = tempnam(sys_get_temp_dir(), 'ben_visual_moderation_');
if ($tmp === false) throw new RuntimeException('Could not create media fixture.');
file_put_contents($tmp, 'test image bytes');

try {
  $GLOBALS['ben_trust_media_http_transport'] = null;
  putenv('BEN_MEDIA_MODERATION_REQUIRED=0');
  putenv('OPENAI_API_KEY');
  $disabled = ben_trust_moderate_media_upload($tmp, 'image/jpeg');
  media_moderation_expect($disabled['decision'] === 'allow', 'Development opt-out should be explicit and deterministic.');
  media_moderation_expect($disabled['provider'] === 'disabled-development-only', 'Development opt-out provider marker missing.');

  putenv('BEN_MEDIA_MODERATION_REQUIRED=1');
  media_moderation_rejects(
    fn() => ben_trust_moderate_media_upload($tmp, 'image/jpeg'),
    503,
    'Production must fail closed without an API key.'
  );

  putenv('OPENAI_API_KEY=test-key');
  $requests = [];
  $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload) use (&$requests): array {
    $requests[] = [$url, $payload];
    if (str_ends_with($url, '/v1/responses')) {
      return ['output_text' => 'ALLOW'];
    }
    if (str_ends_with($url, '/v1/moderations')) {
      return ['results' => [[
        'categories' => ['sexual' => false, 'violence' => false, 'violence/graphic' => false],
      ]]];
    }
    throw new RuntimeException('Unexpected moderation endpoint: ' . $url);
  };

  $allowed = ben_trust_moderate_media_upload($tmp, 'image/jpeg');
  media_moderation_expect($allowed['decision'] === 'allow', 'Clean image should be allowed.');
  media_moderation_expect(count($requests) === 2, 'Clean image should pass both visual and standard moderation.');
  media_moderation_expect(str_ends_with($requests[0][0], '/v1/responses'), 'Visual policy check must run first.');
  media_moderation_expect(str_ends_with($requests[1][0], '/v1/moderations'), 'Standard moderation must run second.');
  media_moderation_expect(($requests[0][1]['store'] ?? null) === false, 'Visual requests must disable response storage.');
  media_moderation_expect(
    str_starts_with((string)($requests[0][1]['input'][0]['content'][1]['image_url'] ?? ''), 'data:image/jpeg;base64,'),
    'Visual check must submit the image as a base64 data URL.'
  );

  foreach (['BLOCK' => 'block', 'REVIEW' => 'review'] as $modelAnswer => $expectedDecision) {
    $requests = [];
    $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload) use (&$requests, $modelAnswer): array {
      $requests[] = $url;
      return ['output_text' => $modelAnswer];
    };
    $result = ben_trust_moderate_media_upload($tmp, 'image/png');
    media_moderation_expect($result['decision'] === $expectedDecision, 'Visual classifier decision was not preserved.');
    media_moderation_expect(count($requests) === 1, 'Blocked or uncertain visual content must not proceed to the next classifier.');
  }

  $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload): array {
    if (str_ends_with($url, '/v1/responses')) return ['output_text' => 'ALLOW'];
    return ['results' => [[
      'categories' => ['sexual' => true, 'violence' => false, 'violence/graphic' => false],
    ]]];
  };
  $result = ben_trust_moderate_media_upload($tmp, 'image/webp');
  media_moderation_expect($result['decision'] === 'block', 'Sexual category must block the image.');

  $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload): array {
    if (str_ends_with($url, '/v1/responses')) return ['output_text' => 'ALLOW'];
    return ['results' => [[
      'categories' => ['sexual' => false, 'violence' => true, 'violence/graphic' => false],
    ]]];
  };
  $result = ben_trust_moderate_media_upload($tmp, 'image/webp');
  media_moderation_expect($result['decision'] === 'review', 'Non-graphic violence must be held for review.');

  $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload): array {
    if (str_ends_with($url, '/v1/responses')) return ['output_text' => 'ALLOW'];
    return ['results' => [[
      'categories' => ['sexual' => false, 'violence' => true, 'violence/graphic' => true],
    ]]];
  };
  $result = ben_trust_moderate_media_upload($tmp, 'image/webp');
  media_moderation_expect($result['decision'] === 'block', 'Graphic violence must block the image.');

  $GLOBALS['ben_trust_media_http_transport'] = static fn(string $url, array $payload): array => ['output_text' => 'MAYBE'];
  media_moderation_rejects(
    fn() => ben_trust_moderate_media_upload($tmp, 'image/jpeg'),
    503,
    'Unexpected visual classifier output must fail closed.'
  );

  $GLOBALS['ben_trust_media_http_transport'] = static function (string $url, array $payload): array {
    if (str_ends_with($url, '/v1/responses')) return ['output_text' => 'ALLOW'];
    return ['results' => [['categories' => ['sexual' => false]]]];
  };
  media_moderation_rejects(
    fn() => ben_trust_moderate_media_upload($tmp, 'image/jpeg'),
    503,
    'Incomplete standard moderation output must fail closed.'
  );

  $pdo = new PDO('sqlite::memory:');
  $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
  ben_migrate($pdo);

  $approvedFilename = 'u_7_approved.jpg';
  ben_trust_media_asset_record($pdo, 7, $approvedFilename, hash('sha256', 'approved'), 'image/jpeg', [
    'decision' => 'allow',
    'categories' => [],
    'provider' => 'test',
  ]);
  media_moderation_expect(
    ben_trust_media_asset_is_approved($pdo, 7, '/api/media/' . $approvedFilename),
    'Owning account must be able to attach an approved asset.'
  );
  media_moderation_expect(
    !ben_trust_media_asset_is_approved($pdo, 8, '/api/media/' . $approvedFilename),
    'Another account must not be able to attach the approved asset.'
  );

  $rejectedFilename = 'u_7_rejected.jpg';
  ben_trust_media_asset_record($pdo, 7, $rejectedFilename, hash('sha256', 'rejected'), 'image/jpeg', [
    'decision' => 'block',
    'categories' => ['sexual'],
    'provider' => 'test',
  ]);
  media_moderation_expect(
    !ben_trust_media_asset_is_approved($pdo, 7, '/api/media/' . $rejectedFilename),
    'Rejected asset must never be attachable.'
  );

  $rejectedHash = hash('sha256', 'rejected');
  $priorRejected = ben_trust_media_asset_previous_decision($pdo, 7, $rejectedHash);
  media_moderation_expect(
    ($priorRejected['status'] ?? null) === 'rejected',
    'The same rejected bytes must not be eligible for another model attempt.'
  );
  media_moderation_expect(
    ben_trust_media_asset_previous_decision($pdo, 8, $rejectedHash) === null,
    'A rejected-upload fingerprint must remain scoped to its account.'
  );

  $reviewFilename = 'u_7_review.jpg';
  $reviewHash = hash('sha256', 'review');
  ben_trust_media_asset_record($pdo, 7, $reviewFilename, $reviewHash, 'image/jpeg', [
    'decision' => 'review',
    'categories' => ['visual_uncertain'],
    'provider' => 'test',
  ]);
  $priorReview = ben_trust_media_asset_previous_decision($pdo, 7, $reviewHash);
  media_moderation_expect(
    ($priorReview['status'] ?? null) === 'review',
    'Uncertain assets must retain their separate review state.'
  );
  media_moderation_expect(
    !ben_trust_media_asset_is_approved($pdo, 7, '/api/media/' . $reviewFilename),
    'Uncertain asset must not be attachable before moderator approval.'
  );

  echo "BEN image/video moderation tests passed.\n";
} finally {
  unset($GLOBALS['ben_trust_media_http_transport']);
  putenv('BEN_MEDIA_MODERATION_REQUIRED');
  putenv('OPENAI_API_KEY');
  @unlink($tmp);
}
