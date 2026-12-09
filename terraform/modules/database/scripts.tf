# The DB scripts are kept in git (modules/database/scripts/) and uploaded to the
# private bucket under scripts/db/. User data downloads them at boot with the
# instance profile. This keeps user data small and contains no secrets.
# source_hash: a changed script is re-uploaded (with SSE-KMS the ETag is not the MD5).

resource "aws_s3_object" "db_scripts" {
  for_each = fileset("${path.module}/scripts", "*")

  bucket       = var.bucket_name
  key          = "scripts/db/${each.value}"
  source       = "${path.module}/scripts/${each.value}"
  source_hash  = filemd5("${path.module}/scripts/${each.value}")
  content_type = "text/plain"
}
