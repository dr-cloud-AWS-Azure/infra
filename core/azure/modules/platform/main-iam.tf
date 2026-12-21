#
# 노드(kubelet)가 ACR 에서 이미지를 pull 할 수 있게 한다
#
resource "azurerm_role_assignment" "kubelet_acr_pull" {
  scope                = local.aks.acr_id
  role_definition_name = "AcrPull"
  principal_id         = azapi_resource.aks.output.kubelet_object_id
  principal_type       = "ServicePrincipal"
}

#
# 클러스터 관리자 (CI 가 Argo CD 를 설치할 때 쓴다)
#
resource "azurerm_role_assignment" "cluster_admin" {
  for_each = local.aks.access_admin_principal_ids

  scope                = azapi_resource.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
}

#
# External Secrets 관리 ID
#   AKS 의 External Secrets 서비스 계정이 이 관리 ID 로 로그인한다 (비밀번호 없이 OIDC 토큰으로)
#   Key Vault 를 읽는 권한은 vault 의 액세스 정책으로 준다 (main-keyvault.tf)
#
resource "azurerm_user_assigned_identity" "external_secrets" {
  name                = "${local.namespace}-id-${local.external_secrets.name}"
  resource_group_name = local.resource_group_name
  location            = local.location

  tags = local.tags
}

resource "azurerm_federated_identity_credential" "external_secrets" {
  name                      = "aks-${local.external_secrets.service_account}"
  user_assigned_identity_id = azurerm_user_assigned_identity.external_secrets.id

  issuer   = local.external_secrets.oidc_issuer_url
  subject  = "system:serviceaccount:${local.external_secrets.namespace}:${local.external_secrets.service_account}"
  audience = ["api://AzureADTokenExchange"]
}
