"""Object storage for attachments: local directory, Amazon S3 or Google Cloud Storage.

Credentials are never read here: boto3 and google-cloud-storage use their
default chains (instance role / service account / env), which is what the
project requires. boto3 also honours AWS_ENDPOINT_URL (moto, MinIO...).
"""

import os
from pathlib import Path

# Presigned download links live 5 minutes by default (PRESIGN_EXPIRES_SECONDS).
MAX_PRESIGN_SECONDS = 3600


def safe_filename(name: str | None) -> str:
    """File name for Content-Disposition: no quotes, slashes or control characters."""
    cleaned = "".join(c for c in (name or "download") if c.isprintable() and c not in '"\\/')
    return cleaned.strip()[:200] or "download"


class LocalStorage:
    def __init__(self, directory: str):
        self.root = Path(directory)
        self.root.mkdir(parents=True, exist_ok=True)

    def put(self, key: str, data: bytes, content_type: str) -> None:
        path = self.root / key
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def get(self, key: str) -> bytes:
        return (self.root / key).read_bytes()

    def check(self) -> bool:
        return self.root.is_dir()

    def presign(self, key: str, filename: str | None, content_type: str | None, expires: int) -> str | None:
        return None  # local files are streamed by the app itself


class S3Storage:
    def __init__(self, bucket: str):
        import boto3
        from botocore.config import Config

        self.bucket = bucket
        region = os.environ.get("AWS_REGION") or os.environ.get("AWS_DEFAULT_REGION")
        # SigV4 is required for SSE-KMS objects; a regional endpoint avoids redirects.
        self.client = boto3.client(
            "s3",
            region_name=region,
            config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}),
        )

    def put(self, key: str, data: bytes, content_type: str) -> None:
        self.client.put_object(Bucket=self.bucket, Key=key, Body=data, ContentType=content_type)

    def get(self, key: str) -> bytes:
        return self.client.get_object(Bucket=self.bucket, Key=key)["Body"].read()

    def check(self) -> bool:
        try:
            self.client.head_bucket(Bucket=self.bucket)
            return True
        except Exception:
            return False

    def presign(self, key: str, filename: str | None, content_type: str | None, expires: int) -> str | None:
        """Short-lived GET link: the browser downloads straight from S3, the bucket stays private.

        Signed locally with the pod's/instance role credentials (no API call); the link
        stops working after `expires` seconds (or earlier if the role session ends).
        """
        params = {
            "Bucket": self.bucket,
            "Key": key,
            "ResponseContentDisposition": f'attachment; filename="{safe_filename(filename)}"',
        }
        if content_type:
            params["ResponseContentType"] = content_type
        return self.client.generate_presigned_url(
            "get_object", Params=params, ExpiresIn=max(1, min(expires, MAX_PRESIGN_SECONDS))
        )


class GCSStorage:
    def __init__(self, bucket: str):
        from google.cloud import storage

        self.bucket = storage.Client().bucket(bucket)

    def put(self, key: str, data: bytes, content_type: str) -> None:
        self.bucket.blob(key).upload_from_string(data, content_type=content_type)

    def get(self, key: str) -> bytes:
        return self.bucket.blob(key).download_as_bytes()

    def check(self) -> bool:
        try:
            return self.bucket.exists()
        except Exception:
            return False

    def presign(self, key: str, filename: str | None, content_type: str | None, expires: int) -> str | None:
        return None  # V4 signing needs a key file on GKE/GCE; streamed by the app instead


def make_storage(backend: str, bucket: str):
    return {"local": LocalStorage, "s3": S3Storage, "gcs": GCSStorage}[backend](bucket)
