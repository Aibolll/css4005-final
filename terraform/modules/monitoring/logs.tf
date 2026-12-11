# Centralized logs: fluent-bit (k8s/logging/) ships every container log line to
# CloudWatch Logs; the app writes one JSON line per request with request_id.
#   /<prefix>/app      - campus-app pods (namespace campus)
#   /<prefix>/cluster  - everything else (Traefik access logs, CoreDNS, k3s add-ons)
resource "aws_cloudwatch_log_group" "this" {
  for_each = toset(["app", "cluster"])

  name              = "/${var.name_prefix}/${each.key}"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.observability.arn

  tags = {
    Name = "/${var.name_prefix}/${each.key}"
  }
}

# Saved queries (CloudWatch -> Logs Insights -> Saved queries). fluent-bit merges
# the app's JSON (Merge_Log), so request_id, status, path, duration_ms are fields.
resource "aws_cloudwatch_query_definition" "by_request_id" {
  name            = "${var.name_prefix}/follow-one-request-id"
  log_group_names = [aws_cloudwatch_log_group.this["app"].name]
  query_string    = <<-EOT
    # Replace the id: take it from the x-request-id response header (curl -i) or from an error line.
    fields @timestamp, level, msg, method, path, status, duration_ms, kubernetes.pod_name, kubernetes.host
    | filter request_id = "REPLACE_WITH_REQUEST_ID"
    | sort @timestamp asc
  EOT
}

resource "aws_cloudwatch_query_definition" "errors" {
  name            = "${var.name_prefix}/app-5xx-and-errors"
  log_group_names = [aws_cloudwatch_log_group.this["app"].name]
  query_string    = <<-EOT
    fields @timestamp, request_id, method, path, status, duration_ms, msg, kubernetes.pod_name
    | filter status >= 500 or level = "ERROR"
    | sort @timestamp desc
    | limit 100
  EOT
}

resource "aws_cloudwatch_query_definition" "latency" {
  name            = "${var.name_prefix}/app-latency-by-path"
  log_group_names = [aws_cloudwatch_log_group.this["app"].name]
  query_string    = <<-EOT
    filter msg = "request"
    | stats count(*) as requests, avg(duration_ms) as avg_ms, pct(duration_ms, 95) as p95_ms by path
    | sort requests desc
  EOT
}
