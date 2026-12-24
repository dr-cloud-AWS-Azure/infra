#!/usr/bin/env bash
# replication.sh 를 VPC 안 CodeBuild(DB 작업 실행기)에서 한 번 실행한다
#   GitHub Actions 러너는 비공개 RDS · Azure MySQL 에 닿지 않으므로 CodeBuild 를 거친다
#   사용: MODE=status|connect|repoint|reset|exporter bash bootstrap-DB/scripts/run.sh
#         MODE=promote|reverse-start|reverse-status|verify|cutover|rearm bash bootstrap-DB/scripts/run.sh (DR)
#   DR 모드는 이 러너에서 RDS read_only · 스냅샷 · SSM 기록(/<namespace>/dr/*)을 같이 한다
#   CodeBuild 이미지에는 aws CLI 가 없어서 AWS API 작업은 여기서, SQL 은 CodeBuild 에서 한다
set -euo pipefail
cd "$(dirname "$0")"

NAMESPACE=${NAMESPACE:-failover-dr}
PROJECT=${PROJECT:-$NAMESPACE-cb-db-ops}
MODE=${MODE:-status}
AZ_HOST=${AZ_HOST:-$NAMESPACE-mysql-main.mysql.database.azure.com}
# 역방향 복제(C3)에서 RDS 복제 계정을 허용할 출발지 (Azure MySQL 서브넷 172.20.4.0/24)
AZ_SOURCE_HOSTS=${AZ_SOURCE_HOSTS:-172.20.4.%}

script_b64=$(base64 -w0 replication.sh)

# exporter 모드만 감시 계정 비밀번호를 받는다 (그 비밀은 core/aws 배포 뒤에 생긴다)
extra_secrets=""
if [ "$MODE" = exporter ]; then
  extra_secrets="    EXPORTER_USER: \"$NAMESPACE/k8s/mysql-exporter-rds:username\"
    EXPORTER_PASSWORD: \"$NAMESPACE/k8s/mysql-exporter-rds:password\""
fi

# 비밀번호는 CodeBuild 가 Secrets Manager 에서 읽어 환경 변수로 넣는다 (로그에는 가려진다)
#   azure-* : core/azure 가 Key Vault 와 같이 쓰는 사본 / mysql-repl : core/aws / k8s/* : 앱 접속 정보
buildspec=$(cat <<SPEC
version: 0.2
env:
  shell: bash
  secrets-manager:
    AZ_ADMIN_USER: "$NAMESPACE/ops/azure-mysql-admin:username"
    AZ_ADMIN_PASSWORD: "$NAMESPACE/ops/azure-mysql-admin:password"
    AZ_APP_PROD_PASSWORD: "$NAMESPACE/ops/azure-petclinic-db-prod:password"
    AZ_APP_DEV_PASSWORD: "$NAMESPACE/ops/azure-petclinic-db-dev:password"
    REPL_USER: "$NAMESPACE/ops/mysql-repl:username"
    REPL_PASSWORD: "$NAMESPACE/ops/mysql-repl:password"
    RDS_APP_PASSWORD: "$NAMESPACE/k8s/petclinic-db-prod:password"
$extra_secrets
phases:
  build:
    commands:
      - echo "\$SCRIPT_B64" | base64 -d > /tmp/replication.sh
      - bash /tmp/replication.sh "\$MODE"
SPEC
)

# RDS 는 평상시 read_only 다 (core/aws 파라미터 그룹). 계정을 만드는 동안만 끄고, 끝나면(실패해도) 다시 켠다
#   파라미터 값을 1 로 되돌리므로 Terraform 과 어긋나지 않는다
RDS_ID=${RDS_ID:-$NAMESPACE-rds-main}
PARAM_GROUP=${PARAM_GROUP:-$NAMESPACE-dbparam-main}
set_read_only() {
  aws rds modify-db-parameter-group --db-parameter-group-name "$PARAM_GROUP" \
    --parameters "ParameterName=read_only,ParameterValue=$1,ApplyMethod=immediate" > /dev/null
  for _ in $(seq 1 30); do
    [ "$(aws rds describe-db-instances --db-instance-identifier "$RDS_ID" \
      --query 'DBInstances[0].DBParameterGroups[0].ParameterApplyStatus' --output text)" = in-sync ] && break
    sleep 10
  done
  echo "RDS read_only=$1"
}
if [ "$MODE" = exporter ]; then
  set_read_only 0
  trap 'set_read_only 1' EXIT
fi

