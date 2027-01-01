output "directory_id" {
  value = aws_directory_service_directory.corp.id
}

output "directory_dns" {
  value = aws_directory_service_directory.corp.dns_ip_addresses
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "directory_subnets" {
  value = { for s in aws_subnet.private : s.id => s.availability_zone }
}

output "app_instance_id" {
  value = aws_instance.app.id
}

output "control_instance_id" {
  value = aws_instance.control.id
}

output "directory_admin_password" {
  description = "Read with: terraform output -raw directory_admin_password"
  value       = random_password.directory_admin.result
  sensitive   = true
}
