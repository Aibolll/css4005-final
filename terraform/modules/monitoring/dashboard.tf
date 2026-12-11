# One dashboard, rows top to bottom: ALB / app RED -> nodes -> pods + HPA -> DB.
locals {
  lb = var.alb_arn_suffix
  tg = var.target_group_arn_suffix
  cw = "CampusPlatform"
  p  = var.name_prefix

  widgets = [
    { type = "text", x = 0, y = 0, width = 24, height = 1, properties = {
      markdown = "## ${var.name_prefix}: ALB -> Traefik -> campus-app (k3s) -> PostgreSQL primary/replica. Alarms: CPU > ${var.alert_cpu_pct} %, 5xx > ${var.alert_5xx_per_min}/min, unhealthy targets, p95, replication lag, disk, pods."
    } },

    # --- Row 1: load balancer + app RED (Rate, Errors, Duration) -------------
    { type = "metric", x = 0, y = 1, width = 8, height = 6, properties = {
      title   = "Rate: requests per minute", region = local.region, stat = "Sum", period = 60, view = "timeSeries",
      metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.lb, { label = "requests" }]]
    } },
    { type = "metric", x = 8, y = 1, width = 8, height = 6, properties = {
      title = "Errors: 4xx / 5xx per minute", region = local.region, stat = "Sum", period = 60, view = "timeSeries",
      metrics = [
        ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "TargetGroup", local.tg, "LoadBalancer", local.lb, { label = "app 5xx", color = "#d62728" }],
        ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", local.lb, { label = "ALB 5xx", color = "#ff7f0e" }],
        ["AWS/ApplicationELB", "HTTPCode_Target_4XX_Count", "TargetGroup", local.tg, "LoadBalancer", local.lb, { label = "app 4xx", color = "#bcbd22" }],
      ]
      annotations = { horizontal = [{ label = "5xx alarm", value = var.alert_5xx_per_min }] }
    } },
    { type = "metric", x = 16, y = 1, width = 8, height = 6, properties = {
      title = "Duration: target response time (s)", region = local.region, period = 60, view = "timeSeries",
      metrics = [
        ["AWS/ApplicationELB", "TargetResponseTime", "TargetGroup", local.tg, "LoadBalancer", local.lb, { stat = "p50", label = "p50" }],
        ["...", { stat = "p95", label = "p95" }],
        ["...", { stat = "p99", label = "p99" }],
      ]
      annotations = { horizontal = [{ label = "p95 alarm", value = var.p95_latency_seconds }] }
    } },

    # --- Row 2: targets + nodes ----------------------------------------------
    { type = "metric", x = 0, y = 7, width = 8, height = 6, properties = {
      title = "ALB targets (healthy / unhealthy)", region = local.region, stat = "Maximum", period = 60, view = "timeSeries",
      metrics = [
        ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", local.tg, "LoadBalancer", local.lb, { label = "healthy", color = "#2ca02c" }],
        ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", local.tg, "LoadBalancer", local.lb, { label = "unhealthy", color = "#d62728" }],
      ]
    } },
    { type = "metric", x = 8, y = 7, width = 8, height = 6, properties = {
      title = "Node CPU % (agents ASG avg, server)", region = local.region, stat = "Average", period = 300, view = "timeSeries",
      metrics = [
        ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.agent_asg_name, { label = "agents (ASG avg)" }],
        ["AWS/EC2", "CPUUtilization", "InstanceId", var.k3s_server_id, { label = "k3s server" }],
      ]
      annotations = { horizontal = [{ label = "CPU alarm", value = var.alert_cpu_pct }, { label = "ASG target", value = var.node_cpu_target, color = "#7f7f7f" }] }
    } },
    { type = "metric", x = 16, y = 7, width = 8, height = 6, properties = {
      title = "Nodes: ASG instances + k3s Ready", region = local.region, stat = "Maximum", period = 60, view = "timeSeries",
      metrics = [
        ["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.agent_asg_name, { label = "ASG in service" }],
        ["AWS/AutoScaling", "GroupDesiredCapacity", "AutoScalingGroupName", var.agent_asg_name, { label = "ASG desired" }],
        [local.cw, "NodesReady", "Project", local.p, { label = "k3s nodes Ready" }],
      ]
    } },

    # --- Row 3: pods + HPA (k8s-metrics.sh on the server, every minute) -------
    { type = "metric", x = 0, y = 13, width = 12, height = 6, properties = {
      title = "Pods + HPA replicas", region = local.region, stat = "Maximum", period = 60, view = "timeSeries",
      metrics = [
        [local.cw, "AppPodsReady", "Project", local.p, { label = "app pods ready" }],
        [local.cw, "HpaCurrentReplicas", "Project", local.p, { label = "HPA current" }],
        [local.cw, "HpaDesiredReplicas", "Project", local.p, { label = "HPA desired" }],
        [local.cw, "AppPodRestarts", "Project", local.p, { label = "restarts (total)" }],
      ]
    } },
    { type = "metric", x = 12, y = 13, width = 12, height = 6, properties = {
      title       = "HPA CPU % of requests (target ${var.hpa_cpu_target} %)", region = local.region, stat = "Average", period = 60, view = "timeSeries",
      metrics     = [[local.cw, "HpaCpuUtilization", "Project", local.p, { label = "pod CPU % of request" }]]
      annotations = { horizontal = [{ label = "HPA target", value = var.hpa_cpu_target }] }
    } },

    # --- Row 4: database -------------------------------------------------------
    { type = "metric", x = 0, y = 19, width = 8, height = 6, properties = {
      title = "DB replication lag (s) + replicas streaming", region = local.region, stat = "Maximum", period = 60, view = "timeSeries",
      metrics = [
        [local.cw, "ReplicationLagSeconds", "Project", local.p, "Role", "replica", { label = "lag (s)" }],
        [local.cw, "ReplicasStreaming", "Project", local.p, "Role", "primary", { label = "replicas streaming", yAxis = "right" }],
      ]
      annotations = { horizontal = [{ label = "lag alarm", value = var.replication_lag_seconds }] }
    } },
    { type = "metric", x = 8, y = 19, width = 8, height = 6, properties = {
      title = "DB data disk used %", region = local.region, stat = "Maximum", period = 300, view = "timeSeries",
      metrics = [
        [local.cw, "DataDiskUsedPercent", "Project", local.p, "Role", "primary", { label = "primary" }],
        [local.cw, "DataDiskUsedPercent", "Project", local.p, "Role", "replica", { label = "replica" }],
      ]
      annotations = { horizontal = [{ label = "disk alarm", value = var.disk_used_pct }] }
    } },
    { type = "metric", x = 16, y = 19, width = 8, height = 6, properties = {
      title       = "DB node CPU %", region = local.region, stat = "Average", period = 300, view = "timeSeries",
      metrics     = [for role, id in var.db_instance_ids : ["AWS/EC2", "CPUUtilization", "InstanceId", id, { label = role }]]
      annotations = { horizontal = [{ label = "CPU alarm", value = var.alert_cpu_pct }] }
    } },

    # --- Row 5: alarms overview ------------------------------------------------
    { type = "alarm", x = 0, y = 25, width = 24, height = 4, properties = {
      title = "Alarms",
      alarms = concat(
        [for a in aws_cloudwatch_metric_alarm.cpu : a.arn],
        [for a in aws_cloudwatch_metric_alarm.db_disk : a.arn],
        [
          aws_cloudwatch_metric_alarm.http_5xx.arn,
          aws_cloudwatch_metric_alarm.unhealthy_targets.arn,
          aws_cloudwatch_metric_alarm.p95_latency.arn,
          aws_cloudwatch_metric_alarm.replication_lag.arn,
          aws_cloudwatch_metric_alarm.pods_ready.arn,
        ],
      )
    } },
  ]
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = var.name_prefix
  dashboard_body = jsonencode({ widgets = local.widgets })
}
