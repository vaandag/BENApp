<?php
declare(strict_types=1);

require __DIR__ . '/../core/auth.php';

function password_policy_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

password_policy_expect(
  !ben_password_meets_policy('1234567'),
  'Seven ASCII characters must be rejected.'
);
password_policy_expect(
  ben_password_meets_policy('12345678'),
  'Eight ASCII characters must be accepted.'
);
password_policy_expect(
  ben_password_meets_policy('şifreşifre'),
  'Unicode letters must be counted as characters, not bytes.'
);
password_policy_expect(
  ben_password_meets_policy(str_repeat('😀', 18)),
  'A 72-byte UTF-8 password must be accepted when it has at least eight characters.'
);
password_policy_expect(
  !ben_password_meets_policy(str_repeat('😀', 19)),
  'Passwords exceeding bcrypt’s 72-byte limit must be rejected.'
);
password_policy_expect(
  !ben_password_meets_policy("\xFF\xFE"),
  'Invalid UTF-8 passwords must be rejected.'
);

echo "BEN password policy enforces eight Unicode characters and a 72-byte ceiling.\n";
