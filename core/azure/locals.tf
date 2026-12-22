locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vnet-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # 프로젝트 전체가 쓰는 리소스 그룹 하나 (global 이 만든다). 새 리소스 그룹을 만들지 말고 data 로 조회해서 쓴다
  resource_group_name = "${local.namespace}-rg-main"

  # Active 리전 (한국 중부)
  # tflint-ignore: terraform_unused_declarations
  azure_location = "koreacentral"

  # 비밀번호 사본을 넣을 AWS Secrets Manager 리전 (DB 작업 CodeBuild 가 읽는다)
  aws_region = "ap-northeast-2"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "core/azure"
  }

  # 다른 스택이 만든 것 (이름으로 찾는다)
  infra = {
    acr = {
      name = replace("${local.namespace}acr", "-", "")
    }

    apply = {
      identity_name = "kdt-github-action"
      identity_rg   = "doloop-dr-rg-bootstrap"
    }
  }
}
