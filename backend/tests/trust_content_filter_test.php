<?php
declare(strict_types=1);

require __DIR__ . '/../modules/trust/content_filter.php';

function trust_filter_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}
function trust_filter_rejects(callable $action, int $status, string $message): void {
  try {
    $action();
  } catch (DomainException $error) {
    if ((int)$error->getCode() === $status) return;
    throw new RuntimeException($message . ' (unexpected status ' . $error->getCode() . ')');
  }
  throw new RuntimeException($message . ' (request was accepted)');
}

putenv('BEN_MODERATION_REQUIRED=0');
putenv('BEN_MODERATION_BLOCKED_TERMS_JSON');
ben_trust_moderation_check_text('Temiz bir BEN anısı.', 'memory');

putenv('BEN_MODERATION_REQUIRED=1');
trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('Public post', 'memory'),
  503,
  'Production must fail closed when no moderation list is configured.'
);

putenv('BEN_MODERATION_BLOCKED_TERMS_JSON={invalid');
trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('Public post', 'memory'),
  503,
  'Malformed moderation configuration must fail closed.'
);

putenv('BEN_MODERATION_BLOCKED_TERMS_JSON=' . json_encode(
  ['yasak ifade', 'Örnek kelime'],
  JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
));

trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('Bu paylaşımda YASAK-İFADE var.', 'memory'),
  422,
  'Punctuation must not bypass a configured phrase.'
);
trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('ÖRNEK...KELİME burada.', 'comment'),
  422,
  'Unicode case and punctuation normalization must match a configured phrase.'
);
trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('Bu &quot;yasak ifade&quot; olarak yazıldı.', 'message'),
  422,
  'HTML entities must not bypass a configured phrase.'
);

ben_trust_moderation_check_text('This is a normal public BEN memory.', 'memory');
ben_trust_moderation_check_text('önYasak ifade eki kelimeyi değiştirdi.', 'memory');
ben_trust_moderation_check_text('yasak ifadenin farklı çekimi.', 'memory');

$tooMany = array_fill(0, 251, 'different test phrase');
putenv('BEN_MODERATION_BLOCKED_TERMS_JSON=' . json_encode($tooMany));
trust_filter_rejects(
  fn() => ben_trust_moderation_check_text('Public post', 'memory'),
  503,
  'Moderation term lists over the maximum size must fail closed.'
);

echo "Trust pre-publication text filter enforces whole Unicode phrases and fails closed when required.\\n";
