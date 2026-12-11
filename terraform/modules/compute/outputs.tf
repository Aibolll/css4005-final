output "ecr_repository_url" {
  description = "Push target for CI: <url>:<git-sha>."
  value       = aws_ecr_repository.app.repository_url
}

output "k3s_server_id" {
  description = "Instance id of the k3s server (SSM target for deploy.sh / kubectl)."
  value       = aws_instance.server.id
}

output "k3s_server_ip" {
  description = "Private IP of the k3s API (agents join https://<ip>:6443)."
  value       = aws_instance.server.private_ip
}

output "agent_asg_name" {
  description = "Auto Scaling Group of the k3s agents."
  value       = aws_autoscaling_group.agents.name
}
