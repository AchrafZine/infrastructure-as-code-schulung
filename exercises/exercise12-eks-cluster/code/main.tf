terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# 1. Récupération du VPC existant
data "aws_vpc" "selected" {
  default = var.vpc_id == "" ? true : null
  id      = var.vpc_id != "" ? var.vpc_id : null
}

# 2. Récupération des sous-réseaux (en excluant la zone us-east-1e)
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

# 3. Récupération du rôle étudiant pré-existant (LabRole)
data "aws_iam_role" "lab_role" {
  name = var.iam_role_name
}

# 4. Le Cluster EKS (Control Plane)
resource "aws_eks_cluster" "main_cluster" {
  name     = var.cluster_name
  
  # Utilisation du LabRole autorisé
  role_arn = data.aws_iam_role.lab_role.arn

  vpc_config {
    subnet_ids = data.aws_subnets.eks_subnets.ids
  }
}

# 5. Groupe de nœuds gérés (Worker Nodes)
resource "aws_eks_node_group" "main_nodes" {
  cluster_name    = aws_eks_cluster.main_cluster.name
  node_group_name = "${var.cluster_name}-node-group"
  
  # Utilisation du même LabRole pour les serveurs EC2
  node_role_arn   = data.aws_iam_role.lab_role.arn
  subnet_ids      = data.aws_subnets.eks_subnets.ids

  scaling_config {
    desired_size = var.node_desired_size
    max_size     = var.node_max_size
    min_size     = var.node_min_size
  }

  # Taille adaptée pour une application Angular + Node.js + PostgreSQL
  instance_types = [var.node_instance_type]
}
