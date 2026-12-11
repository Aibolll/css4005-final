locals {
  alarm_actions = [aws_sns_topic.alarms.arn]

  # CPU > alert_cpu_pct (variant: 70 %) on every compute group.
  cpu_targets = merge(
    { "k3s-agents" = { AutoScalingGroupName = var.agent_asg_name } },
    { "k3s-server" = { InstanceId = var.k3s_server_id } },
    { for role, id in var.db_instance_ids : "db-${role}" => { InstanceId = id } },
  )

  alb_dims = {
    LoadBalancer = var.alb_arn_suffix
    TargetGroup  = var.target_group_arn_suffix
  }
}

# 1. CPU (variant alert_cpu_pct = 70). EC2 basic monitoring = 5-minute datapoints,
#    so 2 x 5 min: a short spike does not page, a sustained 10 minutes does.
resource "aws_cloudwatch_metric_alarm" "cpu" {
  for_each = local.cpu_targets

  alarm_name          = "${var.name_prefix}-cpu-high-${each.key}"
  alarm_description   = "CPU > ${var.alert_cpu_pct} % for 10 min on ${each.key} (variant alert_cpu_pct). Runbook: REPORT §12."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = each.value
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.alert_cpu_pct
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching" # stopped lab instance = no data, not an incident
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 2. 5xx > alert_5xx_per_min (variant: 10) per minute = app 5xx + ALB-generated 5xx
#    (502/503/504 when no healthy target).
resource "aws_cloudwatch_metric_alarm" "http_5xx" {
  alarm_name          = "${var.name_prefix}-5xx-per-minute"
  alarm_description   = "More than ${var.alert_5xx_per_min} HTTP 5xx per minute (target + ALB). Variant alert_5xx_per_min."
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  threshold           = var.alert_5xx_per_min
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching" # no requests = no errors
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  metric_query {
    id          = "total5xx"
    expression  = "FILL(target5xx, 0) + FILL(elb5xx, 0)"
    label       = "5xx per minute"
    return_data = true
  }
  metric_query {
    id = "target5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = local.alb_dims
      stat        = "Sum"
      period      = 60
    }
  }
  metric_query {
    id = "elb5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      stat        = "Sum"
      period      = 60
    }
  }
}

# 3. Unhealthy targets: any agent failing /readyz for 2 minutes.
resource "aws_cloudwatch_metric_alarm" "unhealthy_targets" {
  alarm_name          = "${var.name_prefix}-unhealthy-targets"
  alarm_description   = "At least one k3s agent fails the ALB health check (/readyz) for 2 min."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = local.alb_dims
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 4. Latency: p95 of the server-side response time (ALB -> target).
resource "aws_cloudwatch_metric_alarm" "p95_latency" {
  alarm_name          = "${var.name_prefix}-p95-latency"
  alarm_description   = "p95 TargetResponseTime > ${var.p95_latency_seconds} s for 3 min (server side, without client network)."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = local.alb_dims
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 3
  threshold           = var.p95_latency_seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 5. Replication lag (db-metrics.sh on the replica, every minute). Missing data =
#    breaching: if the replica (or its metric job) is down, that IS the incident.
resource "aws_cloudwatch_metric_alarm" "replication_lag" {
  alarm_name          = "${var.name_prefix}-db-replication-lag"
  alarm_description   = "Replica lag > ${var.replication_lag_seconds} s for 3 min, or no lag metric (replica down). RPO 15 min."
  namespace           = "CampusPlatform"
  metric_name         = "ReplicationLagSeconds"
  dimensions          = { Project = var.name_prefix, Role = "replica" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = var.replication_lag_seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 6. DB data disk usage, both nodes.
resource "aws_cloudwatch_metric_alarm" "db_disk" {
  for_each = toset(["primary", "replica"])

  alarm_name          = "${var.name_prefix}-db-disk-${each.key}"
  alarm_description   = "PostgreSQL data disk on the ${each.key} > ${var.disk_used_pct} % used."
  namespace           = "CampusPlatform"
  metric_name         = "DataDiskUsedPercent"
  dimensions          = { Project = var.name_prefix, Role = each.key }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.disk_used_pct
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 7. App pods below the Deployment minimum (k8s-metrics.sh on the k3s server).
resource "aws_cloudwatch_metric_alarm" "pods_ready" {
  alarm_name          = "${var.name_prefix}-app-pods-ready-low"
  alarm_description   = "Fewer than 2 ready campus-app pods for 3 min (or the k3s server stopped reporting)."
  namespace           = "CampusPlatform"
  metric_name         = "AppPodsReady"
  dimensions          = { Project = var.name_prefix }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 2
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}
