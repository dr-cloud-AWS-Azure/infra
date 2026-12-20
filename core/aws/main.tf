#
# core/aws 는 계층(module)으로 나눈다. 앞 계층의 출력을 뒤 계층이 받는다
#   network ──(VPC · 서브넷)──▶ platform(RDS)   (EKS · vpn 은 이후 추가)
#
module "network" {
  source    = "./modules/network"
  namespace = local.namespace
}

module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  rds_vpc_id     = module.network.vpc.id
  rds_subnet_ids = [module.network.subnet["db-a"].id, module.network.subnet["db-c"].id]

  rds_client_cidrs = {
    private-a = module.network.subnet["private-a"].cidr_block
    private-c = module.network.subnet["private-c"].cidr_block
  }

  rds_replication_source_cidr = local.infra.azure.mysql_cidr
}
