# bootstrap-DB

Azure Database for MySQL(원본) → Amazon RDS(DR 복제본) 의 binlog 복제를 거는 일회성 스크립트를 둔다.
SQL 을 실행하는 단계라 Terraform 리소스로 만들지 않고, CI(infra check · plan · deploy) 대상도 아니다.

## 구성

| 무엇 | 어디 |
| --- | --- |
| 스크립트 (connect · repoint · status · reset · exporter, DR 모드) | `scripts/replication.sh` |
| CodeBuild 실행 · 로그 출력 | `scripts/run.sh` |
| 수동 실행 워크플로 | `.github/workflows/db.replication.yml` |
| 실행기 CodeBuild `failover-dr-cb-db-ops`, 복제 계정 비밀번호 `failover-dr/ops/mysql-repl` | core/aws (Terraform) |
| Azure 관리자 · 앱 비밀번호 사본 `failover-dr/ops/azure-*` | core/azure (Terraform, Key Vault 와 같은 값) |

GitHub Actions 러너는 비공개 RDS · Azure MySQL 에 닿지 않는다. SQL 은 VPC 사설 서브넷의 CodeBuild 에서 돈다.
CodeBuild 는 RDS 와, VPN 너머 Azure MySQL(Route 53 비공개 영역이 172.20.4.4 로 풀어 준다) 둘 다 닿는다.

## connect 순서

1. 확인: 두 DB 접속, RDS 에 복제 · petclinic 데이터베이스가 없는지
2. Azure 계정: 복제 계정 `repl` (REQUIRE SSL), 앱 계정 `petclinic` · `petclinic_dev`
3. 덤프: `mysqldump --single-transaction --source-data=2` (시작 순간만 쓰기를 잠깐 잠그고 binlog 위치를 남긴다)
4. RDS 로 넣기
5. RDS 앱 계정 `petclinic` (Secrets Manager `failover-dr/k8s/petclinic-db-prod` 비밀번호)
6. `mysql.rds_set_external_source(<Azure MySQL IP>, ..., ssl_encryption=1)` → `mysql.rds_start_replication`
   - RDS 는 VPC 의 Route 53 비공개 영역을 쓰지 않아 Azure MySQL 이름을 풀지 못한다 (`Unknown MySQL server host`). CodeBuild 가 이름을 IP 로 풀어 넘긴다
   - Azure MySQL IP 가 바뀌면(서버 재생성 등) `repoint` 로 이어서 다시 건다
7. 확인: 복제 스레드 Yes, Azure 에 쓴 테스트 행이 RDS 에 보이는지

## 실행

GitHub Actions → db replication → mode 선택 (connect · reset 은 confirm 에 mode 를 한 번 더 적는다).
로컬에서는 쓰기 권한 AWS 로그인 후 `MODE=status bash bootstrap-DB/scripts/run.sh`.

## 되돌리기

`reset`: RDS 복제를 끊고(`rds_stop_replication`, `rds_reset_external_source`) RDS 의 petclinic 데이터베이스 · 앱 계정을 지운다.
Azure 쪽 계정은 그대로 둔다.

## RDS read_only

평상시 RDS 는 파라미터 그룹에서 `read_only = 1` 이다 (core/aws). 복제 스레드는 영향을 받지 않고, `status` · `repoint` 도 그대로 돈다.
`connect` · `reset` 은 RDS 에 데이터베이스 · 계정을 만들거나 지우므로, 다시 실행하려면 먼저 core/aws 에서 read_only 를 0 으로 바꿔 배포한다.

## exporter (RDS 복제 감시 계정)

관측성(mysqld_exporter)이 RDS 복제 지연을 읽는 계정 `exporter` 를 RDS 에 만든다.
권한은 `PROCESS`, `REPLICATION CLIENT`, `performance_schema` 읽기뿐이고, 동시 접속은 3개로 묶는다.

- Azure 에서 만들어 복제로 넘길 수 없다. 복제 필터(`replicate-wild-do-table = petclinic.%,petclinic_dev.%`)에 mysql 데이터베이스가 없어 계정 문장은 RDS 로 넘어가지 않는다
- 비밀번호는 core/aws 가 만든다 (Secrets Manager `failover-dr/k8s/mysql-exporter-rds`, External Secrets 가 읽는다)
- `run.sh` 가 빌드 앞뒤로 RDS read_only 를 0 → 1 로 바꾼다. 그동안(1~2분) 복제는 계속 들어오고, 앱은 아직 RDS 에 쓰지 않는다
- 비밀번호를 바꾸면(core/aws `exporter_secret.password_version`) 이 모드를 다시 돌린다

## DR 모드 (런북 B · C · D)

`dr.failover` · `dr.failback` 워크플로가 `MODE=<mode> bash bootstrap-DB/scripts/run.sh` 로 부른다.
SQL 은 CodeBuild 에서, RDS read_only · 스냅샷 · SSM 기록은 run.sh(러너)에서 한다. 기록은 SSM `/failover-dr/dr/` 아래에 둔다.

| mode | 런북 | 하는 일 | 남기는 기록 |
| --- | --- | --- | --- |
| `promote` | B3 · B4 | RDS 복제 종료 → 스냅샷 → `state=aws-primary` → read_only=0 → binlog 보관 168시간. Azure 없이 돈다 | `last-received`, `p0`, `state` |
| `reverse-start` | C1 · C3 | 꼬리 데이터 확인(아래) → RDS 복제 계정(172.20.4.%) → Azure 가 P0 부터 RDS 를 따라간다 | |
| `reverse-status` | C4 | Azure 복제 지연, RDS binlog 위치 | |
| `verify` | C6 | 세션 테이블(`spring_session*`)을 뺀 테이블 목록 · 행 수 · 체크섬 일치, AUTO_INCREMENT Azure ≥ RDS. 다르면 실패 | |
| `cutover` | C7 | RDS read_only=1 → 앱 세션 종료 → Azure 가 RDS 최종 위치까지 받았는지 → 역복제 종료 → `state=azure-primary` | `rds-final`, `p1`, `state` |
| `rearm` | D | RDS 가 P1 부터 Azure 를 다시 따라간다, binlog 보관 원복, 테스트 행 확인 (이 동안만 read_only=0) | |

- **read_only 와 Terraform**: core/aws 는 read_only 를 SSM `state` 로 정한다 (`aws-primary` 면 0). DR 중에 core/aws 를 apply 해도 쓰기가 막히지 않는다
- **꼬리 데이터**: 위치만 비교하지 않는다. MySQL 을 껐다 켜면 binlog 파일이 새로 열리고, Azure 가 mysql 데이터베이스에 자체 기록을 남겨 위치가 늘 앞서 있다. `last-received` 뒤 binlog 이벤트에서 앱 데이터베이스(petclinic, petclinic_dev) 쓰기만 세고, 하나라도 있으면 멈춘다
- **역방향 복제 경로**: Azure MySQL(172.20.4.0/24) → RDS 3306 은 core/aws 보안 그룹이 연다. 복제 계정은 reverse-start 가 만든다
- **펜싱 · 스냅샷(C2) · Azure MySQL start · 앱 0 확인**은 워크플로가 한다
