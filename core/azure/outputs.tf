output "network" {
  value = module.network
}

output "platform_aks" {
  value = module.platform.aks
}

output "platform_mysql" {
  value = module.platform.mysql
}

output "platform_key_vault" {
  value = module.platform.key_vault
}

output "platform_private_dns_zone" {
  value = module.platform.private_dns_zone
}

output "platform_external_secrets" {
  value = module.platform.external_secrets
}

output "platform_agc" {
  value = module.platform.agc
}
