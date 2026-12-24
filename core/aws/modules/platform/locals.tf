locals {
  namespace = var.namespace

  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  eks = {
    name = "main"

    # AKS(1.36)와 같은 마이너 버전. 앱 매니페스트를 두 클러스터에 그대로 쓴다
    version = "1.36"

    subnet_ids   = var.eks_subnet_ids
    service_cidr = var.eks_service_cidr

    # 비공개 클러스터: API 서버는 VPC 안에서만 접속할 수 있다
    #   GitHub Actions 는 클러스터에 직접 접속하지 않고, VPC 안의 CodeBuild(helm 실행기)를 거친다
    endpoint_public_access  = false
    endpoint_private_access = true

    # 표준 지원이 끝난 버전을 계속 사용할 때 부과되는 연장 지원 요금을 피한다
    upgrade_support_type = "STANDARD"

    compute_config = {
      node_pools = ["general-purpose", "system"]
    }

    # Gateway API CRD 를 EKS 가 설치 · 관리한다(Managed). 장애 때 Gateway(ALB)를 만들려면 필요하다
    gateway_api_crds_managed = true

    access_config = {
      authentication_mode = "API"

      # 클러스터를 만든 주체(CI apply 역할)에게 자동으로 관리자 권한을 주지 않는다. 아래 목록으로만 준다
      bootstrap_cluster_creator_admin_permissions = false
    }

    access = merge(var.eks_access, {
      # helm 실행기 (CodeBuild)
      "role/${local.namespace}-iamrole-${local.iamrole.helm.name}" = "AmazonEKSClusterAdminPolicy"
    })
  }

  #
  # helm 실행기
  #   비공개 EKS 에 helm 을 실행하는 CodeBuild 프로젝트. AKS 의 az aks command invoke 와 같은 역할이다
  #   bootstrap-argocd/aws 가 빌드를 시작하며 실행할 helm 명령과 values 를 넘긴다 (평소에는 비용이 없다)
  #
  helm = {
    name = "eks-helm"

    vpc_id     = var.eks_vpc_id
    subnet_ids = var.eks_subnet_ids

    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    compute_type = "BUILD_GENERAL1_SMALL"
    timeout      = 30 # 분
  }

  #
  # 앱 접속 정보 (Secrets Manager)
  #   RDS 에는 복제로 prod 데이터베이스만 들어오므로 prod 만 만든다
  #   계정은 복제되지 않는다. RDS 안의 앱 계정은 DB 작업(복제 연결)에서 이 비밀번호로 만든다
  #   Azure 와 비밀번호가 다르다 (core/aws 는 Azure 장애 때도 혼자 돌아야 해서 Azure 를 읽지 않는다)
  #
  app_secret = {
    prod = {
      name     = "${local.namespace}/k8s/petclinic-db-prod"
      database = "petclinic"
      username = "petclinic"
    }
  }

  # 비밀번호를 바꿀 때 1 올리고, RDS 계정 비밀번호도 같이 바꾼다
  # 2: 점검 로그에 값이 찍혀 새로 만들었다 (RDS 계정을 만들기 전)
  app_password_version = 2

  #
  # DB 작업 실행기 (CodeBuild, bootstrap-DB)
  #   VPC 사설 서브넷에서 돌아 RDS 와 Azure MySQL(VPN) 둘 다 닿는다
  #   이미지는 MySQL 공식 이미지(mysql, mysqldump 포함). 비밀번호는 Secrets Manager 에서 환경 변수로 받는다
  #
  db_ops = {
    name = "db-ops"

    vpc_id     = var.eks_vpc_id
    subnet_ids = var.eks_subnet_ids

    image        = "public.ecr.aws/docker/library/mysql:8.4"
    compute_type = "BUILD_GENERAL1_SMALL"
    timeout      = 60 # 분

    # 읽을 수 있는 비밀: 작업용(ops) · 앱용(k8s) · RDS 관리자
    secret_prefixes = ["${local.namespace}/ops/", "${local.namespace}/k8s/"]
  }

  #
  # 점프 서버 (Grafana 화면 접속, SSM 포트 포워딩만)
  #   가장 작은 ARM 인스턴스. AMI 는 SSM 공개 파라미터의 최신 Amazon Linux 2023 (SSM 에이전트 포함)
  #
  jump = {
    name = "jump"

    vpc_id    = var.eks_vpc_id
    subnet_id = var.eks_subnet_ids[0]

    instance_type = "t4g.nano"
    volume_size   = 8 # GB
    ami_parameter = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"

    # 점프 서버가 나갈 수 있는 Grafana 대역 · 포트
    grafana_targets = {
      eks-http   = { cidr = var.jump_target_cidrs["eks"], port = 80 }
      eks-3000   = { cidr = var.jump_target_cidrs["eks"], port = 3000 }
      azure-http = { cidr = var.jump_target_cidrs["azure"], port = 80 }
      azure-3000 = { cidr = var.jump_target_cidrs["azure"], port = 3000 }
    }
  }

  #
  # 복제 계정 비밀번호 (Azure MySQL 에 이 비밀번호로 repl 계정을 만들고 RDS 가 이 계정으로 붙는다)
  #   비밀번호를 바꿀 때 1 올리고, bootstrap-DB 스크립트를 다시 돌려 양쪽에 반영한다
  #
  repl_secret = {
    name             = "${local.namespace}/ops/mysql-repl"
    username         = "repl"
    password_version = 1
  }

  #
  # RDS 복제 감시 계정 (mysqld_exporter, k8s 레포 관측성)
  #   RDS 는 read_only 이고 복제 필터가 계정 문장을 넘기지 않아, bootstrap-DB 의 exporter 모드가 RDS 에 직접 만든다
  #   비밀은 ${namespace}/k8s/ 아래라 External Secrets 가 읽는다. 비밀번호를 바꿀 때 1 올리고 exporter 모드를 다시 돌린다
  #
  dr = {
    # 지금 쓰기 DB 가 어느 쪽인지. bootstrap-DB 의 promote 가 aws-primary, cutover 가 azure-primary 로 바꾼다
    #   Terraform 은 처음 한 번만 만들고 값은 건드리지 않는다 (ignore_changes). plan 은 실제 값을 읽는다
    state = aws_ssm_parameter.dr_state.insecure_value
  }

  exporter_secret = {
    name             = "${local.namespace}/k8s/mysql-exporter-rds"
    username         = "exporter"
    password_version = 1
  }

  #
  # External Secrets (k8s 레포 addon)
  #   EKS Pod Identity: 이 서비스 계정의 파드가 아래 역할을 받아 Secrets Manager 를 읽는다
  #   읽을 수 있는 비밀은 ${namespace}/k8s/ 아래뿐이다
  #
  external_secrets = {
    name = "external-secrets"

    namespace       = "external-secrets"
    service_account = "external-secrets"
    secret_prefix   = "${local.namespace}/k8s/"
  }

  iamrole = {
    eks_cluster = {
      name = "eks-cluster"

      assume_role_policy = data.aws_iam_policy_document.eks_cluster_assume_role.json
      policy_arns        = { for k, p in data.aws_iam_policy.eks_cluster : k => p.arn }
    }

    external_secrets = {
      name = "external-secrets"

      assume_role_policy = data.aws_iam_policy_document.external_secrets_assume_role.json
    }

    db_ops = {
      name = "db-ops"

      assume_role_policy = data.aws_iam_policy_document.codebuild_assume_role.json
    }

    helm = {
      name = "eks-helm"

      assume_role_policy = data.aws_iam_policy_document.helm_assume_role.json
    }

    eks_node = {
      name = "eks-node"

      assume_role_policy = data.aws_iam_policy_document.eks_node_assume_role.json
      policy_arns        = { for k, p in data.aws_iam_policy.eks_node : k => p.arn }
    }
  }

  rds = {
    name = "main"

    # 복제본은 원본(Azure MySQL 8.4.11)과 같은 메이저 버전이고 마이너 버전이 낮지 않아야 한다
    engine         = "mysql"
    engine_version = "8.4.13"
    family         = "mysql8.4"
    port           = 3306

    # Pilot Light: 평상시에는 복제만 받으므로 작게 둔다. 장애 전환 때 키운다
    instance_class    = "db.t4g.small"
    multi_az          = false
    availability_zone = "ap-northeast-2a"

    storage = {
      type                  = "gp3"
      allocated_storage     = 20
      max_allocated_storage = 100 # 원본처럼 모자라면 자동으로 늘린다
    }

    admin = {
      login = "failoveradmin"
    }

    # 자동 백업을 켜야 binlog 가 남는다. 복귀(Failback) 때 RDS 를 원본으로 Azure 에 되돌려 복제하려면 필요하다
    backup_retention_period = 7

    vpc_id                  = var.rds_vpc_id
    subnet_ids              = var.rds_subnet_ids
    client_cidrs            = var.rds_client_cidrs
    replication_source_cidr = var.rds_replication_source_cidr

    parameters = {
      # Azure MySQL 기본값과 같게 맞춘다. 서버를 만든 뒤에는 바꿀 수 없다
      lower_case_table_names = {
        value        = "1"
        apply_method = "pending-reboot"
      }

      # 앱 데이터베이스만 복제한다 (core/azure 의 MySQL 데이터베이스와 같게 유지한다)
      #   Azure 가 mysql 데이터베이스에 두는 내부용 테이블은 RDS 에 없어 복제하면 오류가 난다
      #   RDS 는 mysql 데이터베이스를 제외하는 필터를 받지 않으므로, 복제할 것을 지정하는 방식을 쓴다
      replicate-wild-do-table = {
        value        = "petclinic.%,petclinic_dev.%"
        apply_method = "immediate"
      }

      # 평상시 RDS 는 복제본이라 복제 스레드만 쓰게 한다 (앱 · 관리자 계정이 실수로 써서 원본과 달라지는 것을 막는다)
      #   복제 스레드는 read_only 의 영향을 받지 않는다
      #   DR 중(쓰기 DB 가 RDS)에는 0 이다. DR 상태(SSM)를 따라가므로 DR 중에 apply 해도 쓰기를 막지 않는다
      read_only = {
        value        = local.dr.state == "aws-primary" ? "0" : "1"
        apply_method = "immediate"
      }
    }
  }
}
