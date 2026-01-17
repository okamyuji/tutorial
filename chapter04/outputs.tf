output "cluster_endpoint" {
  description = "EKSクラスターのエンドポイント"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_name" {
  description = "EKSクラスター名"
  value       = aws_eks_cluster.main.name
}

output "cluster_security_group_id" {
  description = "EKSクラスターのセキュリティグループID"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "kubeconfig_command" {
  description = "kubeconfigを設定するコマンド"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${aws_eks_cluster.main.name}"
}
