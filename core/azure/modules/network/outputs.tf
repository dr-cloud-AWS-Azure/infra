output "vnet" {
  value = {
    id            = azurerm_virtual_network.this.id
    name          = azurerm_virtual_network.this.name
    address_space = azurerm_virtual_network.this.address_space
  }
}

# 뒤 계층(platform · database · VPN)이 module.network.subnet["aks-system"].id 처럼 이름으로 찾는다
output "subnet" {
  value = {
    (local.subnet.appgw.name) = {
      id               = azurerm_subnet.appgw.id
      address_prefixes = azurerm_subnet.appgw.address_prefixes
    }

    (local.subnet.system.name) = {
      id               = azurerm_subnet.system.id
      address_prefixes = azurerm_subnet.system.address_prefixes
    }

    (local.subnet.user.name) = {
      id               = azurerm_subnet.user.id
      address_prefixes = azurerm_subnet.user.address_prefixes
    }

    (local.subnet.apiserver.name) = {
      id               = azurerm_subnet.apiserver.id
      address_prefixes = azurerm_subnet.apiserver.address_prefixes
    }

    (local.subnet.mysql.name) = {
      id               = azurerm_subnet.mysql.id
      address_prefixes = azurerm_subnet.mysql.address_prefixes
    }

    (local.subnet.gateway.name) = {
      id               = azurerm_subnet.gateway.id
      address_prefixes = azurerm_subnet.gateway.address_prefixes
    }
  }
}

# AKS 를 만드는 platform 계층이 network_profile 에 그대로 넣는다
output "kubernetes" {
  value = local.kubernetes
}
