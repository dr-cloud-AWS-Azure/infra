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

output "mysql" {
  value = {
    id        = azurerm_mysql_flexible_server.this.id
    name      = azurerm_mysql_flexible_server.this.name
    fqdn      = azurerm_mysql_flexible_server.this.fqdn
    version   = azurerm_mysql_flexible_server.this.version
    databases = { for k, v in azurerm_mysql_flexible_database.this : k => v.name }
  }
}

output "key_vault" {
  value = {
    id   = azurerm_key_vault.this.id
    name = azurerm_key_vault.this.name
    uri  = azurerm_key_vault.this.vault_uri

    secret = local.key_vault.secret
  }
}

# AWS 에서 VPN 으로 API 서버 · MySQL 에 접근할 때 이 영역들의 이름을 풀 수 있어야 한다
output "private_dns_zone" {
  value = {
    aks = {
      id   = azurerm_private_dns_zone.aks.id
      name = azurerm_private_dns_zone.aks.name
    }

    mysql = {
      id   = azurerm_private_dns_zone.mysql.id
      name = azurerm_private_dns_zone.mysql.name
    }
  }
}

# k8s 레포의 External Secrets 설정에 넣는 값
output "external_secrets" {
  value = {
    client_id       = azurerm_user_assigned_identity.external_secrets.client_id
    tenant_id       = azurerm_user_assigned_identity.external_secrets.tenant_id
    namespace       = local.external_secrets.namespace
    service_account = local.external_secrets.service_account
    key_vault_uri   = azurerm_key_vault.this.vault_uri
    secrets         = local.key_vault.secret.app
  }
}

# k8s 레포의 ALB Controller · Gateway 설정에 넣는 값
output "agc" {
  value = {
    id = azurerm_application_load_balancer.this.id

    frontend = {
      for k, v in azurerm_application_load_balancer_frontend.this : k => {
        name = v.name
        fqdn = v.fully_qualified_domain_name
      }
    }

    alb_controller = {
      client_id       = azurerm_user_assigned_identity.alb_controller.client_id
      namespace       = local.alb_controller.namespace
      service_account = local.alb_controller.service_account
    }
  }
}
