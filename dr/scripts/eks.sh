#!/usr/bin/env bash
# 비공개 EKS 에서 kubectl 명령을 한 번 실행하고 출력을 보여 준다 (읽기 전용 확인용)
#   GitHub Actions 러너는 비공개 API 서버에 닿지 않으므로 VPC 안 CodeBuild(core/aws 의 helm 실행기)를 거친다
#   사용: bash dr/scripts/eks.sh '<kubectl 명령들>'   (예: 'kubectl -n prod get pods')
set -euo pipefail

NAMESPACE=${NAMESPACE:-failover-dr}
PROJECT=${PROJECT:-$NAMESPACE-cb-eks-helm}
CLUSTER=${CLUSTER:-$NAMESPACE-eks-main}
COMMANDS=${1:?kubectl 명령이 필요하다}

cmd_b64=$(printf '%s\n' "$COMMANDS" | base64 -w0)

# kubectl 은 클러스터 버전에 맞춘 EKS 배포본을 받는다
buildspec=$(cat <<SPEC
version: 0.2
phases:
  install:
    commands:
      - curl -sSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/\$(curl -sSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && chmod +x /usr/local/bin/kubectl
  build:
    commands:
      - aws eks update-kubeconfig --name $CLUSTER > /dev/null
      - echo "\$CMD_B64" | base64 -d > /tmp/cmd.sh
      - bash -e /tmp/cmd.sh
SPEC
)

build_id=$(aws codebuild start-build --project-name "$PROJECT" \
  --buildspec-override "$buildspec" \
  --environment-variables-override "name=CMD_B64,value=$cmd_b64,type=PLAINTEXT" \
  --query build.id --output text)
echo "build: $build_id"

while true; do
  status=$(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].buildStatus' --output text)
  [ "$status" != IN_PROGRESS ] && break
  sleep 10
done

read -r group stream < <(aws codebuild batch-get-builds --ids "$build_id" --query 'builds[0].logs.[groupName,streamName]' --output text)
aws logs get-log-events --log-group-name "$group" --log-stream-name "$stream" --start-from-head \
  --query 'events[].message' --output text | tr '\t' '\n' | sed -n '/cmd.sh/,$p' || true

echo "eks: $status"
[ "$status" = SUCCEEDED ]
