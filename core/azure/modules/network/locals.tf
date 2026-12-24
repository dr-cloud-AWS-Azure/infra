locals {
  namespace = var.namespace

  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  # 같은 구독의 다른 프로젝트(10.0.0.0/16)와 AWS DR VPC(192.168.0.0/16)와 겹치지 않는 대역
  # AWS 와 Site-to-Site VPN 으로 연결하므로 두 쪽 대역이 겹치면 안 된다
  vnet = {
    name = "main"

    address_space = ["172.20.0.0/16"]
  }

  #
  # 서브넷
  #   이름은 ${namespace}-snet-<name>. VPN Gateway 서브넷만 Azure 가 정한 이름(GatewaySubnet)을 그대로 쓴다
  #
  subnet = {
    # Application Gateway for Containers (AKS 앞단 L7 로드밸런서). AGC 에 위임해야 하고 최소 /24 다
    #   이름은 처음 만든 그대로 둔다 (바꾸면 서브넷을 다시 만든다)
    appgw = {
      name = "appgw"

      address_prefixes = ["172.20.0.0/24"]

      delegation = {
        name    = "agc"
        service = "Microsoft.ServiceNetworking/trafficControllers"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }

    # AKS 시스템 노드 (CoreDNS · metrics-server 같은 시스템 파드)
    system = {
      name = "aks-system"

      address_prefixes = ["172.20.1.0/24"]
    }

    # AKS 사용자 노드 (petclinic 같은 앱 파드). 파드 IP 는 CNI Overlay 대역(172.22.0.0/16)에서 받으므로 노드 수만큼만 있으면 된다
    user = {
      name = "aks-user"

      address_prefixes = ["172.20.2.0/24"]
    }

    # AKS API 서버 VNet 통합. AKS 에 위임해야 하고 최소 /28 이다
    apiserver = {
      name = "aks-apiserver"

      address_prefixes = ["172.20.3.0/28"]

      delegation = {
        name    = "aks-apiserver"
        service = "Microsoft.ContainerService/managedClusters"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }

    # MySQL Flexible Server (VNet 통합, 공용 액세스 없음). MySQL 에 위임한 서브넷에는 다른 리소스를 둘 수 없다
    mysql = {
      name = "mysql"

      address_prefixes = ["172.20.4.0/24"]

      delegation = {
        name    = "mysql"
        service = "Microsoft.DBforMySQL/flexibleServers"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }

    # VPN Gateway (AWS Site-to-Site VPN, DB 복제 사설 경로). 이름이 반드시 GatewaySubnet 이어야 하고 /27 이상을 권장한다
    gateway = {
      name = "GatewaySubnet"

      address_prefixes = ["172.20.5.0/27"]
    }
  }

  # AKS 내부 대역. VNet 밖의 가상 대역이라 서브넷은 만들지 않지만, VNet · AWS VPC 와 겹치면 안 되므로 네트워크 계층에서 함께 정한다
  kubernetes = {
    service_cidr   = "172.21.0.0/24"
    dns_service_ip = "172.21.0.10"
    pod_cidr       = "172.22.0.0/16"
  }
}
