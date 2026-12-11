output "sns_topic_arn" {
  description = "Alarm notifications topic."
  value       = aws_sns_topic.alarms.arn
}

output "dashboard_url" {
  description = "CloudWatch dashboard (console)."
  value       = "https://${local.region}.console.aws.amazon.com/cloudwatch/home?region=${local.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.main.dashboard_name}"
}

output "log_group_names" {
  description = "Centralized log groups (fluent-bit)."
  value       = { for k, g in aws_cloudwatch_log_group.this : k => g.name }
}

output "alarm_names" {
  description = "All alarm names (for `aws cloudwatch describe-alarms`)."
  value = concat(
    [for a in aws_cloudwatch_metric_alarm.cpu : a.alarm_name],
    [for a in aws_cloudwatch_metric_alarm.db_disk : a.alarm_name],
    [
      aws_cloudwatch_metric_alarm.http_5xx.alarm_name,
      aws_cloudwatch_metric_alarm.unhealthy_targets.alarm_name,
      aws_cloudwatch_metric_alarm.p95_latency.alarm_name,
      aws_cloudwatch_metric_alarm.replication_lag.alarm_name,
      aws_cloudwatch_metric_alarm.pods_ready.alarm_name,
    ],
  )
}
