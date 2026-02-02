# 1. RETRIEVE AVAILABLE ZONES
# Dynamically get the available zones in the selected region (e.g., us-east-1a, us-east-1b)
data "aws_availability_zones" "available" {}

# 2. VPC MODULE
# Creates a VPC with Public (ALB) and Private (App) subnets
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.5.0" # Pinning versions is best practice

  name = "${var.app_name}-vpc"
  cidr = var.vpc_cidr

  # Select the first two available zones for High Availability
  azs             = slice(data.aws_availability_zones.available.names, 0, 2)
  private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24"]

  # NAT Gateway Configuration
  # Required for private nodes to download Docker images from ECR
  enable_nat_gateway = true
  single_nat_gateway = false # High Availability: One NAT Gateway per AZ
  one_nat_gateway_per_az = true

  # DNS Hostnames required for EKS
  enable_dns_hostnames = true

  # REQUIRED TAGS FOR ALB CONTROLLER
  # These tags tell the Load Balancer where to place the ALB (Public) and where the app is (Private)
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }
}

# 3. EKS CLUSTER MODULE
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.2.0"

  cluster_name    = var.cluster_name
  cluster_version = "1.29"

  # Network config
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Grant admin permissions to the user running Terraform
  enable_cluster_creator_admin_permissions = true
  
  # Allow external access to the Kubernetes API (for your local kubectl)
  cluster_endpoint_public_access = true

  # IRSA (IAM Roles for Service Accounts) 
  # This allows Kubernetes pods (like the ALB controller) to assume AWS IAM roles
  enable_irsa = true

  eks_managed_node_groups = {
    main = {
      min_size     = 2
      max_size     = 4
      desired_size = 2

      instance_types = ["t3.medium"]
      capacity_type  = "ON_DEMAND"
    }
  }
}

# 4. ECR REPOSITORY
# Where we will push our JS App images
resource "aws_ecr_repository" "app_repo" {
  name                 = var.app_name
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }
}

# 5. IAM ROLE FOR LOAD BALANCER CONTROLLER
# The Load Balancer Controller needs permission to talk to AWS API to create ALBs
module "lb_role" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"

  role_name                              = "${var.cluster_name}-lb-role"
  attach_load_balancer_controller_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}

# 6. HELM RELEASE: AWS LOAD BALANCER CONTROLLER
# actually installs the software inside Kubernetes that manages ALBs
resource "helm_release" "alb_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  namespace  = "kube-system"

  set {
    name  = "clusterName"
    value = module.eks.cluster_name
  }

  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  # Link the IAM Role we created in step 5 to this Helm Chart
  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = module.lb_role.iam_role_arn
  }

  # Ensure the VPC and EKS are ready before installing this
  depends_on = [
    module.eks,
    module.vpc
  ]
}