#
# 앱 접속 정보 (Secrets Manager)
#   비밀번호는 state 와 plan 에 남지 않는다 (ephemeral 비밀번호 + write-only 값)
#
ephemeral "random_password" "app" {
  for_each = local.app_secret

  length  = 32
  special = false # 접속 문자열에 넣을 때 이스케이프가 필요 없게 한다

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "app" {
  for_each = local.app_secret

  name        = each.value.name
  description = "petclinic ${each.key} DB connection (RDS). Read by External Secrets"

  # 실수로 지워도 7일 안에는 되살릴 수 있다
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "app" {
  for_each = local.app_secret

  secret_id = aws_secretsmanager_secret.app[each.key].id

  secret_string_wo = jsonencode({
    host     = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    database = each.value.database
    username = each.value.username
    password = ephemeral.random_password.app[each.key].result
  })
  secret_string_wo_version = local.app_password_version
}

#
# 복제 계정 비밀번호 (DB 작업 실행기만 읽는다)
#
ephemeral "random_password" "repl" {
  length  = 32
  special = false

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "repl" {
  name        = local.repl_secret.name
  description = "Replication account on Azure MySQL used by RDS. Read by DB ops CodeBuild"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "repl" {
  secret_id = aws_secretsmanager_secret.repl.id

  secret_string_wo = jsonencode({
    username = local.repl_secret.username
    password = ephemeral.random_password.repl.result
  })
  secret_string_wo_version = local.repl_secret.password_version
}

#
# RDS 복제 감시 계정 비밀번호 (External Secrets 와 DB 작업 실행기가 읽는다)
#
ephemeral "random_password" "exporter" {
  length  = 32
  special = false

  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "exporter" {
  name        = local.exporter_secret.name
  description = "mysqld_exporter account on RDS (replication monitoring). Read by External Secrets"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "exporter" {
  secret_id = aws_secretsmanager_secret.exporter.id

  secret_string_wo = jsonencode({
    host     = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    username = local.exporter_secret.username
    password = ephemeral.random_password.exporter.result
  })
  secret_string_wo_version = local.exporter_secret.password_version
}
