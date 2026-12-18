# bootstrap-argocd/aws: EKS 에 Argo CD(Helm) + root Application (site: aws)
terraform {
  required_version = ">= 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
  }

  # bucket · region 은 CI 가 -backend-config 로 넘긴다 (README 3. state)
  backend "s3" {
    key          = "bootstrap-argocd/aws/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = local.aws_region

  default_tags {
    tags = local.tags
  }
}

# core 가 생성한 클러스터에 접속한다. 인증 토큰은 실행할 때마다 AWS CLI 로 발급한다
# apply 역할에 EKS access entry(AmazonEKSClusterAdminPolicy)가 있어야 한다 → core/aws 에서 만든다
provider "helm" {
  kubernetes = {
    host                   = data.aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.this.name, "--region", local.aws_region]
    }
  }
}
