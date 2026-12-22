#
# DB 작업 실행기 (CodeBuild)
#   Azure MySQL → RDS 복제 연결처럼 Terraform 으로 할 수 없는 일회성 SQL 을 bootstrap-DB 스크립트로 돌린다
#   사설 서브넷에서 돌아 RDS 와 VPN 너머 Azure MySQL 에 닿는다. 이미지 · 로그는 NAT Gateway 와 443 으로 나간다
#
resource "aws_cloudwatch_log_group" "db_ops" {
  name              = "/aws/codebuild/${local.namespace}-cb-${local.db_ops.name}"
  retention_in_days = 30
}

resource "aws_security_group" "db_ops" {
  name        = "${local.namespace}-sg-${local.db_ops.name}"
  description = "CodeBuild DB ops runner"
  vpc_id      = local.db_ops.vpc_id

  tags = {
    Name = "${local.namespace}-sg-${local.db_ops.name}"
  }
}

# 이미지 받기 · Secrets Manager · CloudWatch Logs
resource "aws_vpc_security_group_egress_rule" "db_ops_https" {
  security_group_id = aws_security_group.db_ops.id
  description       = "HTTPS to image registry, AWS APIs"

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "tcp"
  from_port   = 443
  to_port     = 443
}

# RDS (사설 서브넷 대역은 RDS 보안 그룹이 이미 받는다)
resource "aws_vpc_security_group_egress_rule" "db_ops_rds" {
  security_group_id = aws_security_group.db_ops.id
  description       = "MySQL to RDS"

  referenced_security_group_id = aws_security_group.rds.id
  ip_protocol                  = "tcp"
  from_port                    = local.rds.port
  to_port                      = local.rds.port
}

# Azure MySQL (VPN)
resource "aws_vpc_security_group_egress_rule" "db_ops_azure_mysql" {
  security_group_id = aws_security_group.db_ops.id
  description       = "MySQL to Azure MySQL over VPN"

  cidr_ipv4   = local.rds.replication_source_cidr
  ip_protocol = "tcp"
  from_port   = local.rds.port
  to_port     = local.rds.port
}

resource "aws_codebuild_project" "db_ops" {
  name          = "${local.namespace}-cb-${local.db_ops.name}"
  description   = "Run one-off SQL on Azure MySQL and RDS (bootstrap-DB)"
  service_role  = aws_iam_role.db_ops.arn
  build_timeout = local.db_ops.timeout

  # 실행할 명령(buildspec)과 스크립트는 빌드를 시작할 때마다 bootstrap-DB 가 넘긴다
  source {
    type      = "NO_SOURCE"
    buildspec = "version: 0.2\nphases:\n  build:\n    commands:\n      - echo 'buildspec 은 빌드를 시작할 때 넘긴다' && exit 1\n"
  }

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    type                        = "LINUX_CONTAINER"
    image                       = local.db_ops.image
    image_pull_credentials_type = "CODEBUILD"
    compute_type                = local.db_ops.compute_type

    environment_variable {
      name  = "RDS_HOST"
      value = aws_db_instance.this.address
    }

    environment_variable {
      name  = "RDS_ADMIN_USER"
      value = local.rds.admin.login
    }

    # 비밀번호는 빌드 안에서만 환경 변수로 받고, 로그에는 가려진다 (RDS 가 바꿔도 빌드마다 새로 읽는다)
    environment_variable {
      name  = "RDS_ADMIN_PASSWORD"
      type  = "SECRETS_MANAGER"
      value = "${aws_db_instance.this.master_user_secret[0].secret_arn}:password"
    }
  }

  vpc_config {
    vpc_id             = local.db_ops.vpc_id
    subnets            = local.db_ops.subnet_ids
    security_group_ids = [aws_security_group.db_ops.id]
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.db_ops.name
    }
  }

  tags = {
    Name = "${local.namespace}-cb-${local.db_ops.name}"
  }

  # VPC 에서 실행하는 프로젝트는 만들 때 역할의 네트워크 권한을 확인한다
  depends_on = [aws_iam_role_policy.db_ops]
}
