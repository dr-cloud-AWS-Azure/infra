#!/usr/bin/env bash
# 비공개 EKS 안에서 helm upgrade --install 을 한 번 실행한다 (main-argocd.tf 가 환경 변수를 넘긴다)
#   GitHub Actions 러너는 비공개 API 서버에 닿지 않으므로, VPC 안의 CodeBuild(core/aws 의 helm 실행기)를 거친다
set -euo pipefail

# values 파일은 base64 로 넘겨 빌드 안에서 파일로 되돌린다
values_b64=$(base64 -w0 "$VALUES_FILE")

# helm 은 받은 파일의 체크섬을 확인한 뒤 쓴다
buildspec=$(cat <<SPEC
version: 0.2
phases:
  install:
    commands:
      - curl -sSLo helm.tar.gz https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz
      - echo "${HELM_SHA256}  helm.tar.gz" | sha256sum -c -
      - tar -xzf helm.tar.gz && mv linux-amd64/helm /usr/local/bin/helm
  build:
    commands:
      - aws eks update-kubeconfig --name \$CLUSTER
      - echo "\$VALUES_B64" | base64 -d > values.yaml
      - helm upgrade --install ${RELEASE} ${CHART} --repo ${REPOSITORY} --version ${CHART_VERSION} --namespace ${NAMESPACE} --create-namespace --values values.yaml --timeout 10m --wait
SPEC
)

build_id=$(aws codebuild start-build --project-name "$PROJECT" \
  --buildspec-override "$buildspec" \
  --environment-variables-override "name=VALUES_B64,value=$values_b64,type=PLAINTEXT" \
  --query build.id --output text)
echo "build: $build_id"

# 노드가 자동으로 생기기까지 시간이 걸린다. 빌드가 끝날 때까지 기다린다 (프로젝트 제한 시간 30분)
while true; do
  status=$(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].buildStatus' --output text)
  [ "$status" != IN_PROGRESS ] && break
  sleep 15
done

# 빌드 로그를 그대로 보여 준다
read -r group stream < <(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].logs.[groupName,streamName]' --output text)
aws logs get-log-events --log-group-name "$group" --log-stream-name "$stream" --start-from-head --query 'events[].message' --output text | tr '\t' '\n' || true

echo "helm ($RELEASE): $status"
[ "$status" = SUCCEEDED ]
