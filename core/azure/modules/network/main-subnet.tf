#
# appgw (Application Gateway for Containers 위임)
#
resource "azurerm_subnet" "appgw" {
  name                 = "${local.namespace}-snet-${local.subnet.appgw.name}"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.appgw.address_prefixes

  delegation {
    name = local.subnet.appgw.delegation.name

    service_delegation {
      name    = local.subnet.appgw.delegation.service
      actions = local.subnet.appgw.delegation.actions
    }
  }
}

#
# aks system node
#
resource "azurerm_subnet" "system" {
  name                 = "${local.namespace}-snet-${local.subnet.system.name}"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.system.address_prefixes

  # AKS Automatic 이 클러스터를 만들 때 이 서브넷에 위임을 직접 추가한다. 다음 apply 가 지우지 않게 무시한다
  lifecycle {
    ignore_changes = [delegation]
  }
}

#
# aks user node
#
resource "azurerm_subnet" "user" {
  name                 = "${local.namespace}-snet-${local.subnet.user.name}"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.user.address_prefixes
}

#
# aks api server (AKS 위임)
#
resource "azurerm_subnet" "apiserver" {
  name                 = "${local.namespace}-snet-${local.subnet.apiserver.name}"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.apiserver.address_prefixes

  delegation {
    name = local.subnet.apiserver.delegation.name

    service_delegation {
      name    = local.subnet.apiserver.delegation.service
      actions = local.subnet.apiserver.delegation.actions
    }
  }
}

#
# mysql flexible server (MySQL 위임)
#
resource "azurerm_subnet" "mysql" {
  name                 = "${local.namespace}-snet-${local.subnet.mysql.name}"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.mysql.address_prefixes

  delegation {
    name = local.subnet.mysql.delegation.name

    service_delegation {
      name    = local.subnet.mysql.delegation.service
      actions = local.subnet.mysql.delegation.actions
    }
  }
}

#
# vpn gateway
#   GatewaySubnet 에는 NSG 를 붙이지 않는다 (VPN Gateway 가 동작하지 않을 수 있다)
#
resource "azurerm_subnet" "gateway" {
  name                 = local.subnet.gateway.name
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name

  address_prefixes = local.subnet.gateway.address_prefixes
}
