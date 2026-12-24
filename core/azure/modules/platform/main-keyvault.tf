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

#
# External Secrets 가 비밀을 읽는다 (읽기만, 쓰기 · 삭제는 없음)
#
resource "azurerm_key_vault_access_policy" "external_secrets" {
  key_vault_id = azurerm_key_vault.this.id
  tenant_id    = local.key_vault.tenant_id
  object_id    = azurerm_user_assigned_identity.external_secrets.principal_id

  secret_permissions = ["Get", "List"]
}

#
# 앱 접속 정보 (데이터베이스마다)
#   mysql-admin 과 같은 방식: 관리 API 로 쓰기만 하고, 비밀번호는 state 와 plan 에 남지 않는다
#
ephemeral "random_password" "app" {
  for_each = local.mysql.databases

  length  = 32
  special = false # 접속 문자열에 넣을 때 이스케이프가 필요 없게 한다

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "azapi_resource_action" "app" {
  for_each = local.mysql.databases

  type        = "Microsoft.KeyVault/vaults/secrets@2023-07-01"
  resource_id = "${azurerm_key_vault.this.id}/secrets/${local.key_vault.secret.app[each.key]}"
  method      = "PUT"

  body = {
    properties = {
      contentType = "application/json"
    }
  }

  sensitive_body = {
    properties = {
      value = jsonencode({
        host     = azurerm_mysql_flexible_server.this.fqdn
        port     = 3306
        database = each.value
        username = each.value
        password = ephemeral.random_password.app[each.key].result
      })
    }
  }

  sensitive_body_version = {
    "properties.value" = tostring(local.mysql.app.password_version)
  }
}

#
# 비밀번호 사본 (AWS Secrets Manager)
#   Key Vault 에 넣는 값과 같은 JSON 을 같은 apply 에서 쓴다. write-only 라 state 와 plan 에 남지 않는다
#
resource "aws_secretsmanager_secret" "mysql_admin_copy" {
  name        = "${local.secret_copy.prefix}${local.key_vault.secret.mysql_admin}"
  description = "Copy of Azure MySQL admin (Key Vault ${local.key_vault.secret.mysql_admin}). Read by DB ops CodeBuild"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "mysql_admin_copy" {
  secret_id = aws_secretsmanager_secret.mysql_admin_copy.id

  secret_string_wo = jsonencode({
    host     = azurerm_mysql_flexible_server.this.fqdn
    port     = 3306
    username = local.mysql.admin.login
    password = ephemeral.random_password.mysql_admin.result
  })
  secret_string_wo_version = local.mysql.admin.password_version
}

resource "aws_secretsmanager_secret" "app_copy" {
  for_each = local.mysql.databases

  name        = "${local.secret_copy.prefix}${local.key_vault.secret.app[each.key]}"
  description = "Copy of Azure MySQL app account (Key Vault ${local.key_vault.secret.app[each.key]}). Read by DB ops CodeBuild"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "app_copy" {
  for_each = local.mysql.databases

  secret_id = aws_secretsmanager_secret.app_copy[each.key].id

  secret_string_wo = jsonencode({
    host     = azurerm_mysql_flexible_server.this.fqdn
    port     = 3306
    database = each.value
    username = each.value
    password = ephemeral.random_password.app[each.key].result
  })
  secret_string_wo_version = local.mysql.app.password_version
}

#
# Grafana 관리자 (Key Vault 와 Secrets Manager 에 같은 값)
#   앱 접속 정보와 같은 방식: 쓰기만 하고, 비밀번호는 state 와 plan 에 남지 않는다
#
ephemeral "random_password" "grafana_admin" {
  length  = 32
  special = false

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "azapi_resource_action" "grafana_admin" {
  type        = "Microsoft.KeyVault/vaults/secrets@2023-07-01"
  resource_id = "${azurerm_key_vault.this.id}/secrets/${local.key_vault.secret.grafana_admin}"
  method      = "PUT"

  body = {
    properties = {
      contentType = "application/json"
    }
  }

  sensitive_body = {
    properties = {
      value = jsonencode({
        username = local.grafana_admin.username
        password = ephemeral.random_password.grafana_admin.result
      })
    }
  }

  sensitive_body_version = {
    "properties.value" = tostring(local.grafana_admin.password_version)
  }
}

resource "aws_secretsmanager_secret" "grafana_admin" {
  name        = local.grafana_admin.aws_secret_name
  description = "Grafana admin (same value as Key Vault ${local.key_vault.secret.grafana_admin}). Read by External Secrets"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "grafana_admin" {
  secret_id = aws_secretsmanager_secret.grafana_admin.id

  secret_string_wo = jsonencode({
    username = local.grafana_admin.username
    password = ephemeral.random_password.grafana_admin.result
  })
  secret_string_wo_version = local.grafana_admin.password_version
}
