output "instance_ids" {
  description = "probe name -> instance ID (empty when disabled)."
  value       = { for k, i in aws_instance.probe : k => i.id }
}

output "public_probe_ip" {
  description = "Public IP of the public probe (empty when disabled)."
  value       = try(aws_instance.probe["public"].public_ip, null)
}
