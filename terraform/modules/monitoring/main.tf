# SKELETON (step 7). Planned resources:
#   - SNS topic for alarms (email subscription confirmed by the student)
#   - CloudWatch alarms: CPU > 70 %, 5xx > 10/min, unhealthy ALB targets,
#     p95 latency, replication lag / disk usage
#   - CloudWatch dashboard: ALB, app RED metrics, nodes/pods/HPA, DB
#   - log groups for app (pod) logs and PostgreSQL logs, retention 14 days
#   - saved Logs Insights query that follows one request_id
