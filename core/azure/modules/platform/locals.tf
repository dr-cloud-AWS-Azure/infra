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

  mysql = {
    name = "main"

    # RDS 와 같은 메이저 버전을 쓴다. 8.0 은 RDS 표준 지원이 2026-07 에 끝났다
    version  = "8.4"
    sku_name = "B_Standard_B2s" # 2 vCore · 4GB. 고가용성(HA)을 쓰려면 GP_ 등급으로 올려야 한다

    subnet_id = var.mysql_subnet_id
    vnet_id   = var.mysql_vnet_id

    storage = {
      size_gb = 20
    }

    backup_retention_days = 7

    admin = {
      login = "failoveradmin"

      # 비밀번호를 바꿀 때 1 올린다. MySQL 과 Key Vault 에 같은 새 비밀번호가 들어간다
      # 둘 중 하나만 성공하고 apply 가 실패했을 때도 1 올려서 다시 맞춘다
      password_version = 1
    }

    configurations = {
      # 기본값 0 은 쓰고 난 binlog 를 바로 지운다. VPN 이나 RDS 가 멈춰도 이어서 복제할 수 있게 3일 보관한다
      binlog_expire_logs_seconds = "259200"
    }

    # 서버 하나를 prod · dev 가 같이 쓰고 데이터베이스로 나눈다
    databases = {
      prod = "petclinic"
      dev  = "petclinic_dev"
    }
  }

  key_vault = {
    name      = "main"
    tenant_id = var.key_vault_tenant_id

    secret = {
      mysql_admin = "mysql-admin"
    }
  }

  private_dns_zone = {
    # API 서버 이름을 푸는 영역. API 서버 VNet 통합은 private.<리전>.azmk8s.io 형식만 받는다
    # AKS 가 만드는 기본 영역은 잠긴 노드 리소스 그룹 안에 있어 다른 네트워크에 연결할 수 없으므로 직접 만든다
    aks = {
      name = "private.${local.location}.azmk8s.io"
    }

    # VNet 통합 MySQL 의 이름을 푸는 영역. 이름이 mysql.database.azure.com 으로 끝나야 한다
    mysql = {
      name = "${local.namespace}.private.mysql.database.azure.com"
    }
  }
}
