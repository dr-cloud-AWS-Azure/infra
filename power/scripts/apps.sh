#!/usr/bin/env bash
# 클러스터 안의 앱을 모두 내리거나(down) 다시 올리는(up) kubectl 명령을 출력한다
#   비공개 클러스터라 직접 실행하지 않고, 출력한 명령을 power.yml 이 AKS · EKS 안에서 실행한다
#   사용: bash power/scripts/apps.sh down|up
#
#   앱은 Argo CD 가 Git 상태로 되돌리므로 Argo CD 를 먼저 내린다
#   up 은 Argo CD 만 올린다. 나머지는 Argo CD 가 Git 의 replicas 로 복구한다
set -euo pipefail

case "${1:?down 또는 up 을 적는다}" in
  down)
    cat <<'CMD'
kubectl -n argocd scale deployment,statefulset --all --replicas=0
kubectl -n argocd wait --for=delete pod --all --timeout=180s || echo "Argo CD 파드가 이미 없거나 아직 남아 있다"
for ns in monitoring external-secrets azure-alb-system prod prod-petclinic dev-petclinic; do
  kubectl get namespace $ns > /dev/null 2>&1 || continue
  if [ -n "$(kubectl -n $ns get deployment -o name)" ]; then kubectl -n $ns scale deployment --all --replicas=0; fi
done
# Prometheus Operator 는 직접 만든 StatefulSet 의 replicas 변경을 되돌리지 않을 수 있어, 지워서 다시 만들게 한다. 디스크(PVC)는 남는다
if kubectl get namespace monitoring > /dev/null 2>&1; then
  kubectl -n monitoring wait --for=delete pod -l app=kube-prometheus-stack-operator --timeout=120s || echo "Prometheus Operator 파드가 이미 없거나 아직 남아 있다"
  for sts in $(kubectl -n monitoring get statefulset -o name); do
    case $sts in
      */prometheus-*|*/alertmanager-*) kubectl -n monitoring delete $sts ;;
      *) kubectl -n monitoring scale $sts --replicas=0 ;;
    esac
  done
fi
kubectl get pods -A -o wide
kubectl get nodes
CMD
    ;;
  up)
    cat <<'CMD'
kubectl -n argocd scale deployment,statefulset --all --replicas=1
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=9m
kubectl -n argocd get applications
CMD
    ;;
  *)
    echo "알 수 없는 값: $1" >&2
    exit 1
    ;;
esac
