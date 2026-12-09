"""Password policy checker, used by the security checks of the project."""

import string

# fmt: off
COMMON_PASSWORDS = {
    "password", "password1", "password123", "123456", "12345678", "123456789",
    "qwerty", "qwerty123", "admin", "admin123", "letmein", "welcome", "welcome1",
    "iloveyou", "monkey", "dragon", "football", "abc123", "111111", "postgres",
    "mysql", "root", "changeme", "secret", "passw0rd", "p@ssw0rd", "narxoz",
}
# fmt: on


# Defaults = the personal variant (ci-aibol-amantai-2384): min length 13, symbol NOT required.
# The same policy is enforced in PostgreSQL (credcheck) and tested in CI.
DEFAULT_MIN_LENGTH = 13
DEFAULT_REQUIRE_SYMBOL = False


def check_password(
    password: str, min_length: int = DEFAULT_MIN_LENGTH, require_symbol: bool = DEFAULT_REQUIRE_SYMBOL
) -> dict:
    rules = {
        "min_length": len(password) >= min_length,
        "has_upper": any(c.isupper() for c in password),
        "has_lower": any(c.islower() for c in password),
        "has_digit": any(c.isdigit() for c in password),
        "has_symbol": any(c in string.punctuation for c in password),
        "not_common": password.lower() not in COMMON_PASSWORDS,
    }
    # has_symbol is always reported, but it only counts when the policy requires it.
    required = [name for name in rules if name != "has_symbol" or require_symbol]
    return {
        "ok": all(rules[name] for name in required),
        "min_length": min_length,
        "require_symbol": require_symbol,
        "rules": rules,
    }
