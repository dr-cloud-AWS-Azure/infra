#!/usr/bin/env bash
# replication.sh 를 VPC 안 CodeBuild(DB 작업 실행기)에서 한 번 실행한다
#   GitHub Actions 러너는 비공개 RDS · Azure MySQL 에 닿지 않으므로 CodeBuild 를 거친다
#   사용: MODE=status|connect|reset bash bootstrap-DB/scripts/run.sh
set -euo pipefail
cd "$(dirname "$0")"

NAMESPACE=${NAMESPACE:-failover-dr}
PROJECT=${PROJECT:-$NAMESPACE-cb-db-ops}
MODE=${MODE:-status}
AZ_HOST=${AZ_HOST:-$NAMESPACE-mysql-main.mysql.database.azure.com}

script_b64=$(base64 -w0 replication.sh)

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
phases:
  build:
    commands:
      - echo "\$SCRIPT_B64" | base64 -d > /tmp/replication.sh
      - bash /tmp/replication.sh "\$MODE"
SPEC
)

build_id=$(aws codebuild start-build --project-name "$PROJECT" \
  --buildspec-override "$buildspec" \
  --environment-variables-override \
    "name=MODE,value=$MODE,type=PLAINTEXT" \
    "name=AZ_HOST,value=$AZ_HOST,type=PLAINTEXT" \
    "name=SCRIPT_B64,value=$script_b64,type=PLAINTEXT" \
  --query build.id --output text)
echo "build: $build_id ($MODE)"

while true; do
  status=$(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].buildStatus' --output text)
  [ "$status" != IN_PROGRESS ] && break
  sleep 10
done

# 빌드 로그를 그대로 보여 준다 (비밀번호는 CodeBuild 가 *** 로 가린다)
read -r group stream < <(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].logs.[groupName,streamName]' --output text)
aws logs get-log-events --log-group-name "$group" --log-stream-name "$stream" --start-from-head --query 'events[].message' --output text | tr '\t' '\n' || true

echo "db replication ($MODE): $status"
[ "$status" = SUCCEEDED ]