# CodeBuild 로 replication.sh <mode> 를 한 번 돌리고 로그를 보여 준다
run_build() {
  build_id=$(aws codebuild start-build --project-name "$PROJECT" \
    --buildspec-override "$buildspec" \
    --environment-variables-override \
      "name=MODE,value=$1,type=PLAINTEXT" \
      "name=AZ_HOST,value=$AZ_HOST,type=PLAINTEXT" \
      "name=SCRIPT_B64,value=$script_b64,type=PLAINTEXT" \
      "name=P0,value=${P0:-},type=PLAINTEXT" \
      "name=P1,value=${P1:-},type=PLAINTEXT" \
      "name=LAST_RECEIVED,value=${LAST_RECEIVED:-},type=PLAINTEXT" \
      "name=RDS_CA_B64,value=${RDS_CA_B64:-},type=PLAINTEXT" \
      "name=AZ_SOURCE_HOSTS,value=$AZ_SOURCE_HOSTS,type=PLAINTEXT" \
    --query build.id --output text)
  echo "build: $build_id ($1)"

  while true; do
    status=$(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].buildStatus' --output text)
    [ "$status" != IN_PROGRESS ] && break
    sleep 10
  done

  # 빌드 로그를 그대로 보여 준다 (비밀번호는 CodeBuild 가 *** 로 가린다)
  read -r group stream < <(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].logs.[groupName,streamName]' --output text)
  aws logs get-log-events --log-group-name "$group" --log-stream-name "$stream" --start-from-head --query 'events[].message' --output text | tr '\t' '\n' > /tmp/db-ops.log || true
  cat /tmp/db-ops.log

  echo "db replication ($1): $status"
  [ "$status" = SUCCEEDED ]
}

# replication.sh 가 출력한 "DRVAL 이름=값" 을 읽는다
drval() { sed -n "s/^DRVAL $1=//p" /tmp/db-ops.log | tail -1; }

# DR 기록 (SSM Parameter Store, 문자열). 값이 없으면 빈 문자열
SSM_PREFIX=/$NAMESPACE/dr
ssm_get() { aws ssm get-parameter --name "$SSM_PREFIX/$1" --query Parameter.Value --output text 2>/dev/null || true; }
ssm_put() {
  aws ssm put-parameter --name "$SSM_PREFIX/$1" --type String --value "$2" --overwrite > /dev/null
  echo "SSM $SSM_PREFIX/$1 = $2"
}

case "$MODE" in
  # B3 · B4. Azure 없이 돈다: 복제 종료 · P0 → 스냅샷 → read_only=0 → binlog 보관
  #   state=aws-primary 를 먼저 남겨야 core/aws 가 read_only 를 다시 1 로 만들지 않는다
  promote)
    run_build promote
    [ -n "$(drval last_received)" ] && ssm_put last-received "$(drval last_received)"
    ssm_put p0 "$(drval p0)"
    snap="$NAMESPACE-failover-$(date -u +%Y%m%d%H%M)"
    aws rds create-db-snapshot --db-instance-identifier "$RDS_ID" --db-snapshot-identifier "$snap" > /dev/null
    aws rds wait db-snapshot-available --db-snapshot-identifier "$snap"
    echo "snapshot: $snap"
    ssm_put state aws-primary
    set_read_only 0
    run_build promote-post
    ;;
  reverse-start)
    # Azure 가 RDS 에 SSL 로 붙을 때 쓸 RDS CA (리전 번들, 공개 인증서). CodeBuild 는 인터넷에 못 나가서 여기서 받는다
    region=${AWS_REGION:-ap-northeast-2}
    RDS_CA_B64=$(curl -fsS "https://truststore.pki.rds.amazonaws.com/$region/$region-bundle.pem" | base64 -w0)
    P0=$(ssm_get p0) LAST_RECEIVED=$(ssm_get last-received) RDS_CA_B64=$RDS_CA_B64 run_build reverse-start
    ;;
  # C7. RDS read_only=1 을 먼저 걸고 SQL 을 돈다. 실패하면 RDS 는 read_only=1 그대로다 (런북 롤백 기준)
  cutover)
    set_read_only 1
    run_build cutover
    ssm_put rds-final "$(drval rds_final)"
    ssm_put p1 "$(drval p1)"
    ssm_put state azure-primary
    ;;
  # D. 복제를 거는 동안만 read_only 를 끈다 (binlog 보관 시간 원복에 쓰기가 필요하다)
  rearm)
    set_read_only 0
    trap 'set_read_only 1' EXIT
    P1=$(ssm_get p1) run_build rearm
    ;;
  *)
    run_build "$MODE"
    ;;
esac
