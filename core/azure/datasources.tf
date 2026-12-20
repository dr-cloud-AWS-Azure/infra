# 프로젝트 리소스 그룹 (global 이 만든다). 새로 만들지 않고 조회해서 모든 계층이 같이 쓴다
data "azurerm_resource_group" "this" {
  name = local.resource_group_name
}

# CI 가 apply 할 때 쓰는 관리 ID (공유, 조회만). AKS 클러스터도 이 관리 ID 를 쓴다
#   구독 Contributor 라서 VNet · 사설 DNS 영역 권한을 따로 할당하지 않아도 된다
data "azurerm_user_assigned_identity" "apply" {
  name                = local.infra.apply.identity_name
  resource_group_name = local.infra.apply.identity_rg
}

# shared 가 만든 ACR
data "azurerm_container_registry" "this" {
  name                = local.infra.acr.name
  resource_group_name = local.resource_group_name
}
