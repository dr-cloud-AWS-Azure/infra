#
# Azure 쪽 게이트웨이
#   만드는 데 30분 이상 걸릴 수 있다
#
resource "azurerm_public_ip" "this" {
  for_each = toset(["1", "2"])

  name                = "${local.namespace}-pip-vpn-${each.key}"
  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location

  sku               = "Standard"
  allocation_method = "Static"
  zones             = ["1", "2", "3"]

  tags = local.tags
}

resource "azurerm_virtual_network_gateway" "this" {
  name                = "${local.namespace}-vpngw-main"
  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location

  type       = "Vpn"
  vpn_type   = "RouteBased"
  sku        = local.azure.sku
  generation = local.azure.generation

  # AWS 터널 2개와 각각 BGP 를 맺으려면 active-active 여야 한다 (active-passive 는 169.254 주소를 하나만 쓸 수 있다)
  active_active = true
  bgp_enabled   = true

  ip_configuration {
    name                 = "instance-1"
    subnet_id            = data.azurerm_subnet.gateway.id
    public_ip_address_id = azurerm_public_ip.this["1"].id
  }

  ip_configuration {
    name                 = "instance-2"
    subnet_id            = data.azurerm_subnet.gateway.id
    public_ip_address_id = azurerm_public_ip.this["2"].id
  }

  bgp_settings {
    asn = local.azure.bgp_asn

    peering_addresses {
      ip_configuration_name = "instance-1"
      apipa_addresses       = [for t in local.tunnel : cidrhost(t.inside_cidr, 2)]
    }

    peering_addresses {
      ip_configuration_name = "instance-2"
      apipa_addresses       = [for t in local.tunnel : t.standby_bgp_ip]
    }
  }

  tags = local.tags
}

#
# 터널마다 하나씩: AWS 쪽 주소(local network gateway)와 연결
#
resource "azurerm_local_network_gateway" "this" {
  for_each = local.tunnel

  name                = "${local.namespace}-lgw-aws-${each.key}"
  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location

  gateway_address = local.aws_tunnel[each.key].address

  # AWS 대역은 BGP 로 받으므로 address_space 를 적지 않는다
  bgp_settings {
    asn                 = local.aws.bgp_asn
    bgp_peering_address = local.aws_tunnel[each.key].bgp_ip
  }

  tags = local.tags
}

resource "azurerm_virtual_network_gateway_connection" "this" {
  for_each = local.tunnel

  name                = "${local.namespace}-cn-aws-${each.key}"
  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location

  type                       = "IPsec"
  connection_protocol        = "IKEv2"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.this.id
  local_network_gateway_id   = azurerm_local_network_gateway.this[each.key].id
  shared_key                 = local.aws_tunnel[each.key].shared_key

  bgp_enabled = true

  custom_bgp_addresses {
    primary   = cidrhost(each.value.inside_cidr, 2)
    secondary = each.value.standby_bgp_ip
  }

  tags = local.tags
}
