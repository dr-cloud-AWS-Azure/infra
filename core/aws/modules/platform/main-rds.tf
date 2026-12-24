#
# 서브넷 그룹 (인터넷 경로가 없는 db 서브넷)
#
resource "aws_db_subnet_group" "this" {
  name       = "${local.namespace}-dbsubnet-${local.rds.name}"
  subnet_ids = local.rds.subnet_ids

  tags = {
    Name = "${local.namespace}-dbsubnet-${local.rds.name}"
  }
}

#
# 보안 그룹
#
resource "aws_security_group" "rds" {
  name        = "${local.namespace}-sg-rds"
  description = "RDS for MySQL"
  vpc_id      = local.rds.vpc_id

  tags = {
    Name = "${local.namespace}-sg-rds"
  }
}

# EKS 노드 · 파드가 있는 private 서브넷에서만 접속을 받는다
resource "aws_vpc_security_group_ingress_rule" "rds_client" {
  for_each = local.rds.client_cidrs

  security_group_id = aws_security_group.rds.id
  description       = "MySQL from ${each.key}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = local.rds.port
  to_port           = local.rds.port

  tags = {
    Name = "${local.namespace}-sgr-rds-${each.key}"
  }
}

# 복귀(Failback) 때 Azure MySQL 이 RDS 에 접속해 binlog 를 가져온다 (VPN 경로, 역방향 복제)
#   접속에는 RDS 복제 계정(Azure MySQL 서브넷에서만)이 필요하고, 그 계정은 복귀를 시작할 때 만든다
resource "aws_vpc_security_group_ingress_rule" "rds_reverse_replication" {
  security_group_id = aws_security_group.rds.id
  description       = "Reverse binlog replication to Azure MySQL (failback)"
  cidr_ipv4         = local.rds.replication_source_cidr
  ip_protocol       = "tcp"
  from_port         = local.rds.port
  to_port           = local.rds.port

  tags = {
    Name = "${local.namespace}-sgr-rds-azure-mysql-reverse"
  }
}

# RDS 가 Azure MySQL 에 접속해 binlog 를 가져온다 (VPN 경로)
resource "aws_vpc_security_group_egress_rule" "rds_replication" {
  security_group_id = aws_security_group.rds.id
  description       = "Binlog replication from Azure MySQL"
  cidr_ipv4         = local.rds.replication_source_cidr
  ip_protocol       = "tcp"
  from_port         = local.rds.port
  to_port           = local.rds.port

  tags = {
    Name = "${local.namespace}-sgr-rds-azure-mysql"
  }
}

#
# 파라미터 그룹
#
resource "aws_db_parameter_group" "this" {
  name        = "${local.namespace}-dbparam-${local.rds.name}"
  family      = local.rds.family
  description = "RDS for MySQL replica of Azure MySQL"

  dynamic "parameter" {
    for_each = local.rds.parameters

    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  tags = {
    Name = "${local.namespace}-dbparam-${local.rds.name}"
  }
}

#
# RDS for MySQL (DR 복제본)
#   평상시 Azure MySQL 의 binlog 를 VPN 으로 받아 두고, 장애 시 쓰기를 연다
#   복제 연결은 Terraform 으로 할 수 없어 bootstrap-DB 의 스크립트로 한다
#
resource "aws_db_instance" "this" {
  identifier = "${local.namespace}-rds-${local.rds.name}"

  engine         = local.rds.engine
  engine_version = local.rds.engine_version
  instance_class = local.rds.instance_class

  # 비밀번호는 RDS 가 만들어 Secrets Manager 에 넣고 주기적으로 바꾼다. state 에 남지 않는다
  username                    = local.rds.admin.login
  manage_master_user_password = true

  storage_type          = local.rds.storage.type
  allocated_storage     = local.rds.storage.allocated_storage
  max_allocated_storage = local.rds.storage.max_allocated_storage
  storage_encrypted     = true

  multi_az               = local.rds.multi_az
  availability_zone      = local.rds.availability_zone
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false

  parameter_group_name = aws_db_parameter_group.this.name

  backup_retention_period = local.rds.backup_retention_period
  copy_tags_to_snapshot   = true

  # 원본과 버전을 맞춰 가며 올리도록 자동 업그레이드를 끈다
  auto_minor_version_upgrade = false

  # 지우려면 먼저 이 값을 꺼야 하고, 지울 때도 마지막 스냅샷을 남긴다
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.namespace}-rds-${local.rds.name}-final"

  tags = {
    Name = "${local.namespace}-rds-${local.rds.name}"
  }
}
