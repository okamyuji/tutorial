output "vpc_id" {
  description = "VPCのID"
  value       = aws_vpc.main.id
}

output "subnet_id" {
  description = "サブネットのID"
  value       = aws_subnet.public.id
}
