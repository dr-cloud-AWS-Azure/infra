variable "namespace" {
  type = string
}

# true 면 NAT 를 만들지 않는다 (쉬는 동안 비용 절감)
variable "paused" {
  type = bool
}
