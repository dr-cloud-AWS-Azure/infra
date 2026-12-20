#
# core/aws 는 계층(module)으로 나눈다. 앞 계층의 출력을 뒤 계층이 받는다
#   network ──(VPC · 서브넷)──▶ platform(EKS · RDS)   (platform · vpn 은 이후 추가)
#
module "network" {
  source    = "./modules/network"
  namespace = local.namespace
}
