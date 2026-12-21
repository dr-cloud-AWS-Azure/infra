locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vpc-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # DR 리전 (서울). Azure(Active)와 같은 한국에 둔다
  aws_region = "ap-northeast-2"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "core/aws"
  }

  # 다른 스택이 만든 것
  infra = {
    # EKS 접근 권한 (계정 ID 를 뺀 IAM 주체 경로 = EKS 접근 정책)
    eks = {
      access = {
        # CI apply 역할: bootstrap-argocd/aws 가 helm 으로 Argo CD 를 설치한다
        "role/${local.namespace}-iamrole-github-actions-apply" = "AmazonEKSClusterAdminPolicy"

        # CI plan 역할: bootstrap-argocd/aws plan 이 helm 릴리스(Secret)를 읽는다. 바꾸지는 못한다
        "role/${local.namespace}-iamrole-github-actions-plan" = "AmazonEKSAdminViewPolicy"

        # 팀장 로컬 kubectl
        "user/kdt18" = "AmazonEKSClusterAdminPolicy"
      }
    }

    # core/azure network 모듈의 MySQL 서브넷 대역
    azure = {
      mysql_cidr = "172.20.4.0/24"
    }
  }
}
