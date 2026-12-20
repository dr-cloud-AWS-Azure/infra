output "aks" {
  value = {
    id           = azapi_resource.aks.id
    name         = azapi_resource.aks.name
    version      = azapi_resource.aks.output.version
    private_fqdn = azapi_resource.aks.output.private_fqdn

    # Key Vault 같은 Azure 리소스에 Pod 가 관리 ID 로 접근할 때(Workload Identity) 쓴다
    oidc_issuer_url = azapi_resource.aks.output.oidc_issuer_url
  }
}

# AWS 에서 VPN 으로 API 서버에 접근할 때 이 영역의 이름을 풀 수 있어야 한다
output "private_dns_zone" {
  value = {
    id   = azurerm_private_dns_zone.aks.id
    name = azurerm_private_dns_zone.aks.name
  }
}
