data "azurerm_resource_group" "this" {
  name = local.resource_group_name
}

resource "azurerm_private_dns_zone" "aks" {
  name                = local.private_dns_zone.aks.name
  resource_group_name = local.resource_group_name

  tags = local.tags
}

#
# AKS Automatic
#   노드 풀을 따로 만들지 않는다. 시스템 노드는 AKS 가 관리하고, 앱 노드는 Pod 가 생기면 자동으로 만들어진다
#   azurerm_kubernetes_automatic_cluster 는 서비스 · 파드 대역을 받지 않아 설계한 대역을 쓰려고 azapi 로 만든다
#
resource "azapi_resource" "aks" {
  type = "Microsoft.ContainerService/managedClusters@2026-03-01"

  name      = "${local.namespace}-aks-${local.aks.name}"
  parent_id = data.azurerm_resource_group.this.id
  location  = local.location

  # 직접 만든 VNet 을 쓰려면 사용자 할당 관리 ID 가 필요하다
  identity {
    type         = "UserAssigned"
    identity_ids = [local.aks.identity_id]
  }

  body = {
    sku = {
      name = "Automatic"
      tier = "Standard"
    }

    properties = {
      apiServerAccessProfile = {
        enableVnetIntegration = true
        subnetId              = local.aks.subnet_ids.apiserver

        enablePrivateCluster           = true
        enablePrivateClusterPublicFQDN = local.aks.private_cluster.public_fqdn_enabled
        privateDNSZone                 = azurerm_private_dns_zone.aks.id
      }

      hostedSystemProfile = {
        enabled            = true
        systemNodeSubnetID = local.aks.subnet_ids.system
        nodeSubnetID       = local.aks.subnet_ids.user
      }

      networkProfile = {
        networkPlugin     = "azure"
        networkPluginMode = "overlay"
        networkDataplane  = "cilium"
        outboundType      = "loadBalancer"

        serviceCidr  = local.aks.network.service_cidr
        dnsServiceIP = local.aks.network.dns_service_ip
        podCidr      = local.aks.network.pod_cidr
      }
    }
  }

  # 생성 뒤에 정해지는 값 중 다른 리소스와 output 이 쓰는 것만 state 에 남긴다
  response_export_values = {
    kubelet_object_id = "properties.identityProfile.kubeletidentity.objectId"
    private_fqdn      = "properties.privateFQDN"
    oidc_issuer_url   = "properties.oidcIssuerProfile.issuerURL"
    version           = "properties.currentKubernetesVersion"
  }

  tags = local.tags

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }
}
