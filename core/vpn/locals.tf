locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vgw-main)
  namespace = "${local.org}-${local.project}"

  # 프로젝트 전체가 쓰는 리소스 그룹 하나 (global 이 만든다). 새 리소스 그룹을 만들지 말고 data 로 조회해서 쓴다
  resource_group_name = "${local.namespace}-rg-main"

  # DR 리전 (서울)
  aws_region = "ap-northeast-2"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "core/vpn"
  }

  # 다른 스택이 만든 것 (이름으로 찾는다)
  infra = {
    azure = {
      vnet_name   = "${local.namespace}-vnet-main"
      subnet_name = "GatewaySubnet"

      # 복제 원본 MySQL. 사설 DNS 영역에 core/azure 가 만든 A 레코드가 있다
      mysql_name     = "${local.namespace}-mysql-main"
      mysql_dns_zone = "${local.org}-${local.project}.private.mysql.database.azure.com"
    }

    aws = {
      vpc_name = "${local.namespace}-vpc-main"

      # Azure 로 가는 경로를 넣을 서브넷. 공용 서브넷은 Azure 와 통신할 일이 없어 뺀다
      subnets = ["private-a", "private-c", "db-a", "db-c"]
    }
  }

  # Azure VPN Gateway
  azure = {
    # BGP 를 쓸 수 있는 가장 작은 등급 (Basic 은 BGP 를 지원하지 않는다)
    sku        = "VpnGw1AZ"
    generation = "Generation1"

    # AWS 쪽 ASN 과 달라야 한다
    bgp_asn = 65000
  }

  # AWS Virtual Private Gateway
  aws = {
    bgp_asn = 64512
  }

  #
  # 터널
  #   AWS VPN 연결 하나에 터널이 2개 있다. 두 터널 모두 Azure 게이트웨이의 첫 번째 인스턴스에 연결한다
  #   inside_cidr: 터널 안에서 BGP 가 쓰는 /30 대역. Azure 가 허용하는 169.254.21.0 ~ 169.254.22.255 에서 고른다
  #     첫 번째 주소는 AWS, 두 번째 주소는 Azure 첫 번째 인스턴스가 쓴다
  #   standby_bgp_ip: Azure 두 번째 인스턴스의 주소. AWS 와 연결하지는 않지만 active-active 에서는 꼭 적어야 한다
  #
  tunnel = {
    "1" = {
      inside_cidr    = "169.254.21.0/30"
      standby_bgp_ip = "169.254.21.6"
    }

    "2" = {
      inside_cidr    = "169.254.22.0/30"
      standby_bgp_ip = "169.254.22.6"
    }
  }

  # AWS 가 터널마다 정해 준 주소와 암호 키
  aws_tunnel = {
    "1" = {
      address    = aws_vpn_connection.this.tunnel1_address
      bgp_ip     = aws_vpn_connection.this.tunnel1_vgw_inside_address
      shared_key = aws_vpn_connection.this.tunnel1_preshared_key
    }

    "2" = {
      address    = aws_vpn_connection.this.tunnel2_address
      bgp_ip     = aws_vpn_connection.this.tunnel2_vgw_inside_address
      shared_key = aws_vpn_connection.this.tunnel2_preshared_key
    }
  }
}
