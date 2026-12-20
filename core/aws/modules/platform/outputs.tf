output "rds" {
  value = {
    id      = aws_db_instance.this.identifier
    address = aws_db_instance.this.address
    port    = aws_db_instance.this.port
    version = aws_db_instance.this.engine_version_actual

    security_group_id = aws_security_group.rds.id

    # 관리자 접속 정보가 든 Secrets Manager 비밀
    secret_arn = one(aws_db_instance.this.master_user_secret[*].secret_arn)
  }
}
