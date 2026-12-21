output "network" {
  value = module.network
}

output "platform_eks" {
  value = module.platform.eks
}

output "platform_rds" {
  value = module.platform.rds
}
