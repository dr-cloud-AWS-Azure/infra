# global 이 만든 이미지 push 용 자격 증명을 이름으로 찾는다 (이름은 locals.tf 의 release)
#   global 의 state 를 직접 읽지 않아서 두 스택이 서로의 state 에 묶이지 않는다

# AWS: ECR push 정책을 붙일 역할
data "aws_iam_role" "release" {
  name = local.release.aws_role_name
}

# Azure: AcrPush 를 줄 관리 ID
data "azurerm_user_assigned_identity" "release" {
  name                = local.release.azure_identity_name
  resource_group_name = local.release.azure_identity_rg
}
