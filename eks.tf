module "eks" {
  source             = "terraform-aws-modules/eks/aws"
  version            = "21.24.0"
  kubernetes_version = "1.33"

  # Cluster information
  name                   = local.cluster_name
  endpoint_public_access = true

  # EKS addons
  addons = {
    vpc-cni = {
      most_recent    = true
      before_compute = true
    }

    kube-proxy = {
      most_recent = true
    }

    coredns = {
      most_recent = true
    }
  }
  # Network
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  #control-plane network
  control_plane_subnet_ids = module.vpc.intra_subnets

  # Managed worker nodes
  eks_managed_node_groups = {
    ngroup = {
      min_size     = 1
      max_size     = 3
      desired_size = 2

      instance_types = ["t3.small"]
      capacity_type  = "ON_DEMAND"

      tags = {
        Environment = "dev"
        Terraform   = "true"
      }
    }
  }
}