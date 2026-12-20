locals {
  namespace = var.namespace

  # Azure VNet(172.20.0.0/16) · AKS 내부 대역(172.21, 172.22) · 같은 계정의 다른 VPC 와 겹치지 않는 대역
  # Azure 와 Site-to-Site VPN 으로 연결하므로 두 쪽 대역이 겹치면 안 된다
  vpc = {
    name = "main"

    cidr_block           = "192.168.0.0/16"
    enable_dns_support   = true
    enable_dns_hostnames = true
  }

  # 리전 NAT Gateway: 하나로 모든 가용 영역을 처리한다. 공용 서브넷과 EIP 를 직접 지정하지 않는다
  natgw = {
    name = "main"
  }

  #
  # 서브넷
  #   EKS Auto Mode 가 로드밸런서를 배치할 서브넷을 태그로 찾는다. 인터넷용은 공용, 내부용은 사설 서브넷에 붙인다
  #

  # ALB (장애 시에만 만든다). 공인 IP 는 ALB 가 직접 받으므로 서브넷에서 자동 할당하지 않는다
  public_subnet = [{
    name = "public-a"

    cidr_block              = "192.168.0.0/24"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/elb" = "1"
    }
    }, {
    name = "public-c"

    cidr_block              = "192.168.1.0/24"
    availability_zone       = "ap-northeast-2c"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/elb" = "1"
    }
  }]

  # EKS 노드와 파드. 파드도 VPC IP 를 받으므로 크게 잡는다
  private_subnet = [{
    name = "private-a"

    cidr_block              = "192.168.16.0/20"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/internal-elb" = "1"
    }
    }, {
    name = "private-c"

    cidr_block              = "192.168.32.0/20"
    availability_zone       = "ap-northeast-2c"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/internal-elb" = "1"
    }
  }]

  # RDS. 인터넷으로 나가는 경로가 없다. Azure MySQL 로 가는 VPN 경로만 이후에 추가한다
  db_subnet = [{
    name = "db-a"

    cidr_block              = "192.168.48.0/24"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = false

    tags = {}
    }, {
    name = "db-c"

    cidr_block              = "192.168.49.0/24"
    availability_zone       = "ap-northeast-2c"
    map_public_ip_on_launch = false

    tags = {}
  }]

  # EKS 서비스 대역. VPC 밖의 가상 대역이라 서브넷은 만들지 않지만, VPC · Azure 와 겹치면 안 되므로 네트워크 계층에서 함께 정한다
  kubernetes = {
    service_cidr = "172.23.0.0/16"
  }
}
