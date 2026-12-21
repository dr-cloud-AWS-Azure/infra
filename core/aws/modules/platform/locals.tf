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

  iamrole = {
    eks_cluster = {
      name = "eks-cluster"

      assume_role_policy = data.aws_iam_policy_document.eks_cluster_assume_role.json
      policy_arns        = { for k, p in data.aws_iam_policy.eks_cluster : k => p.arn }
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
    }
  }
}
