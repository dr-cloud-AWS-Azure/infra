#!/usr/bin/env bash
# Azure MySQL(원본) → RDS(복제본) binlog 복제를 건다 / 상태를 본다 / 되돌린다
#   VPC 안 CodeBuild(core/aws 의 DB 작업 실행기, mysql:8.4 이미지)에서 run.sh 가 실행한다
#   비밀번호는 모두 Secrets Manager 에서 환경 변수로 받는다. 로그에 남기지 않는다
#
#   connect : 계정 만들기 → 덤프(복제 시작 위치 포함) → RDS 로 넣기 → 복제 시작 → 확인
#   repoint : 복제 원본 주소만 다시 건다 (이미 받은 위치부터 이어서). Azure MySQL IP 가 바뀌었을 때 쓴다
#   status  : 복제 상태
#   reset   : RDS 복제를 끊고 RDS 의 petclinic 데이터베이스 · 앱 계정을 지운다 (Azure 는 건드리지 않는다)
#   exporter: RDS 복제 감시 계정
#
#   DR (런북 B · C · D, dr.failover / dr.failback 워크플로가 부른다. run.sh 가 read_only 와 SSM 기록을 맡는다)
#   promote        : B3  RDS 복제 종료, Azure 마지막 수신 위치 · P0 출력 (Azure 없이 돈다)
#   promote-post   : B4  binlog 보관 시간 (run.sh 가 read_only=0 으로 바꾼 뒤)
#   reverse-start  : C3  RDS 에 복제 계정, Azure 가 P0 부터 RDS 를 따라가게 한다
#   reverse-status : C4  Azure 복제 상태
#   verify         : C6  세션 테이블을 뺀 행 수 · 체크섬 · AUTO_INCREMENT 비교
#   cutover        : C7  RDS 앱 세션 종료, Azure 가 RDS 최종 위치까지 받았는지 확인, 역복제 종료, P1 출력
#   rearm          : D   RDS 가 P1 부터 Azure 를 다시 따라간다, binlog 보관 시간 원복
#   DR 모드는 기록할 값을 "DRVAL 이름=값" 줄로 출력하고, run.sh 가 SSM Parameter Store 에 넣는다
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

#
# DR (런북 B · C · D)
#
drval() { echo "DRVAL $1=$2"; }

# 비교에서 빼는 테이블: 로그인 세션은 읽기 전용 모드 중에도 계속 바뀐다 (런북 C6)
SESSION_TABLES="'spring_session','spring_session_attributes'"

# RDS binlog 를 남겨 두는 시간. 복귀(C3)가 P0 부터 읽으므로 DR 기간보다 길어야 한다. RDS 최대값은 7일
BINLOG_RETENTION_HOURS=${BINLOG_RETENTION_HOURS:-168}

# Azure 의 SHOW REPLICA STATUS (역방향 복제)
az_replica_status() {
  mysql --defaults-extra-file=/tmp/az.cnf -e 'SHOW REPLICA STATUS\G' | while IFS= read -r line; do
    case "$line" in
      *Source_Host:*|*Source_Log_File:*|*Read_Source_Log_Pos:*|*Exec_Source_Log_Pos:*|*_Running:*|*Seconds_Behind_Source:*|*Last_*Error:*) echo "$line" ;;
    esac
  done
}

# Azure 복제 프로시저 이름 (버전에 따라 master / source)
az_proc() {
  local want=$1 alt=$2
  if [ "$(az -e "SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema='mysql' AND routine_name='$want'")" = 1 ]; then
    echo "mysql.$want"
  else
    echo "mysql.$alt"
  fi
}

# B3. RDS 복제 종료와 기준점 P0. Azure 에 닿지 않아도 돈다
promote() {
  local s file="" pos="" p0
  step "B3. RDS 복제 상태 (Azure 에서 마지막으로 받아 실행한 위치)"
  s=$(mysql --defaults-extra-file=/tmp/rds.cnf -e 'SHOW REPLICA STATUS\G')
  if [ -n "$s" ]; then
    replica_status
    [[ $s =~ Relay_Source_Log_File:\ ([^[:space:]]+) ]] && file=${BASH_REMATCH[1]}
    [[ $s =~ Exec_Source_Log_Pos:\ ([0-9]+) ]] && pos=${BASH_REMATCH[1]}
    drval last_received "$file:$pos"
    step "B3. RDS 복제 종료"
    rds -e 'CALL mysql.rds_stop_replication' || true
    rds -e 'CALL mysql.rds_reset_external_source'
  else
    echo "RDS 에 복제 설정이 없다 (이미 승격됨). 마지막 수신 위치는 SSM 에 남은 값을 쓴다"
  fi

  step "B3. P0 (RDS binlog 위치, 복귀 때 Azure 가 여기서부터 읽는다)"
  p0=$(rds -e 'SHOW BINARY LOG STATUS' | { read -r f p _ && echo "$f:$p"; })
  [[ $p0 == *:* && $p0 != ":" ]] || { echo "RDS binlog 위치를 읽지 못했다 (자동 백업 · binlog 확인)"; exit 1; }
  echo "P0 = $p0"
  rds -e 'SELECT CONCAT("binlog_format=", @@binlog_format, " read_only=", @@read_only)'
  drval p0 "$p0"
}

