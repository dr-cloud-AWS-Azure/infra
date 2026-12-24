#!/usr/bin/env bash
# k8s 저장소 values 를 바꾼 PR 을 연다 (DR 전환 · 복귀에서 앱 replicas · Gateway · 읽기 전용을 바꿀 때)
#   kubectl 로 바꾸면 Argo CD selfHeal 이 되돌리므로, 바뀐 상태는 항상 Git(k8s main)에 남긴다
#   병합은 사람이 한다 (main 병합 = 운영 반영). 이 스크립트는 PR 만 연다
#
#   사용: K8S_DIR=<k8s 체크아웃> BRANCH=dr/<이름> TITLE="..." bash dr/scripts/k8s-pr.sh <파일>=<yq 식> ...
#   예:  ... k8s-pr.sh 'apps/petclinic/values-aws-prod.yaml=.web.replicas = 1 | .was.replicas = 1'
#   필요한 환경 변수: GH_TOKEN (k8s 에 Contents · Pull requests 쓰기 권한이 있는 GitHub App 토큰)
set -euo pipefail

: "${K8S_DIR:?}" "${BRANCH:?}" "${TITLE:?}" "${GH_TOKEN:?}"
BODY=${BODY:-}

cd "$K8S_DIR"
git switch -c "$BRANCH"

# 인자마다 파일 하나에 yq 식 하나를 적용한다
for arg in "$@"; do
  file=${arg%%=*}
  expr=${arg#*=}
  [ -f "$file" ] || { echo "::error::$file 없음"; exit 1; }
  yq -i "$expr" "$file"
  echo "$file: $expr"
done

if git diff --quiet; then
  echo "바뀐 것이 없다 (이미 원하는 값). PR 을 열지 않는다"
  echo "url=" >> "${GITHUB_OUTPUT:-/dev/null}"
  exit 0
fi
git diff

git config user.name "failover-k8s-bot[bot]"
git config user.email "failover-k8s-bot[bot]@users.noreply.github.com"
git commit -qam "$TITLE"
git push -q origin "HEAD:$BRANCH"

url=$(gh pr create --base main --head "$BRANCH" --title "$TITLE" --body "$BODY")
echo "PR: $url"
echo "url=$url" >> "${GITHUB_OUTPUT:-/dev/null}"
