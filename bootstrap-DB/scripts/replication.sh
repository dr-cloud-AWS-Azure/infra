#!/usr/bin/env bash
# Azure MySQL(원본) → RDS(복제본) binlog 복제를 건다 / 상태를 본다 / 되돌린다
#   VPC 안 CodeBuild(core/aws 의 DB 작업 실행기, mysql:8.4 이미지)에서 run.sh 가 실행한다
#   비밀번호는 모두 Secrets Manager 에서 환경 변수로 받는다. 로그에 남기지 않는다
#
#   connect : 계정 만들기 → 덤프(복제 시작 위치 포함) → RDS 로 넣기 → 복제 시작 → 확인
#   repoint : 복제 원본 주소만 다시 건다 (이미 받은 위치부터 이어서). Azure MySQL IP 가 바뀌었을 때 쓴다
#   status  : 복제 상태
#   reset   : RDS 복제를 끊고 RDS 의 petclinic 데이터베이스 · 앱 계정을 지운다 (Azure 는 건드리지 않는다)
set -euo pipefail
umask 077

MODE=${1:-status}

# 복제하는 데이터베이스와 앱 계정 (계정 이름 = 데이터베이스 이름)
#   RDS 에는 prod 앱 계정만 만든다. EKS 는 prod 만 돌린다
DATABASES="petclinic petclinic_dev"
RDS_APP_DB=petclinic

# 접속 정보는 옵션 파일로 넘긴다 (명령줄 · 환경 변수에 비밀번호가 보이지 않게)
cat > /tmp/az.cnf <<CNF
[client]
host=$AZ_HOST
user=$AZ_ADMIN_USER
password=$AZ_ADMIN_PASSWORD
ssl-mode=REQUIRED
CNF
cat > /tmp/rds.cnf <<CNF
[client]
host=$RDS_HOST
user=$RDS_ADMIN_USER
password=$RDS_ADMIN_PASSWORD
ssl-mode=REQUIRED
CNF
az()  { mysql --defaults-extra-file=/tmp/az.cnf -N -B "$@"; }
rds() { mysql --defaults-extra-file=/tmp/rds.cnf -N -B "$@"; }
step() { echo; echo "===== $*"; }

# SHOW REPLICA STATUS 에서 볼 항목만 보여 준다
replica_status() {
  mysql --defaults-extra-file=/tmp/rds.cnf -e 'SHOW REPLICA STATUS\G' | while IFS= read -r line; do
    case "$line" in
      *Source_Host:*|*Source_Log_File:*|*Read_Source_Log_Pos:*|*Exec_Source_Log_Pos:*|*_Running:*|*Seconds_Behind_Source:*|*Last_*Error:*|*Source_SSL_Allowed:*) echo "$line" ;;
    esac
  done
}

# RDS 는 VPC 에 연결한 Route 53 비공개 영역을 쓰지 않아 Azure MySQL 이름을 풀지 못한다
#   (같은 VPC 의 CodeBuild 는 푼다). 그래서 여기서 IP 로 풀어 넘긴다. IP 가 바뀌면 repoint 를 다시 돌린다
source_ip() {
  local ip
  ip=$(getent hosts "$AZ_HOST" | { read -r a _ && echo "$a"; })
  [ -n "$ip" ] || { echo "$AZ_HOST 를 풀지 못했다" >&2; exit 1; }
  echo "$ip"
}

# 마지막 1 = SSL. RDS 는 원본 인증서를 검증하지 않는다 (VPN 안이라 암호화만 한다)
start_replication() {
  local file=$1 pos=$2 ip
  ip=$(source_ip)
  echo "복제 원본: $AZ_HOST ($ip) $file $pos"
  rds -e "CALL mysql.rds_set_external_source('$ip', 3306, '$REPL_USER', '$REPL_PASSWORD', '$file', $pos, 1)"
  rds -e 'CALL mysql.rds_start_replication'
}

wait_replication() {
  local ok="" s
  for _ in $(seq 1 12); do
    sleep 5
    s=$(mysql --defaults-extra-file=/tmp/rds.cnf -e 'SHOW REPLICA STATUS\G')
    if [[ $s == *"Replica_IO_Running: Yes"* && $s == *"Replica_SQL_Running: Yes"* ]]; then ok=1; break; fi
  done
  replica_status
  [ -n "$ok" ] || { echo "복제 스레드가 돌지 않는다. 위 Last_*_Error 를 본다"; exit 1; }
}

