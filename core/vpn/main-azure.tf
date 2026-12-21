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

# 연결은 azapi 로 만든다
#   azurerm 은 plan 때마다 암호 키를 따로 조회하는데, CI 의 읽기 전용(Reader) ID 로는 이 조회가 실패한다
#   azapi 는 연결 정보만 읽고, 암호 키는 sensitive_body 로 보내서 plan 출력과 비교에 나오지 않는다
resource "azapi_resource" "connection" {
  for_each = local.tunnel

  type      = "Microsoft.Network/connections@2026-03-01"
  name      = "${local.namespace}-cn-aws-${each.key}"
  parent_id = data.azurerm_resource_group.this.id
  location  = data.azurerm_resource_group.this.location

  # API 스키마는 게이트웨이 전체 정보를 요구하지만 실제로는 id 만 넘기면 된다
  schema_validation_enabled = false

  body = {
    properties = {
      connectionType     = "IPsec"
      connectionProtocol = "IKEv2"
      enableBgp          = true

      virtualNetworkGateway1 = {
        id = azurerm_virtual_network_gateway.this.id
      }

      localNetworkGateway2 = {
        id = azurerm_local_network_gateway.this[each.key].id
      }

      # 게이트웨이 인스턴스마다 이 터널에서 쓸 BGP 주소
      gatewayCustomBgpIpAddresses = [{
        ipConfigurationId  = "${azurerm_virtual_network_gateway.this.id}/ipConfigurations/instance-1"
        customBgpIpAddress = cidrhost(each.value.inside_cidr, 2)
        }, {
        ipConfigurationId  = "${azurerm_virtual_network_gateway.this.id}/ipConfigurations/instance-2"
        customBgpIpAddress = each.value.standby_bgp_ip
      }]
    }
  }

  sensitive_body = {
    properties = {
      sharedKey = local.aws_tunnel[each.key].shared_key
    }
  }

  tags = local.tags
}

# 처음에 azurerm 으로 만든 연결을 그대로 넘겨받는다 (다시 만들지 않는다)
moved {
  from = azurerm_virtual_network_gateway_connection.this["1"]
  to   = azapi_resource.connection["1"]
}

moved {
  from = azurerm_virtual_network_gateway_connection.this["2"]
  to   = azapi_resource.connection["2"]
}
