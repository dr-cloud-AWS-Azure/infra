#
# core/azure 는 계층(module)으로 나눈다. 앞 계층의 출력을 뒤 계층이 받는다
#   network ──(VNet · 서브넷)──▶ platform(AKS) · database(MySQL) · vpn  (이후 추가)
#
module "network" {
  source    = "./modules/network"
  namespace = local.namespace

  resource_group_name = data.azurerm_resource_group.this.name
  location            = data.azurerm_resource_group.this.location
  tags                = local.tags
}
