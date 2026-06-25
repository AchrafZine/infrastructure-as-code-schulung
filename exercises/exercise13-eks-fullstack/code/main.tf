terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}

data "aws_vpc" "selected" {
  default = var.vpc_id == "" ? true : null
  id      = var.vpc_id != "" ? var.vpc_id : null
}

data "aws_subnets" "eks_subnets" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.selected.id]
  }

  filter {
    name   = "availability-zone"
    values = var.availability_zones
  }
}

data "aws_iam_role" "lab_role" {
  name = var.iam_role_name
}

# ─── EKS CLUSTER ───────────────────────────────────────────────

resource "aws_eks_cluster" "main_cluster" {
  name     = var.cluster_name
  role_arn = data.aws_iam_role.lab_role.arn

  vpc_config {
    subnet_ids = data.aws_subnets.eks_subnets.ids
  }
}

locals {
  node_group_name = var.node_group_name != "" ? var.node_group_name : "${var.cluster_name}-node-group"
}

resource "aws_eks_node_group" "main_nodes" {
  cluster_name    = aws_eks_cluster.main_cluster.name
  node_group_name = local.node_group_name
  node_role_arn   = data.aws_iam_role.lab_role.arn
  subnet_ids      = data.aws_subnets.eks_subnets.ids

  scaling_config {
    desired_size = var.node_desired_size
    max_size     = var.node_max_size
    min_size     = var.node_min_size
  }

  instance_types = [var.node_instance_type]
}

# ─── ECR REPOSITORIES ──────────────────────────────────────────
# EKS pulls images from a registry — local images (imagePullPolicy: Never)
# only work on single-node setups like k3s. ECR is the AWS-native registry.

resource "aws_ecr_repository" "backend" {
  name         = "${var.cluster_name}-backend"
  force_delete = true
}

resource "aws_ecr_repository" "frontend" {
  name         = "${var.cluster_name}-frontend"
  force_delete = true
}

locals {
  ecr_registry   = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
  app_path       = "${path.module}/../../../simple-fullstack-app"
}

# ─── BUILD & PUSH DOCKER IMAGES ────────────────────────────────

resource "null_resource" "build_and_push_images" {
  depends_on = [aws_ecr_repository.backend, aws_ecr_repository.frontend]

  triggers = {
    backend_dockerfile  = filesha1("${local.app_path}/backend/Dockerfile")
    frontend_dockerfile = filesha1("${local.app_path}/frontend/Dockerfile")
    backend_repo_url    = aws_ecr_repository.backend.repository_url
    frontend_repo_url   = aws_ecr_repository.frontend.repository_url
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -e

      echo "=== Logging in to ECR ==="
      aws ecr get-login-password --region ${var.aws_region} | \
        docker login --username AWS --password-stdin ${local.ecr_registry}

      echo "=== Building and pushing backend image ==="
      docker build -t ${aws_ecr_repository.backend.repository_url}:latest ${local.app_path}/backend
      docker push ${aws_ecr_repository.backend.repository_url}:latest

      echo "=== Building and pushing frontend image ==="
      docker build -t ${aws_ecr_repository.frontend.repository_url}:latest ${local.app_path}/frontend
      docker push ${aws_ecr_repository.frontend.repository_url}:latest

      echo "=== Images pushed successfully ==="
    EOT
  }
}

# ─── DEPLOY APP TO EKS ─────────────────────────────────────────

resource "null_resource" "deploy_app" {
  depends_on = [
    aws_eks_node_group.main_nodes,
    null_resource.build_and_push_images,
  ]

  triggers = {
    cluster_name   = aws_eks_cluster.main_cluster.name
    backend_image  = aws_ecr_repository.backend.repository_url
    frontend_image = aws_ecr_repository.frontend.repository_url
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -e

      echo "=== Configuring kubectl ==="
      aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main_cluster.name}

      echo "=== Creating namespace ==="
      kubectl apply -f ${local.app_path}/k8s/namespace.yaml
      sleep 3

      echo "=== Creating storage class with Immediate binding ==="
      cat <<'SC' | kubectl apply -f -
      apiVersion: storage.k8s.io/v1
      kind: StorageClass
      metadata:
        name: gp2-immediate
      provisioner: kubernetes.io/aws-ebs
      reclaimPolicy: Delete
      volumeBindingMode: Immediate
      allowVolumeExpansion: false
      parameters:
        type: gp2
      SC

      echo "=== Creating database resources ==="
      kubectl apply -f ${local.app_path}/k8s/database.yaml

      echo "=== Patching database to use emptyDir (no PVC needed) ==="
      kubectl patch deployment database -n fullstack-app --type='json' \
        -p='[{"op": "replace", "path": "/spec/template/spec/volumes/0", "value": {"name": "postgres-data", "emptyDir": {}}}]'

      echo "=== Deploying backend (with ECR image) ==="
      sed 's|fullstack-backend:latest|${aws_ecr_repository.backend.repository_url}:latest|g; /imagePullPolicy: Never/d' \
        ${local.app_path}/k8s/backend.yaml | kubectl apply -f -

      echo "=== Deploying frontend (with ECR image) ==="
      sed 's|fullstack-frontend:latest|${aws_ecr_repository.frontend.repository_url}:latest|g; /imagePullPolicy: Never/d' \
        ${local.app_path}/k8s/frontend.yaml | kubectl apply -f -

      echo "=== Waiting for pods to become ready (this may take 2-3 minutes) ==="
      kubectl wait --for=condition=ready pod -l app=database -n fullstack-app --timeout=300s || true
      kubectl wait --for=condition=ready pod -l app=backend  -n fullstack-app --timeout=300s || true
      kubectl wait --for=condition=ready pod -l app=frontend -n fullstack-app --timeout=300s || true

      echo "=== Deployment complete ==="
      kubectl get pods,svc -n fullstack-app
    EOT
  }
}
