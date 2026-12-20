data "azurerm_resource_group" "this" {
  name = local.aks.resource_group_name
}

# core/azure 가 만든 클러스터
data "azapi_resource" "aks" {
  type = "Microsoft.ContainerService/managedClusters@2026-03-01"

  name      = local.aks.name
  parent_id = data.azurerm_resource_group.this.id

  response_export_values = {
    private_fqdn = "properties.privateFQDN"
  }
}
