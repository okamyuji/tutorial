variable "region" {
  description = "AWSリージョン"
  type        = string
  default     = "ap-northeast-1"
}

variable "cluster_name" {
  description = "EKSクラスター名"
  type        = string
  default     = "my-eks-cluster"
}
