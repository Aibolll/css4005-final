"""Presigned S3 download links: signed offline (no AWS call), short expiry."""

from urllib.parse import parse_qs, urlparse

import pytest

from app.config import ConfigError, load_settings
from app.storage import S3Storage, safe_filename


@pytest.fixture
def fake_aws(monkeypatch):
    # Dummy credentials: botocore signs locally, nothing is sent to AWS.
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.delenv("AWS_SESSION_TOKEN", raising=False)
    monkeypatch.setenv("AWS_REGION", "us-east-1")


def test_presigned_url_is_sigv4_and_short_lived(fake_aws):
    url = S3Storage("ci-aibol-amantai-2384-files").presign("items/1/abc", "deck.pdf", "application/pdf", 300)
    parsed = urlparse(url)
    q = parse_qs(parsed.query)
    assert parsed.scheme == "https"
    assert parsed.hostname.startswith("ci-aibol-amantai-2384-files.s3")
    assert parsed.path == "/items/1/abc"
    assert q["X-Amz-Algorithm"] == ["AWS4-HMAC-SHA256"]
    assert q["X-Amz-Expires"] == ["300"]
    assert q["response-content-disposition"] == ['attachment; filename="deck.pdf"']


def test_presign_expiry_is_capped(fake_aws):
    url = S3Storage("b").presign("k", None, None, 10_000)
    assert parse_qs(urlparse(url).query)["X-Amz-Expires"] == ["3600"]


def test_safe_filename_strips_header_injection():
    assert safe_filename('evil"\r\nx.txt') == "evilx.txt"
    assert safe_filename("../a/b.txt") == "..ab.txt"
    assert safe_filename(None) == "download"


def test_presign_expiry_setting_is_validated(monkeypatch):
    monkeypatch.setenv("SECRET_KEY", "x" * 40)
    monkeypatch.setenv("DB_URL", "sqlite://")
    monkeypatch.setenv("PRESIGN_EXPIRES_SECONDS", "86400")
    with pytest.raises(ConfigError):
        load_settings()
    monkeypatch.setenv("PRESIGN_EXPIRES_SECONDS", "120")
    assert load_settings().presign_expires_seconds == 120
