# 프로젝트 리소스 그룹 (global 이 만든다)
data "azurerm_resource_group" "this" {
  name = local.resource_group_name
}

# ACR (한국): AKS 가 pull 할 이미지 저장소
#   저장소(failover-dr-petclinic-web · failover-dr-petclinic-was)는 첫 push 때 자동으로 생긴다
#   AKS kubelet 의 AcrPull 은 AKS 를 만드는 core/azure 에서 준다 (output acr_id)
resource "azurerm_container_registry" "this" {
  name                = local.acr_name
  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location
  sku                 = "Standard"

  # 사용자 이름 · 비밀번호로 로그인하는 관리자 계정은 끄고, 관리 ID 의 역할(AcrPush · AcrPull)로만 접근한다
  admin_enabled = false

  tags = local.tags
}

# app 레포의 이미지 빌드 워크플로(release 관리 ID)가 ACR 에 push 할 수 있게 한다
#   범위는 이 ACR 하나로 좁힌다
resource "azurerm_role_assignment" "release_acr_push" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = data.azurerm_user_assigned_identity.release.principal_id
  principal_type       = "ServicePrincipal"
}
