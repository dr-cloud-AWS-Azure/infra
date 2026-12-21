#
# AWS 쪽 게이트웨이
#
resource "aws_vpn_gateway" "this" {
  vpc_id          = data.aws_vpc.this.id
  amazon_side_asn = local.aws.bgp_asn

  tags = {
    Name = "${local.namespace}-vgw-main"
  }
}

# Azure 로 가는 경로를 BGP 로 받아 라우팅 테이블에 자동으로 넣는다. 터널이 끊기면 남은 터널로 바뀐다
resource "aws_vpn_gateway_route_propagation" "this" {
  for_each = data.aws_route_table.this

  vpn_gateway_id = aws_vpn_gateway.this.id
  route_table_id = each.value.id
}

# Azure 게이트웨이의 첫 번째 인스턴스
resource "aws_customer_gateway" "this" {
  type       = "ipsec.1"
  ip_address = azurerm_public_ip.this["1"].ip_address
  bgp_asn    = local.azure.bgp_asn

  tags = {
    Name = "${local.namespace}-cgw-azure"
  }
}

# 터널 암호 키는 AWS 가 만들고 state 에 남는다 (state 는 비공개 S3 버킷)
resource "aws_vpn_connection" "this" {
  type                = "ipsec.1"
  vpn_gateway_id      = aws_vpn_gateway.this.id
  customer_gateway_id = aws_customer_gateway.this.id
  static_routes_only  = false

  tunnel1_inside_cidr  = local.tunnel["1"].inside_cidr
  tunnel1_ike_versions = ["ikev2"]

  tunnel2_inside_cidr  = local.tunnel["2"].inside_cidr
  tunnel2_ike_versions = ["ikev2"]

  tags = {
    Name = "${local.namespace}-vpn-azure"
  }
}
