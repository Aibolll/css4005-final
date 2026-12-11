# Node scripts (git: modules/compute/scripts/) -> s3://<bucket>/scripts/k3s/
# Kubernetes manifests (git: k8s/)             -> s3://<bucket>/deploy/k8s/
# The server downloads them at boot and deploy.sh applies the manifests, so
# nothing depends on the student's laptop or on the k3s API being public.

resource "aws_s3_object" "k3s_scripts" {
  for_each = fileset("${path.module}/scripts", "*")

  bucket       = var.bucket_name
  key          = "scripts/k3s/${each.value}"
  source       = "${path.module}/scripts/${each.value}"
  source_hash  = filemd5("${path.module}/scripts/${each.value}")
  content_type = "text/plain"
}

resource "aws_s3_object" "k8s_manifests" {
  for_each = fileset(var.manifests_dir, "**/*.yaml")

  bucket       = var.bucket_name
  key          = "deploy/k8s/${each.value}"
  source       = "${var.manifests_dir}/${each.value}"
  source_hash  = filemd5("${var.manifests_dir}/${each.value}")
  content_type = "text/yaml"
}
