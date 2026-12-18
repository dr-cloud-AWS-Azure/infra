# 프로젝트 전체가 쓰는 리소스 그룹 (하나뿐). 다른 스택(shared · core/azure · bootstrap-argocd/azure)은 data 로 조회한다
resource "azurerm_resource_group" "this" {
  name     = local.resource_group_name
  location = local.azure_location

  tags = local.tags
}

# CI 용 사용자 할당 관리 ID. local.ci 의 key 마다 하나씩 만든다 (plan, release)
resource "azurerm_user_assigned_identity" "ci" {
  for_each = local.ci

  name                = "${local.namespace}-id-github-actions-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  tags = local.tags
}

# GitHub OIDC 토큰으로 위 관리 ID 에 로그인하게 해 준다 (키 · 비밀번호 없음)
#   subject 가 정확히 같은 job 의 토큰만 받아들인다 (local.ci 참고)
resource "azurerm_federated_identity_credential" "ci" {
  for_each = local.ci

  name                      = "github-${each.key}"
  user_assigned_identity_id = azurerm_user_assigned_identity.ci[each.key].id
  issuer                    = local.github.oidc_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = each.value.subject
}

# plan 관리 ID: 구독 전체 읽기 전용 (plan 이 Azure 리소스의 현재 상태를 읽을 수 있게)
#   release 관리 ID 의 AcrPush 는 ACR 을 만드는 shared 에서 준다
resource "azurerm_role_assignment" "plan_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.ci["plan"].principal_id
  principal_type       = "ServicePrincipal"
}
