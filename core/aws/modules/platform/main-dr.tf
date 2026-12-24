#
# DR 상태 (SSM Parameter Store)
#   azure-primary: 평상시, RDS 는 복제본(read_only=1) / aws-primary: 장애 전환 중, RDS 가 쓰기 DB(read_only=0)
#   값은 DR 워크플로(bootstrap-DB run.sh)가 바꾼다. 위치 기록(p0 · p1 · last-received)도 같은 경로 아래에 둔다
#
resource "aws_ssm_parameter" "dr_state" {
  name        = "/${local.namespace}/dr/state"
  description = "Which DB takes writes: azure-primary | aws-primary. Changed by DR workflows"
  type        = "String"
  # 비밀이 아니라서 insecure_value 를 쓴다 (value 는 sensitive 라 파라미터 그룹 plan 이 가려진다)
  insecure_value = "azure-primary"

  lifecycle {
    ignore_changes = [insecure_value]
  }
}
