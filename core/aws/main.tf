#
# core/aws 는 계층(module)으로 나눈다. 앞 계층의 출력을 뒤 계층이 받는다
#   network ──(VPC · 서브넷)──▶ platform(EKS · RDS)
# Azure 와 잇는 VPN 은 core/vpn 스택에 있다
#
module "network" {
  source    = "./modules/network"
  namespace = local.namespace

  paused = var.paused
}

module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  eks_vpc_id       = module.network.vpc.id
  eks_subnet_ids   = [module.network.subnet["private-a"].id, module.network.subnet["private-c"].id]
  eks_service_cidr = module.network.kubernetes.service_cidr
  eks_access       = local.infra.eks.access

  rds_vpc_id     = module.network.vpc.id
  rds_subnet_ids = [module.network.subnet["db-a"].id, module.network.subnet["db-c"].id]

  rds_client_cidrs = {
    private-a = module.network.subnet["private-a"].cidr_block
    private-c = module.network.subnet["private-c"].cidr_block
  }

  rds_replication_source_cidr = local.infra.azure.mysql_cidr

  jump_target_cidrs = {
    eks   = module.network.vpc.cidr_block
    azure = local.infra.azure.vnet_cidr
  }
}
