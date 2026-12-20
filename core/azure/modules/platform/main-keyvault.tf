#
# DB 접속 정보를 두는 Key Vault
#   CI 는 사람 · 파드에 Key Vault 역할(RBAC)을 할당할 수 없어, vault 안에서 권한을 정하는 액세스 정책 방식을 쓴다
#
resource "azurerm_key_vault" "this" {
  name                = "${local.namespace}-kv-${local.key_vault.name}"
  resource_group_name = local.resource_group_name
  location            = local.location
  tenant_id           = local.key_vault.tenant_id

  sku_name                   = "standard"
  rbac_authorization_enabled = false
  soft_delete_retention_days = 7

  tags = local.tags

  # 접속 정보가 든 vault 를 실수로 지우지 않게 한다
  lifecycle {
    prevent_destroy = true
  }
}

#
# MySQL 관리자 접속 정보
#   Azure 관리 API 로 쓰기만 한다. CI 에 비밀 값을 읽는 권한을 주지 않아도 된다
#   관리 API 는 비밀 삭제를 지원하지 않아 azapi_resource 대신 action 을 쓴다 (vault 를 지우면 함께 지워진다)
#
resource "azapi_resource_action" "mysql_admin" {
  type        = "Microsoft.KeyVault/vaults/secrets@2023-07-01"
  resource_id = "${azurerm_key_vault.this.id}/secrets/${local.key_vault.secret.mysql_admin}"
  method      = "PUT"

  body = {
    properties = {
      contentType = "application/json"
    }
  }

  # state 와 plan 에 남지 않는다
  sensitive_body = {
    properties = {
      value = jsonencode({
        host     = azurerm_mysql_flexible_server.this.fqdn
        port     = 3306
        username = local.mysql.admin.login
        password = ephemeral.random_password.mysql_admin.result
      })
    }
  }

  sensitive_body_version = {
    "properties.value" = tostring(local.mysql.admin.password_version)
  }
}
