from app.services.passwords import hash_password, password_meets_policy, verify_password


def test_argon2_password_round_trip() -> None:
    encoded = hash_password("BEN-safe-pass-123")
    assert encoded.startswith("$argon2id$")
    assert verify_password("BEN-safe-pass-123", encoded)
    assert not verify_password("incorrect", encoded)


def test_password_policy_counts_utf8_bytes() -> None:
    assert password_meets_policy("long-enough-password")
    assert not password_meets_policy("short")
    assert not password_meets_policy("ş" * 40)


def test_php_bcrypt_hash_is_still_verifiable() -> None:
    import bcrypt

    encoded = bcrypt.hashpw(b"legacy-password", bcrypt.gensalt()).decode("ascii")
    php_style = "$2y$" + encoded[4:]
    assert verify_password("legacy-password", php_style)
    assert not verify_password("wrong-password", php_style)
