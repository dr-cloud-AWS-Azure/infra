# power

작업할 때만 리소스를 켜 두려고 쓴다. GitHub Actions → **power** → `off` 또는 `on` 을 고른다.

| 리소스 | off (short) | off (long) | 비고 |
| --- | --- | --- | --- |
| AKS · EKS 앱 | 0 으로 내림 | 0 으로 내림 | 앱 노드는 클러스터가 스스로 줄인다. 디스크(PVC)는 남는다 |
| Azure MySQL · RDS | 정지 | 정지 | 스토리지 요금은 계속 나온다 |
| 점프 서버 | 정지 | 정지 | |
| VPN (`core/vpn` 스택) | 그대로 | 삭제 | 다시 만드는 데 30분 이상 걸린다 |
| NAT | 그대로 | 삭제 | 다시 만들면 공인 IP 가 바뀐다 |
| AGC 서브넷 연결 | 그대로 | 삭제 | Frontend 를 남겨 접속 주소는 그대로다 |

끌 수 없는 것: AKS Automatic · EKS 의 클러스터 요금, AKS 가 직접 관리하는 시스템 노드, ACR, AGC 기본 요금.
AKS Automatic 은 정지(`az aks stop`)를 지원하지 않는다.

## 주의

- RDS 는 7일, Azure MySQL 은 30일이 지나면 저절로 켜진다. 더 오래 쉬면 `off` 를 다시 실행한다
- binlog 는 5일만 보관한다. 5일 넘게 꺼 두면 켤 때 밀린 복제 기록이 지워져 복제가 이어지지 않을 수 있다. 그때는 `db replication` 의 `reset` 후 `connect` 로 다시 건다
- 꺼 둔 동안에는 infra main 에 병합하지 않는다. core/azure 는 Azure MySQL 이 켜져 있어야 plan · apply 되고, `long` 으로 지운 NAT · AGC 연결도 다시 만들어진다
- DR 전환 중(SSM `/failover-dr/dr/state` 가 `aws-primary`)에는 실행되지 않는다
- `on` 은 마지막에 Azure MySQL → RDS 복제를 확인한다. 실패하면 `db replication` 의 `repoint` 를 실행한다
- 끄는 동안 Prometheus 가 멈추므로 알림도 오지 않는다. 한쪽 클러스터가 먼저 내려가는 몇 분 동안은 장애 알림이 올 수 있다