# Azure 에 쓴 행이 RDS 에 보이는지 확인하고 지운다
check_row() {
  local seen=""
  az -e "CREATE TABLE IF NOT EXISTS petclinic._dr_check (id INT PRIMARY KEY, at DATETIME); REPLACE INTO petclinic._dr_check VALUES (1, NOW())"
  for _ in $(seq 1 12); do
    sleep 5
    if [ "$(rds -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='petclinic' AND table_name='_dr_check'")" = 1 ] \
      && [ "$(rds -e 'SELECT COUNT(*) FROM petclinic._dr_check')" = 1 ]; then seen=1; break; fi
  done
  az -e 'DROP TABLE IF EXISTS petclinic._dr_check'
  [ -n "$seen" ] || { echo "Azure 에 쓴 테스트 행이 RDS 에 보이지 않는다"; exit 1; }
  echo "복제 확인 완료: Azure 에 쓴 행이 RDS 에 보였다"
}

# RDS 가 실행까지 마친 위치에서 원본 주소만 바꿔 다시 건다
repoint() {
  local s file="" pos=""
  s=$(mysql --defaults-extra-file=/tmp/rds.cnf -e 'SHOW REPLICA STATUS\G')
  [ -n "$s" ] || { echo "RDS 에 복제 설정이 없다. connect 를 쓴다"; exit 1; }
  [[ $s =~ Relay_Source_Log_File:\ ([^[:space:]]+) ]] && file=${BASH_REMATCH[1]}
  [[ $s =~ Exec_Source_Log_Pos:\ ([0-9]+) ]] && pos=${BASH_REMATCH[1]}
  [ -n "$file" ] && [ -n "$pos" ] || { echo "실행 위치를 읽지 못했다"; exit 1; }

  step "복제 원본 다시 걸기 (실행 위치 $file $pos)"
  rds -e 'CALL mysql.rds_stop_replication' || true
  rds -e 'CALL mysql.rds_reset_external_source'
  start_replication "$file" "$pos"

  step "확인"
  wait_replication
  check_row
}

status() {
  step "Azure binlog"
  az -e 'SHOW BINARY LOG STATUS'
  step "RDS 복제 상태"
  replica_status
}

reset() {
  step "RDS 복제 끊기"
  rds -e 'CALL mysql.rds_stop_replication' || true
  rds -e 'CALL mysql.rds_reset_external_source'
  step "RDS 데이터베이스 · 앱 계정 지우기"
  for db in $DATABASES; do rds -e "DROP DATABASE IF EXISTS \`$db\`"; done
  rds -e "DROP USER IF EXISTS '$RDS_APP_DB'@'%'"
  echo "reset 완료"
}

