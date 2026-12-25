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
        # 팀장. 비공개 클러스터라 kubectl 은 VPC 안에서만 된다. 콘솔에서 리소스를 보는 데 쓴다
        "user/kdt18" = "AmazonEKSClusterAdminPolicy"

        # CI 역할은 클러스터에 직접 접속하지 않는다. helm 은 platform 모듈의 helm 실행기(CodeBuild)가 실행한다
      }
    }

    # core/azure network 모듈의 MySQL 서브넷 대역
    azure = {
      mysql_cidr = "172.20.4.0/24"
      # core/azure network 모듈의 VNet 전체 대역 (점프 서버가 AKS Grafana 에 닿는다)
      vnet_cidr = "172.20.0.0/16"
    }
  }
}
