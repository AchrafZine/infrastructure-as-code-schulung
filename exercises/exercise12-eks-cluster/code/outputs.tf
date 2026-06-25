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

output "node_group_name" {
  description = "Name of the managed node group"
  value       = aws_eks_node_group.main_nodes.node_group_name
}

output "kubeconfig_command" {
  description = "Command to configure kubectl to connect to this cluster"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main_cluster.name}"
}

output "test_commands" {
  description = "Commands to test the EKS cluster"
  value = <<-EOT
# Configure kubectl
aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main_cluster.name}

# Check cluster info
kubectl cluster-info

# List nodes (should show 2 t3.medium instances)
kubectl get nodes

# List all namespaces
kubectl get namespaces

# Check system pods
kubectl get pods -n kube-system

# Deploy a test app
kubectl create deployment nginx --image=nginx
kubectl expose deployment nginx --port=80 --type=NodePort
kubectl get svc nginx

# Clean up test
kubectl delete deployment nginx
kubectl delete svc nginx
  EOT
}