connect() {
  step "1. 확인"
  az  -e 'SELECT CONCAT("azure ", @@version, " log_bin=", @@log_bin, " gtid_mode=", @@gtid_mode)'
  rds -e 'SELECT CONCAT("rds   ", @@version)'
  if [ -n "$(rds -e 'SHOW REPLICA STATUS')" ]; then
    echo "RDS 에 복제가 이미 걸려 있다. 다시 걸려면 reset 후 connect 한다"; exit 1
  fi
  for db in $DATABASES; do
    if [ "$(rds -e "SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name='$db'")" != 0 ]; then
      echo "RDS 에 $db 가 이미 있다. reset 후 connect 한다"; exit 1
    fi
  done

  # 계정은 복제되지 않고, 시작 위치보다 앞에서 만들어야 RDS 로 넘어가지 않는다
  step "2. Azure 계정 (복제 계정, 앱 계정)"
  az <<SQL
CREATE USER IF NOT EXISTS '$REPL_USER'@'%' IDENTIFIED BY '$REPL_PASSWORD' REQUIRE SSL;
ALTER USER '$REPL_USER'@'%' IDENTIFIED BY '$REPL_PASSWORD' REQUIRE SSL;
GRANT REPLICATION SLAVE, REPLICATION CLIENT ON *.* TO '$REPL_USER'@'%';
CREATE USER IF NOT EXISTS 'petclinic'@'%' IDENTIFIED BY '$AZ_APP_PROD_PASSWORD';
ALTER USER 'petclinic'@'%' IDENTIFIED BY '$AZ_APP_PROD_PASSWORD';
GRANT ALL PRIVILEGES ON \`petclinic\`.* TO 'petclinic'@'%';
CREATE USER IF NOT EXISTS 'petclinic_dev'@'%' IDENTIFIED BY '$AZ_APP_DEV_PASSWORD';
ALTER USER 'petclinic_dev'@'%' IDENTIFIED BY '$AZ_APP_DEV_PASSWORD';
GRANT ALL PRIVILEGES ON \`petclinic_dev\`.* TO 'petclinic_dev'@'%';
SQL
  echo "계정 준비 완료"

  # --source-data=2: 쓰기를 잠깐 잠그고(FTWRL) 같은 시점의 binlog 위치를 덤프 맨 앞에 주석으로 남긴다
  # --single-transaction: 잠금은 시작할 때만 걸고, 덤프하는 동안에는 쓰기를 막지 않는다
  step "3. 덤프 (Azure)"
  # shellcheck disable=SC2086
  mysqldump --defaults-extra-file=/tmp/az.cnf --single-transaction --source-data=2 --set-gtid-purged=OFF \
    --routines --triggers --events --databases $DATABASES > /tmp/dump.sql
  ls -l /tmp/dump.sql

  file="" pos=""
  re="SOURCE_LOG_FILE='([^']+)', SOURCE_LOG_POS=([0-9]+)"
  n=0
  while IFS= read -r line && [ $n -lt 200 ]; do
    n=$((n + 1))
    if [[ $line =~ $re ]]; then file=${BASH_REMATCH[1]}; pos=${BASH_REMATCH[2]}; break; fi
  done < /tmp/dump.sql
  [ -n "$file" ] || { echo "덤프에서 binlog 위치를 찾지 못했다"; exit 1; }
  echo "복제 시작 위치: $file $pos"

  step "4. RDS 로 넣기"
  rds < /tmp/dump.sql
  rm -f /tmp/dump.sql
  rds -e "SELECT CONCAT(table_schema, ' ', COUNT(*), ' tables') FROM information_schema.tables WHERE table_schema IN ('petclinic','petclinic_dev') GROUP BY table_schema"

  step "5. RDS 앱 계정"
  rds <<SQL
CREATE USER IF NOT EXISTS '$RDS_APP_DB'@'%' IDENTIFIED BY '$RDS_APP_PASSWORD';
ALTER USER '$RDS_APP_DB'@'%' IDENTIFIED BY '$RDS_APP_PASSWORD';
GRANT ALL PRIVILEGES ON \`$RDS_APP_DB\`.* TO '$RDS_APP_DB'@'%';
SQL
  echo "앱 계정 준비 완료"

  step "6. 복제 연결 · 시작"
  start_replication "$file" "$pos"

  step "7. 확인"
  wait_replication
  check_row
}

# RDS 복제 감시 계정 (mysqld_exporter). 복제 상태 · 성능 지표만 읽는다
#   RDS 가 read_only 라 run.sh 가 이 모드 앞뒤로 read_only 를 잠깐 끄고 다시 켠다
exporter() {
  step "RDS 감시 계정 $EXPORTER_USER"
  rds <<SQL
CREATE USER IF NOT EXISTS '$EXPORTER_USER'@'%' IDENTIFIED BY '$EXPORTER_PASSWORD' WITH MAX_USER_CONNECTIONS 3;
ALTER USER '$EXPORTER_USER'@'%' IDENTIFIED BY '$EXPORTER_PASSWORD' WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT ON *.* TO '$EXPORTER_USER'@'%';
GRANT SELECT ON performance_schema.* TO '$EXPORTER_USER'@'%';
SQL
  rds -e "SHOW GRANTS FOR '$EXPORTER_USER'@'%'"
  step "RDS 복제 상태"
  replica_status
}

case "$MODE" in
  connect)  connect ;;
  repoint)  repoint ;;
  status)   status ;;
  reset)    reset ;;
  exporter) exporter ;;
  *) echo "MODE 는 connect | repoint | status | reset | exporter"; exit 1 ;;
esac
