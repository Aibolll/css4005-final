# SKELETON (steps 4-5). Planned resources:
#   - ECR repository "${name_prefix}-app" (scan on push, immutable tags)
#   - k3s SERVER: one EC2 instance in app subnet zone a
#   - k3s AGENTS: launch template + Auto Scaling Group over both app subnets,
#     min 2 / desired 2 / max 4 (lab limit), join token read from Secrets Manager
#   - target tracking scaling policy (steady traffic: modest CPU target)
#   - ALB in both public subnets, target group -> ingress NodePort 30080,
#     health check /readyz, HTTPS listener with a self-signed cert imported to ACM
