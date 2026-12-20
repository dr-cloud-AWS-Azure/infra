locals {
  namespace = var.namespace

  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  aks = {
    name = "main"

    identity_id = var.aks_identity_id
    subnet_ids  = var.aks_subnet_ids
    network     = var.aks_network

    # 비공개 클러스터: API 서버에 공인 IP 가 없고, 공용 DNS 에도 이름을 올리지 않는다
    private_cluster = {
      public_fqdn_enabled = false
    }

    acr_id                     = var.aks_acr_id
    access_admin_principal_ids = var.aks_access_admin_principal_ids
  }

  # API 서버 이름을 푸는 사설 DNS 영역. API 서버 VNet 통합은 private.<리전>.azmk8s.io 형식만 받는다
  # AKS 가 만드는 기본 영역은 잠긴 노드 리소스 그룹 안에 있어 다른 네트워크에 연결할 수 없으므로 직접 만든다
  private_dns_zone = {
    name = "private.${local.location}.azmk8s.io"
  }
}
