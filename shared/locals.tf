locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vnet-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # 프로젝트 전체가 쓰는 리소스 그룹 하나 (global 이 만든다)
  resource_group_name = "${local.namespace}-rg-main"

  # DR 리전 (서울). Azure(Active)와 같은 한국에 둔다
  aws_region = "ap-northeast-2"

  # Active 리전 (한국 중부)
  # tflint-ignore: terraform_unused_declarations
  azure_location = "koreacentral"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "shared"
  }

  # 이미지 저장소: ECR · ACR 모두 ${image_prefix}-${앱} (app 의 IMAGE_PREFIX · 앱 디렉터리, k8s overlays 와 같은 이름)
  image_prefix = "${local.namespace}-petclinic"
  apps         = ["web", "was"]

  # ACR 이름은 전 세계에서 유일해야 하고 영문 소문자 · 숫자만 쓴다 (app 의 ACR_NAME)
  acr_name = replace("${local.namespace}acr", "-", "")

  # global 이 만든 이미지 push 용 자격 증명 (이름으로 찾는다)
  release = {
    aws_role_name       = "${local.namespace}-iamrole-github-actions-release"
    azure_identity_name = "${local.namespace}-id-github-actions-release"
    azure_identity_rg   = local.resource_group_name
  }
}
