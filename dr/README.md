# dr

Azure(Active) 장애 때 AWS(DR)로 전환하고(Failover), Azure 가 돌아오면 되돌리는(Failback) 수동 워크플로를 둔다.
절차의 기준은 노션/Claude Docs 의 **DR 전환·복귀 런북**이다. 워크플로 job 이름 옆의 B1 · C5 같은 번호가 런북 단계다.

## 구성

| 무엇 | 어디 |
| --- | --- |
| 전환 (런북 B) | `.github/workflows/dr.failover.yml` |
| 복귀 (런북 C · D) | `.github/workflows/dr.failback.yml` (단계별 실행) |
| k8s values PR 열기 | `dr/scripts/k8s-pr.sh` |
| 비공개 EKS 에서 kubectl 실행 | `dr/scripts/eks.sh` (core/aws 의 helm 실행기 CodeBuild) |
| DB 작업 (promote · reverse-start · reverse-status · verify · cutover · rearm) | `bootstrap-DB/scripts/run.sh` 의 모드 |

## 원칙

- **수동으로만 시작한다.** 자동 전환은 오탐 · 데이터 손실 위험이 크다
- **Azure 가 죽어도 전환이 돈다.** 전환 경로는 AWS OIDC · S3 state · VPC 안 CodeBuild 만 쓴다. Azure 는 펜싱 단계에서만 시도하고, 닿지 않아도 멈추지 않는다
- **앱 상태는 Git 으로 바꾼다.** replicas · Gateway · READ_ONLY 를 kubectl 로 바꾸면 Argo CD selfHeal 이 되돌린다. 워크플로가 k8s PR 을 열고, 사람이 병합한다 (병합 = 운영 반영)
- **쓰기 DB 는 언제나 하나다.** 한쪽 read_only 를 먼저 걸고 다른 쪽을 연다
- 전환 · 복귀는 concurrency group `dr` 로 한 번에 하나만 돈다

## 승인

environment `dr` (승인자 goungbast251, main 만) 이 붙은 job 은 승인해야 시작된다. GitHub 알림 → 실행 화면 **Review deployments → Approve**.

| 워크플로 | 승인하는 곳 | 승인 전에 할 일 |
| --- | --- | --- |
| failover | declare (B1) | 장애 확인, 전환 결정 |
| failover | smoke (B6) | k8s PR 병합 (AWS 앱 기동 · Gateway 켜기 · Azure 앱 0) |
| failback fence | approve | Azure 가 살아남. AKS 앱 0 · MySQL 중지로 다시 막는다 |
| failback prepare | approve | Azure 정상화 확인 (C1). 펜싱 기록 · AKS 앱 0 이 아니면 멈춘다 |
| failback cutover | approve (C7) | AWS 앱 0 PR 병합 (다운타임 시작) |
| failback restore | aks-smoke (C8) | Azure 앱 다시 켜기 PR 병합 |
| failback rearm | approve (D) | C8 · C9 끝 |

## 복귀 순서

(전환 때 펜싱이 안 됐으면 Azure 가 살아나는 즉시 `fence`) → `prepare` → `status`(지연 0 이 15분 이상 될 때까지 반복) → `read-only` PR 병합 → `verify` → `cutover` → `restore` → DNS → `standby` PR 병합 → `rearm`

## GitHub 설정 (infra 레포)

| 종류 | 이름 | 값 |
| --- | --- | --- |
| Variable | `K8S_BOT_APP_ID` | k8s PR 을 여는 GitHub App (failover-k8s-bot) ID |
| Secret | `K8S_BOT_PRIVATE_KEY` | 위 App 의 private key. App 권한: k8s Contents · Pull requests 쓰기 |
| Variable | `DR_AWS_REPLICAS` | 전환 때 AWS web · was replicas (없으면 1, Azure prod 와 같게) |
| Variable | `DR_DOMAIN` | 서비스 도메인. 정해지면 DNS 전환 단계를 채운다 (지금은 비어 있음) |
| Environment | `dr` | 필수 승인자 goungbast251, 배포 브랜치 main |

## 주의

- 전환 훈련 전에 `power` 워크플로로 `on` 을 실행하고 복제가 정상인지 확인한다. 꺼진 상태에서는 전환할 수 없다
- DR 중에는 infra main 병합을 멈춘다 (core/aws 가 SSM `state` 를 읽어 read_only 를 맞추지만, 다른 변경이 섞이지 않게)
- 상태는 SSM Parameter Store `/failover-dr/dr/` 아래에 둔다
  - `fenced`: 전환 때 Azure 를 막았는지 (워크플로가 쓴다). `false` 면 Azure 가 살아날 때 두 DB 가 갈라질 수 있다 → `fence` 단계
  - `state` (azure-primary · aws-primary), `p0` · `p1` · `last-received`: bootstrap-DB 가 쓴다. core/aws 가 `state` 를 읽어 RDS read_only 를 정한다
- Azure 쪽에만 있는 쓰기(펜싱 전 · 펜싱 실패 중)는 prepare 의 reverse-start 가 `last-received` 와 Azure binlog 끝을 비교해 찾는다. 다르면 멈추고 승인자가 버릴지 넣을지 정한다
