#
# core/azure 는 계층(module)으로 나눈다. 앞 계층의 출력을 뒤 계층이 받는다
#   network ──(VNet · 서브넷)──▶ platform(AKS · AGC · MySQL · Key Vault)
# AWS 와 잇는 VPN 은 core/vpn 스택에 있다
#
module "network" {
  source    = "./modules/network"
  namespace = local.namespace

  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location
  tags                = local.tags
}

module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location
  tags                = local.tags

  aks_identity_id = data.azurerm_user_assigned_identity.apply.id
  aks_acr_id      = data.azurerm_container_registry.this.id
  aks_network     = module.network.kubernetes

  aks_subnet_ids = {
    apiserver = module.network.subnet["aks-apiserver"].id
    system    = module.network.subnet["aks-system"].id
    user      = module.network.subnet["aks-user"].id
  }

  aks_access_admin_principal_ids = {
    github-actions-apply = data.azurerm_user_assigned_identity.apply.principal_id
  }

  agc_subnet_id = module.network.subnet["appgw"].id
  paused        = var.paused

  mysql_subnet_id = module.network.subnet["mysql"].id
  mysql_vnet_id   = module.network.vnet.id

  key_vault_tenant_id = data.azurerm_user_assigned_identity.apply.tenant_id
}
