"""CI test of the variant password policy (ci-aibol-amantai-2384).

Variant: password_min_length = 13, password_require_symbol = no.
The policy lives in three places, and this test keeps them in sync:
  1. terraform/terraform.tfvars                 -> source of truth (variant)
  2. app/security.py + /api/admin/check-password -> app checker
  3. terraform/modules/security/secrets.tf       -> how passwords are generated
(PostgreSQL credcheck gets the same values from tfvars via the database module.)
"""

import re
import secrets
import string
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.security import DEFAULT_MIN_LENGTH, DEFAULT_REQUIRE_SYMBOL, check_password

ROOT = Path(__file__).resolve().parent.parent
TFVARS = (ROOT / "terraform" / "terraform.tfvars").read_text(encoding="utf-8")
SECURITY_VARS = (ROOT / "terraform" / "modules" / "security" / "variables.tf").read_text(encoding="utf-8")


def tfvar(name: str) -> str:
    match = re.search(rf"^\s*{name}\s*=\s*(\S+)", TFVARS, re.MULTILINE)
    assert match, f"{name} missing in terraform.tfvars"
    return match.group(1).strip('"')


VARIANT_MIN_LENGTH = int(tfvar("password_min_length"))
VARIANT_REQUIRE_SYMBOL = tfvar("password_require_symbol") == "true"


def test_variant_values_are_the_expected_ones():
    assert VARIANT_MIN_LENGTH == 13
    assert VARIANT_REQUIRE_SYMBOL is False


def test_app_defaults_match_variant():
    assert DEFAULT_MIN_LENGTH == VARIANT_MIN_LENGTH
    assert DEFAULT_REQUIRE_SYMBOL == VARIANT_REQUIRE_SYMBOL


@pytest.mark.parametrize(
    ("password", "ok", "failed_rule"),
    [
        ("Abcdefghij12", False, "min_length"),  # 12 chars: one below the minimum
        ("Abcdefghijk12", True, None),  # 13 chars, no symbol: accepted
        ("StudentStartups2384", True, None),  # long, no symbol: accepted
        ("studentstartups2384", False, "has_upper"),
        ("STUDENTSTARTUPS2384", False, "has_lower"),
        ("StudentStartupsXYZ", False, "has_digit"),
        ("Password123", False, "min_length"),
    ],
)
def test_checker_applies_variant_policy(password, ok, failed_rule):
    result = check_password(password, VARIANT_MIN_LENGTH, VARIANT_REQUIRE_SYMBOL)
    assert result["ok"] is ok
    if failed_rule:
        assert result["rules"][failed_rule] is False


def test_symbol_is_enforced_only_when_required():
    assert check_password("StudentStartups2384", 13, require_symbol=False)["ok"] is True
    assert check_password("StudentStartups2384", 13, require_symbol=True)["ok"] is False
    assert check_password("Student-Startups2384", 13, require_symbol=True)["ok"] is True


def test_endpoint_uses_variant_policy(tmp_path, monkeypatch):
    monkeypatch.setenv("SECRET_KEY", "x" * 40)
    monkeypatch.setenv("DB_URL", "sqlite://")
    monkeypatch.setenv("BUCKET", str(tmp_path))
    monkeypatch.setenv("PASSWORD_MIN_LENGTH", str(VARIANT_MIN_LENGTH))
    monkeypatch.setenv("PASSWORD_REQUIRE_SYMBOL", str(VARIANT_REQUIRE_SYMBOL).lower())
    with TestClient(create_app()) as c:
        weak = c.post("/api/admin/check-password", json={"password": "Short1Abc"}).json()
        good = c.post("/api/admin/check-password", json={"password": "StudentStartups2384"}).json()
    assert weak["ok"] is False and weak["rules"]["min_length"] is False
    assert good["ok"] is True and good["min_length"] == 13 and good["require_symbol"] is False


def test_terraform_generator_settings_satisfy_policy():
    """Generated DB passwords: db_password_length >= min length, upper/lower/digit guaranteed."""
    length = int(re.search(r'variable "db_password_length".*?default\s*=\s*(\d+)', SECURITY_VARS, re.S).group(1))
    assert length >= VARIANT_MIN_LENGTH

    # Same character rules as random_password in secrets.tf (special = require_symbol).
    alphabet = string.ascii_letters + string.digits + (string.punctuation if VARIANT_REQUIRE_SYMBOL else "")
    for _ in range(500):
        while True:
            pw = "".join(secrets.choice(alphabet) for _ in range(length))
            if any(c.isupper() for c in pw) and any(c.islower() for c in pw) and any(c.isdigit() for c in pw):
                break
        assert check_password(pw, VARIANT_MIN_LENGTH, VARIANT_REQUIRE_SYMBOL)["ok"], pw
