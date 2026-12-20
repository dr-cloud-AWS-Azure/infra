output "network" {
  value = module.network
}

output "platform_aks" {
  value = module.platform.aks
}

output "platform_private_dns_zone" {
  value = module.platform.private_dns_zone
}
