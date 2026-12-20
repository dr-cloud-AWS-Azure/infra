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
