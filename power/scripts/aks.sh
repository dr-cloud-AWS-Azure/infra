#!/usr/bin/env bash
# 비공개 AKS 안에서 kubectl 명령을 한 번 실행한다 (az aks command invoke)
#   사용: RESOURCE_GROUP=... CLUSTER=... bash power/scripts/aks.sh '<명령>'
set -euo pipefail

: "${RESOURCE_GROUP:?}" "${CLUSTER:?}"
COMMANDS=${1:?kubectl 명령이 필요하다}

# 노드가 부족하면 명령 파드가 뜨지 못해 전달이 실패할 수 있다. 노드가 생길 때까지 다시 시도한다
for attempt in 1 2 3 4 5; do
  if result=$(az aks command invoke --resource-group "$RESOURCE_GROUP" --name "$CLUSTER" \
    --command "set -e; $COMMANDS" --output json); then
    jq -r '.logs // empty' <<< "$result"

    # 명령이 실패해도 az 는 성공으로 끝나므로 종료 코드를 따로 확인한다
    exit "$(jq -r '.exitCode // 1' <<< "$result")"
  fi

  echo "명령을 전달하지 못했습니다 ($attempt/5)" >&2
  [ "$attempt" = 5 ] || sleep 60
done

exit 1
