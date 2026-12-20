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
    # core/azure network 모듈의 MySQL 서브넷 대역
    azure = {
      mysql_cidr = "172.20.4.0/24"
    }
  }
}
