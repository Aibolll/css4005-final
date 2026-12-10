"""Create / delete the platform S3 bucket with the AWS CLI (Learner Lab workaround).

Why: the Learner Lab service control policy DENIES s3:GetBucketObjectLockConfiguration.
The Terraform resource aws_s3_bucket reads that setting on every plan/apply and
fails with AccessDenied. So the bucket itself is created by this script (called
from terraform_data in main.tf). All its settings (versioning, encryption, lifecycle,
public access block, ownership, policy) are still normal Terraform resources.

  python lab_bucket.py create <bucket> <region> <tags-json>
  python lab_bucket.py delete <bucket> <region> <force: true|false>

create is idempotent (an existing bucket we own is kept). delete with force=true
removes every object version and delete marker first (= force_destroy).
Credentials: the AWS CLI default chain (lab env vars), never passed as arguments.
"""

import json
import subprocess
import sys
import tempfile


def aws(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    # Safe: argv list (no shell), the program is always the AWS CLI, and the
    # subcommands/flags are fixed in this file; the only values come from our own
    # Terraform config (bucket name, region, tags), never from users or the network.
    return subprocess.run(  # noqa: S603
        ["aws", *args, "--output", "json"],  # noqa: S607 - aws from PATH, as in every lab shell
        capture_output=True,
        text=True,
        check=check,
    )


def exists(bucket: str, region: str) -> bool:
    r = aws("s3api", "head-bucket", "--bucket", bucket, "--region", region, check=False)
    if r.returncode == 0:
        return True
    if "Not Found" in r.stderr or "404" in r.stderr or "NoSuchBucket" in r.stderr:
        return False
    sys.exit(f"head-bucket {bucket}: {r.stderr.strip()}")


def create(bucket: str, region: str, tags_json: str) -> None:
    if exists(bucket, region):
        print(f"bucket {bucket} already exists: kept")
    else:
        args = ["s3api", "create-bucket", "--bucket", bucket, "--region", region]
        if region != "us-east-1":
            args += ["--create-bucket-configuration", f"LocationConstraint={region}"]
        aws(*args)
        aws("s3api", "wait", "bucket-exists", "--bucket", bucket, "--region", region)
        print(f"bucket {bucket} created")
    tag_set = [{"Key": k, "Value": v} for k, v in json.loads(tags_json).items()]
    aws(
        "s3api",
        "put-bucket-tagging",
        "--bucket",
        bucket,
        "--region",
        region,
        "--tagging",
        json.dumps({"TagSet": tag_set}),
    )


def delete(bucket: str, region: str, force: bool) -> None:
    if not exists(bucket, region):
        print(f"bucket {bucket} does not exist: nothing to delete")
        return
    if force:
        while True:
            page = json.loads(
                aws(
                    "s3api", "list-object-versions", "--bucket", bucket, "--region", region, "--max-items", "1000"
                ).stdout
                or "{}"
            )
            objects = [
                {"Key": o["Key"], "VersionId": o["VersionId"]}
                for o in page.get("Versions", []) + page.get("DeleteMarkers", [])
            ]
            if not objects:
                break
            with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
                json.dump({"Objects": objects, "Quiet": True}, f)
            aws("s3api", "delete-objects", "--bucket", bucket, "--region", region, "--delete", f"file://{f.name}")
            print(f"deleted {len(objects)} object versions")
    aws("s3api", "delete-bucket", "--bucket", bucket, "--region", region)
    print(f"bucket {bucket} deleted")


if __name__ == "__main__":
    action, bucket, region, extra = sys.argv[1:5]
    try:
        if action == "create":
            create(bucket, region, extra)
        elif action == "delete":
            delete(bucket, region, extra == "true")
        else:
            sys.exit(f"unknown action {action}")
    except subprocess.CalledProcessError as e:
        sys.exit(f"aws {' '.join(e.cmd[1:4])} failed: {e.stderr.strip()}")
