output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = aws_eks_cluster.main_cluster.name
}

output "cluster_endpoint" {
  description = "API server endpoint of the EKS cluster"
  value       = aws_eks_cluster.main_cluster.endpoint
}

output "cluster_version" {
  description = "Kubernetes version running on the cluster"
  value       = aws_eks_cluster.main_cluster.version
}

output "ecr_backend_url" {
  description = "ECR repository URL for the backend image"
  value       = aws_ecr_repository.backend.repository_url
}

output "ecr_frontend_url" {
  description = "ECR repository URL for the frontend image"
  value       = aws_ecr_repository.frontend.repository_url
}

output "test_commands" {
  description = "Commands to test the cluster and fullstack app"
  value = <<-EOT
    # 1. Configure kubectl
    aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main_cluster.name}

    # 2. Check cluster nodes
    kubectl get nodes

    # 3. Check app pods and services
    kubectl get pods,svc -n fullstack-app

    # 4. Access the app via port-forward (recommended)
    kubectl port-forward -n fullstack-app svc/frontend 8080:80
    # Then open http://localhost:8080 in your browser

    # 5. Test the backend API (in another terminal while port-forward is running)
    curl http://localhost:8080/api/tasks
  EOT
}