# B4. read_only=0 뒤: 복귀 때까지 binlog 를 남긴다
promote_post() {
  step "B4. binlog 보관 시간 ${BINLOG_RETENTION_HOURS}시간"
  rds -e "CALL mysql.rds_set_configuration('binlog retention hours', $BINLOG_RETENTION_HOURS)"
  rds -e 'CALL mysql.rds_show_configuration' | grep -i 'binlog retention' || true
  rds -e 'SELECT CONCAT("read_only=", @@read_only)'
}

# C1. 꼬리 데이터: RDS 가 마지막으로 받은 위치(last-received) 뒤에 Azure 에만 있는 앱 쓰기가 있는지 본다
#   위치만 비교하면 안 된다. MySQL 을 껐다 켜면 binlog 파일이 새로 열리고, Azure 가 mysql 데이터베이스에
#   자체 기록을 남겨 위치가 늘 앞서 있다. 그래서 그 뒤의 이벤트를 읽어 앱 데이터베이스 쓰기만 센다
tail_check() {
  local lf=${LAST_RECEIVED%%:*} lp=${LAST_RECEIVED##*:} f started="" n=0 ev
  step "C1. Azure 꼬리 데이터 확인 (마지막 수신 위치 ${LAST_RECEIVED:-없음} 이후)"
  [ -n "${LAST_RECEIVED:-}" ] && [ "$lf" != "$LAST_RECEIVED" ] || { echo "마지막 수신 위치가 없다. 확인할 수 없어 멈춘다"; exit 1; }
  az -e 'SHOW BINARY LOGS' > /tmp/binlogs
  grep -q "^$lf[[:space:]]" /tmp/binlogs || { echo "$lf 가 Azure 에 남아 있지 않다 (binlog 보관 기간 지남). 승인자가 판단한다"; exit 1; }
  while read -r f _; do
    if [ "$f" = "$lf" ]; then started=1; ev=$(az -e "SHOW BINLOG EVENTS IN '$f' FROM $lp")
    elif [ -n "$started" ]; then ev=$(az -e "SHOW BINLOG EVENTS IN '$f'")
    else continue; fi
    # 6번째 칸(Info)에 앱 데이터베이스가 나오는 Table_map(행 변경) · Query(DDL 등)만 센다
    n=$((n + $(echo "$ev" | awk -F'\t' -v dbs="$DATABASES" '
      BEGIN { split(dbs, d, " ") }
      $3 == "Table_map" || ($3 == "Query" && $6 != "BEGIN" && $6 != "COMMIT") {
        for (i in d) if (index($6, "`" d[i] "`") || index($6, "(" d[i] ".") || index($6, " " d[i] ".")) { print; break }
      }' | tee -a /tmp/tail_events | wc -l)))
  done < /tmp/binlogs
  if [ "$n" != 0 ]; then
    echo "Azure 에만 있는 앱 쓰기 $n 건 (앞 20건):"; head -20 /tmp/tail_events | cut -c1-200
    echo "역방향 복제를 시작하지 않는다. mysqlbinlog 로 이 구간을 뽑아 승인자가 버릴지 넣을지 정한다 (런북 C1)"
    exit 1
  fi
  echo "꼬리 데이터 없음 (마지막 수신 위치 뒤에 앱 데이터베이스 쓰기가 없다)"
}

# C3. Azure 가 P0 부터 RDS 를 따라간다 (RDS 가 쓰기 DB 인 동안)
reverse_start() {
  local file=${P0%%:*} pos=${P0##*:} change start
  [ -n "${P0:-}" ] && [ "$file" != "$P0" ] || { echo "P0 가 없다 (promote 를 먼저 돌린다)"; exit 1; }

  step "C3. Azure 확인 (앱 쓰기가 없어야 한다)"
  az -e 'SELECT CONCAT("azure ", @@version, " read_only=", @@read_only)'
  if [ -n "$(az -e 'SHOW REPLICA STATUS')" ]; then
    echo "Azure 에 복제가 이미 걸려 있다. reverse-status 로 본다"; az_replica_status; exit 1
  fi

  tail_check

  step "C3. RDS 복제 계정 $REPL_USER (Azure MySQL 서브넷에서만, SSL)"
  rds <<SQL
CREATE USER IF NOT EXISTS '$REPL_USER'@'$AZ_SOURCE_HOSTS' IDENTIFIED BY '$REPL_PASSWORD' REQUIRE SSL;
ALTER USER '$REPL_USER'@'$AZ_SOURCE_HOSTS' IDENTIFIED BY '$REPL_PASSWORD' REQUIRE SSL;
GRANT REPLICATION SLAVE, REPLICATION CLIENT ON *.* TO '$REPL_USER'@'$AZ_SOURCE_HOSTS';
SQL

  step "C3. Azure 역방향 복제 시작 ($RDS_HOST $file $pos)"
  change=$(az_proc az_replication_change_master az_replication_change_source)
  start=$(az_proc az_replication_start az_replication_start)
  # RDS 복제 계정은 REQUIRE SSL 이라 CA 를 넘긴다 ('' 이면 Azure 가 SSL 없이 붙어 거부된다)
  local ca
  ca=$(echo "${RDS_CA_B64:-}" | base64 -d)
  [[ $ca == *"BEGIN CERTIFICATE"* ]] || { echo "RDS CA 가 없다 (run.sh 가 넘긴다)"; exit 1; }
  az -e "CALL $change('$RDS_HOST', '$REPL_USER', '$REPL_PASSWORD', 3306, '$file', $pos, '$ca')"
  az -e "CALL $start"

  local ok=""
  for _ in $(seq 1 12); do
    sleep 5
    s=$(mysql --defaults-extra-file=/tmp/az.cnf -e 'SHOW REPLICA STATUS\G')
    if [[ $s == *"Replica_IO_Running: Yes"* && $s == *"Replica_SQL_Running: Yes"* ]]; then ok=1; break; fi
  done
  az_replica_status
  [ -n "$ok" ] || { echo "Azure 복제 스레드가 돌지 않는다. 위 Last_*_Error 를 본다"; exit 1; }
}

# C4 · C6. Azure 복제 지연
reverse_status() {
  step "Azure 역방향 복제 상태"
  az_replica_status
  step "RDS binlog 위치"
  rds -e 'SHOW BINARY LOG STATUS'
}

# 두 DB 에서 같은 쿼리를 돌려 결과를 비교한다
compare() {
  local title=$1 q=$2 a r
  a=$(az -e "$q"); r=$(rds -e "$q")
  if [ "$a" = "$r" ]; then echo "일치: $title"; return 0; fi
  echo "불일치: $title"; diff <(echo "$r") <(echo "$a") | sed 's/^</  RDS  /; s/^>/  Azure/' | head -40
  return 1
}

# C6. 정합성 검증 (세션 테이블 제외). 하나라도 다르면 실패로 끝난다
verify() {
  local bad=0 db t tables a r
  step "C6. Azure 복제 지연"
  az_replica_status
  for db in $DATABASES; do
    tables=$(rds -e "SELECT table_name FROM information_schema.tables WHERE table_schema='$db' AND table_type='BASE TABLE' AND table_name NOT IN ($SESSION_TABLES) ORDER BY 1")
    step "C6. $db 테이블 목록"
    compare "$db 테이블 목록" "SELECT table_name FROM information_schema.tables WHERE table_schema='$db' AND table_type='BASE TABLE' AND table_name NOT IN ($SESSION_TABLES) ORDER BY 1" || bad=1
    step "C6. $db 행 수 · 체크섬"
    for t in $tables; do
      compare "$db.$t 행 수" "SELECT COUNT(*) FROM \`$db\`.\`$t\`" || bad=1
      a=$(az -e "CHECKSUM TABLE \`$db\`.\`$t\`" | awk '{print $2}')
      r=$(rds -e "CHECKSUM TABLE \`$db\`.\`$t\`" | awk '{print $2}')
      if [ "$a" = "$r" ]; then echo "일치: $db.$t 체크섬"; else echo "불일치: $db.$t 체크섬 RDS=$r Azure=$a"; bad=1; fi
    done
    step "C6. $db AUTO_INCREMENT (Azure 가 RDS 보다 작으면 안 된다)"
    while read -r t r; do
      [ "$r" = NULL ] && continue
      a=$(az -e "SELECT IFNULL(auto_increment, 0) FROM information_schema.tables WHERE table_schema='$db' AND table_name='$t'")
      if [ "${a:-0}" -ge "$r" ]; then echo "통과: $db.$t Azure=$a RDS=$r"; else echo "실패: $db.$t Azure=$a < RDS=$r"; bad=1; fi
    done < <(rds -e "SELECT table_name, IFNULL(auto_increment, 'NULL') FROM information_schema.tables WHERE table_schema='$db' AND table_type='BASE TABLE' AND table_name NOT IN ($SESSION_TABLES)")
  done
  [ "$bad" = 0 ] || { echo "정합성 검증 실패: C7 로 가지 않는다 (런북 롤백 기준)"; exit 1; }
  echo "정합성 검증 통과"
}

# C7. run.sh 가 RDS read_only=1 로 바꾼 뒤 돈다 (EKS 앱은 이미 0)
cutover() {
  local final s file pos ok="" stop remove p1
  step "C7. RDS 남은 앱 세션 종료"
  rds -e "SELECT CONCAT(@@read_only)" | grep -qx 1 || { echo "RDS read_only 가 1 이 아니다. 멈춘다"; exit 1; }
  for id in $(rds -e "SELECT id FROM information_schema.processlist WHERE user IN ('$RDS_APP_DB')"); do
    echo "kill $id"; rds -e "CALL mysql.rds_kill($id)" || true
  done

  step "C7. RDS 최종 위치"
  final=$(rds -e 'SHOW BINARY LOG STATUS' | { read -r f p _ && echo "$f:$p"; })
  echo "RDS 최종 위치 = $final"
  drval rds_final "$final"

  step "C7. Azure 가 최종 위치까지 받았는지 (최대 5분)"
  for _ in $(seq 1 60); do
    s=$(mysql --defaults-extra-file=/tmp/az.cnf -e 'SHOW REPLICA STATUS\G')
    file=""; pos=""
    [[ $s =~ Relay_Source_Log_File:\ ([^[:space:]]+) ]] && file=${BASH_REMATCH[1]}
    [[ $s =~ Exec_Source_Log_Pos:\ ([0-9]+) ]] && pos=${BASH_REMATCH[1]}
    if [ "$file:$pos" = "$final" ]; then ok=1; break; fi
    sleep 5
  done
  az_replica_status
  [ -n "$ok" ] || { echo "Azure 적용 위치($file:$pos)가 RDS 최종 위치($final)와 다르다. 역복제를 끊지 않는다"; exit 1; }

  step "C7. 역방향 복제 종료, P1 (Azure binlog 위치, RDS 가 여기서부터 다시 따라간다)"
  stop=$(az_proc az_replication_stop az_replication_stop)
  remove=$(az_proc az_replication_remove_master az_replication_remove_source)
  az -e "CALL $stop"
  az -e "CALL $remove"
  p1=$(az -e 'SHOW BINARY LOG STATUS' | { read -r f p _ && echo "$f:$p"; })
  echo "P1 = $p1"
  drval p1 "$p1"
}

# D. RDS 가 P1 부터 Azure 를 다시 따라간다 (run.sh 가 이 동안만 read_only 를 끈다)
rearm() {
  local file=${P1%%:*} pos=${P1##*:}
  [ -n "${P1:-}" ] && [ "$file" != "$P1" ] || { echo "P1 이 없다 (cutover 를 먼저 돌린다)"; exit 1; }
  if [ -n "$(rds -e 'SHOW REPLICA STATUS')" ]; then
    echo "RDS 에 복제가 이미 걸려 있다"; replica_status; exit 1
  fi
  step "D. RDS 정방향 복제 ($file $pos)"
  start_replication "$file" "$pos"
  wait_replication
  step "D. binlog 보관 시간 원복 (기본값)"
  rds -e "CALL mysql.rds_set_configuration('binlog retention hours', NULL)"
  step "D. 확인"
  check_row
}

case "$MODE" in
  connect)  connect ;;
  repoint)  repoint ;;
  status)   status ;;
  reset)    reset ;;
  exporter) exporter ;;
  promote)        promote ;;
  promote-post)   promote_post ;;
  reverse-start)  reverse_start ;;
  reverse-status) reverse_status ;;
  verify)         verify ;;
  cutover)        cutover ;;
  rearm)          rearm ;;
  *) echo "MODE 는 connect | repoint | status | reset | exporter | promote | reverse-start | reverse-status | verify | cutover | rearm"; exit 1 ;;
esac
