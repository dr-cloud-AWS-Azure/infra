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
      # 2: AWS Secrets Manager 사본을 같이 쓰려고 새로 만들었다
      password_version = 2
    }

    configurations = {
      # 기본값 0 은 쓰고 난 binlog 를 바로 지운다. VPN 이나 RDS 가 멈춰도 이어서 복제할 수 있게 보관한다
      # 5일 보관한다. DB 를 5일 넘게 멈춰 두면 복제를 처음부터 다시 걸어야 할 수 있다 (power/README.md)
      binlog_expire_logs_seconds = "432000"
    }

    # 서버 하나를 prod · dev 가 같이 쓰고 데이터베이스로 나눈다
    databases = {
      prod = "petclinic"
      dev  = "petclinic_dev"
    }

    # 앱 계정 (데이터베이스마다 하나, 이름은 데이터베이스와 같다)
    #   Key Vault 에 접속 정보만 만든다. MySQL 안의 계정은 DB 작업(복제 연결)에서 이 비밀번호로 만든다
    #   비밀번호를 바꿀 때 1 올리고, MySQL 계정 비밀번호도 같이 바꾼다
    app = {
      password_version = 2
    }
  }

  key_vault = {
    name      = "main"
    tenant_id = var.key_vault_tenant_id

    secret = {
      mysql_admin = "mysql-admin"

      # 앱 접속 정보 (External Secrets 가 읽어 k8s Secret 으로 만든다)
      app = { for env, db in local.mysql.databases : env => "petclinic-db-${env}" }

      # Grafana 관리자 (k8s 레포 관측성. External Secrets 가 읽는다)
      grafana_admin = "grafana-admin"
    }
  }

  #
  # Grafana 관리자 계정 (k8s 레포 관측성)
  #   AKS 는 Key Vault, EKS 는 Secrets Manager 에서 같은 값을 읽는다
  #   비밀번호를 바꿀 때 password_version 을 1 올린다
  #
  grafana_admin = {
    username         = "admin"
    password_version = 1

    aws_secret_name = "${local.namespace}/k8s/grafana-admin"
  }

  #
  # 비밀번호 사본 (AWS Secrets Manager)
  #   AWS VPC 안의 DB 작업 CodeBuild(bootstrap-DB)가 Azure MySQL 계정을 만들 때 읽는다. Failback 때도 쓴다
  #   Key Vault 와 같은 비밀번호를 같은 apply 에서 쓴다. 비밀번호를 바꿀 때만 쓰이므로 사본만 고칠 수는 없다
  #
  secret_copy = {
    prefix = "${local.namespace}/ops/azure-"
  }

  #
  # External Secrets (k8s 레포 addon)
  #   AKS 워크로드 ID: 이 서비스 계정의 토큰으로 관리 ID 에 로그인해 Key Vault 를 읽는다
  #   k8s 레포의 서비스 계정에 azure.workload.identity/client-id 로 이 관리 ID 의 client_id 를 넣는다
  #
  external_secrets = {
    name = "external-secrets"

    namespace       = "external-secrets"
    service_account = "external-secrets"
    oidc_issuer_url = azapi_resource.aks.output.oidc_issuer_url
  }

  #
  # Application Gateway for Containers (AKS 앞단 L7 로드밸런서, prod 외부 입구)
  #   AGC · Frontend · 서브넷 연결은 Terraform 이 만들고(BYO), k8s 레포의 ALB Controller(Argo CD addon)가
  #   Gateway · HTTPRoute 를 보고 AGC 설정을 바꾼다. dev 는 외부에 내지 않아 Frontend 는 prod 하나다
  #
  agc = {
    name = "main"

    subnet_id = var.agc_subnet_id

    frontend = {
      prod = { name = "prod" }
    }
  }

  #
  # ALB Controller (k8s 레포 addon)
  #   AKS 워크로드 ID: 이 서비스 계정의 토큰으로 관리 ID 에 로그인해 AGC 를 설정한다
  #   k8s 레포의 차트 값 albController.podIdentity.clientID 에 이 관리 ID 의 client_id 를 넣는다
  #
  alb_controller = {
    name = "alb-controller"

    namespace       = "azure-alb-system"
    service_account = "alb-controller-sa"
    oidc_issuer_url = azapi_resource.aks.output.oidc_issuer_url

    # AKS 가 노드 · 로드밸런서를 두는 노드 리소스 그룹 (컨트롤러가 읽기만 한다)
    node_resource_group_name = "MC_${local.resource_group_name}_${azapi_resource.aks.name}_${local.location}"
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
