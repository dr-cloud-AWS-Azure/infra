locals {
  namespace = var.namespace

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
