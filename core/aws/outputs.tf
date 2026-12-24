output "network" {
  value = module.network
}

output "platform_eks" {
  value = module.platform.eks
}

output "platform_rds" {
  value = module.platform.rds
}

output "platform_external_secrets" {
  value = module.platform.external_secrets
}

output "platform_db_ops" {
  value = module.platform.db_ops
}

output "platform_jump" {
  value = module.platform.jump
}
