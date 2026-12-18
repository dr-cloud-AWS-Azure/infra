# bootstrap-DB

Azure Database for MySQL(원본) → Amazon RDS(DR 복제본) 의 binlog 복제를 묶는 일회성 스크립트를 둔다.
Terraform 리소스로 만들 수 없는 단계라 CI(infra check · plan · deploy) 대상이 아니다.

할 일:
- Azure MySQL: 복제용 사용자, binlog 설정 확인
- RDS: `mysql.rds_set_external_master` (TLS), `mysql.rds_start_replication`
- 복제 상태 확인 (`SHOW REPLICA STATUS`)
