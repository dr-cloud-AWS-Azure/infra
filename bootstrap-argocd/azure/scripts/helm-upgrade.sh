#!/usr/bin/env bash
# 비공개 AKS 안에서 helm upgrade --install 을 한 번 실행한다 (main-argocd.tf 가 환경 변수를 넘긴다)
set -euo pipefail

# command invoke 는 현재 디렉터리의 파일만 첨부할 수 있다
cd "$(dirname "$VALUES_FILE")"
values=$(basename "$VALUES_FILE")

helm_command="helm upgrade --install $RELEASE $CHART --repo $REPOSITORY --version $CHART_VERSION"
helm_command+=" --namespace $NAMESPACE --create-namespace --values $values --timeout 10m"

# 새 클러스터에는 명령을 실행할 노드가 아직 없을 수 있다. 노드가 자동으로 생길 때까지 명령 전달을 다시 시도한다
for attempt in 1 2 3 4 5; do
  if result=$(az aks command invoke --resource-group "$RESOURCE_GROUP" --name "$CLUSTER" \
    --command "$helm_command" --file "$values" --output json); then
    jq -r '.logs // empty' <<< "$result"

    # helm 이 실패해도 az 는 성공으로 끝나므로 명령의 종료 코드를 따로 확인한다
    exit_code=$(jq -r '.exitCode // 1' <<< "$result")
    [ "$exit_code" = 0 ] || echo "helm 실패 (exit $exit_code)" >&2
    exit "$exit_code"
  fi

  echo "명령을 전달하지 못했습니다 ($attempt/5)" >&2
  [ "$attempt" = 5 ] || sleep 60
done

exit 1
