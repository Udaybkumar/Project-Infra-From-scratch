output "cluster_name" {
  description = "Kubernetes Cluster Name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint for EKS control plane"
  value       = module.eks.cluster_endpoint
}

output "region" {
  description = "AWS Region"
  value       = var.aws_region
}

output "ecr_repository_url" {
  description = "The URL of the ECR repository to push Docker images to"
  value       = aws_ecr_repository.app_repo.repository_url
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}