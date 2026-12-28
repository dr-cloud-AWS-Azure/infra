# true 면 쉬는 상태. 정지 기능이 없는 AGC 서브넷 연결을 지운다 (power 워크플로가 TF_VAR_paused 로 넘긴다)
variable "paused" {
  type    = bool
  default = false
}
