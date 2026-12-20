#
# 사설 DNS 영역 (VNet 안에서 MySQL 이름을 사설 IP 로 푼다)
#
resource "azurerm_private_dns_zone" "mysql" {
  name                = local.private_dns_zone.mysql.name
  resource_group_name = local.resource_group_name

  tags = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "mysql" {
  name                = "${local.namespace}-vnetlink-mysql"
  private_dns_zone_id = azurerm_private_dns_zone.mysql.id
  virtual_network_id  = local.mysql.vnet_id

  tags = local.tags
}

#
# 관리자 비밀번호 (실행할 때만 만들어지고 state 에 남지 않는다)
#
ephemeral "random_password" "mysql_admin" {
  length  = 32
  special = false # 접속 문자열에 넣을 때 이스케이프가 필요 없게 한다

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

#
# MySQL Flexible Server (VNet 통합, 공용 액세스 없음)
#   AWS RDS 가 이 서버의 binlog 를 VPN 사설 경로로 복제한다
#   Entra ID 인증을 켜면 외부 복제(Data-out)를 쓸 수 없으므로 MySQL 계정만 쓴다
#   Azure 는 lower_case_table_names 기본값이 1 이다. RDS 파라미터 그룹도 1 로 맞춘다 (생성 후에는 못 바꾼다)
#
resource "azurerm_mysql_flexible_server" "this" {
  name                = "${local.namespace}-mysql-${local.mysql.name}"
  resource_group_name = local.resource_group_name
  location            = local.location

  version  = local.mysql.version
  sku_name = local.mysql.sku_name

  administrator_login               = local.mysql.admin.login
  administrator_password_wo         = ephemeral.random_password.mysql_admin.result
  administrator_password_wo_version = local.mysql.admin.password_version

  delegated_subnet_id = local.mysql.subnet_id
  private_dns_zone_id = azurerm_private_dns_zone.mysql.id

  backup_retention_days = local.mysql.backup_retention_days

  storage {
    size_gb           = local.mysql.storage.size_gb
    auto_grow_enabled = true
  }

  tags = local.tags

  # 가용 영역은 Azure 가 고른다. 나중에 바뀌어도 다음 apply 가 되돌리지 않게 한다
  lifecycle {
    ignore_changes = [zone]

    # 데이터가 있는 서버를 실수로 지우거나 다시 만들지 않게 한다
    prevent_destroy = true
  }

  # 영역이 VNet 에 연결된 뒤에 서버를 만들어야 한다
  depends_on = [azurerm_private_dns_zone_virtual_network_link.mysql]
}

resource "azurerm_mysql_flexible_server_configuration" "this" {
  for_each = local.mysql.configurations

  name                = each.key
  resource_group_name = local.resource_group_name
  server_name         = azurerm_mysql_flexible_server.this.name
  value               = each.value
}

resource "azurerm_mysql_flexible_database" "this" {
  for_each = local.mysql.databases

  name                = each.value
  resource_group_name = local.resource_group_name
  server_name         = azurerm_mysql_flexible_server.this.name
  charset             = "utf8mb4"
  collation           = "utf8mb4_0900_ai_ci"

  # 목록에서 이름을 빼거나 바꿔도 데이터가 지워지지 않게 한다
  lifecycle {
    prevent_destroy = true
  }
}
