#!/usr/bin/env bash
# RDS · Azure MySQL 을 멈추거나 시작하고 끝날 때까지 기다린다. 이미 원하는 상태면 아무것도 하지 않는다
#   사용: bash power/scripts/db.sh rds|mysql stop|start
set -euo pipefail

NAMESPACE=${NAMESPACE:-failover-dr}
DB=${1:?rds 또는 mysql} ACTION=${2:?stop 또는 start}

case "$DB" in
  rds)
    state() { aws rds describe-db-instances --db-instance-identifier "$NAMESPACE-rds-main" --query 'DBInstances[0].DBInstanceStatus' --output text; }
    run() { aws rds "$ACTION-db-instance" --db-instance-identifier "$NAMESPACE-rds-main" > /dev/null; }
    on=available off=stopped
    ;;
  mysql)
    : "${RESOURCE_GROUP:?}"
    state() { az mysql flexible-server show -g "$RESOURCE_GROUP" -n "$NAMESPACE-mysql-main" --query state -o tsv; }
    run() { az mysql flexible-server "$ACTION" -g "$RESOURCE_GROUP" -n "$NAMESPACE-mysql-main" > /dev/null; }
    on=Ready off=Stopped
    ;;
  *) echo "알 수 없는 DB: $DB" >&2; exit 1 ;;
esac

case "$ACTION" in
  start) from=$off want=$on ;;
  stop)  from=$on want=$off ;;
  *) echo "알 수 없는 동작: $ACTION" >&2; exit 1 ;;
esac

# 백업 · 이전 요청이 진행 중이면 끝난 뒤에 요청한다 (최대 30분)
requested=""
for _ in $(seq 1 120); do
  now=$(state)
  if [ "$now" = "$want" ]; then echo "$DB: $now"; exit 0; fi
  if [ "$now" = "$from" ] && [ -z "$requested" ]; then
    echo "$DB: $now → $ACTION"
    run
    requested=1
  fi
  sleep 15
done

echo "::error::$DB 가 $want 가 되지 않았다 (지금 $now)"
exit 1
