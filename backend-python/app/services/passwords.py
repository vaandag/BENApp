import bcrypt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

_hasher = PasswordHasher()


def password_meets_policy(password: str) -> bool:
    return len(password) >= 8 and len(password.encode("utf-8")) <= 72


def hash_password(password: str) -> str:
    if not password_meets_policy(password):
        raise ValueError("Password does not meet BEN password policy.")
    return _hasher.hash(password)


def verify_password(password: str, stored_hash: str) -> bool:
    if stored_hash.startswith("$argon2"):
        try:
            return _hasher.verify(stored_hash, password)
        except (VerificationError, InvalidHashError, ValueError):
            return False

    # PHP PASSWORD_DEFAULT uses bcrypt on the current production backend.
    if stored_hash.startswith(("$2y$", "$2a$", "$2b$")):
        compatible_hash = "$2b$" + stored_hash[4:] if stored_hash.startswith("$2y$") else stored_hash
        try:
            return bcrypt.checkpw(password.encode("utf-8"), compatible_hash.encode("ascii"))
        except (ValueError, TypeError):
            return False

    return False


def needs_password_rehash(stored_hash: str) -> bool:
    return not stored_hash.startswith("$argon2id$")
