#
# Application Gateway for Containers
#   AKS 앞단 L7 로드밸런서. 라우팅 규칙은 ALB Controller 가 k8s Gateway · HTTPRoute 를 보고 채운다
#
resource "azurerm_application_load_balancer" "this" {
  name                = "${local.namespace}-agc-${local.agc.name}"
  resource_group_name = local.resource_group_name
  location            = local.location

  tags = local.tags
}

# AGC 가 트래픽을 보낼 VNet (위임한 서브넷)
resource "azurerm_application_load_balancer_subnet_association" "this" {
  name                         = "${local.namespace}-agc-assoc-${local.agc.name}"
  application_load_balancer_id = azurerm_application_load_balancer.this.id
  subnet_id                    = local.agc.subnet_id

  tags = local.tags
}

# 외부 입구. Azure 가 정한 고정 FQDN 을 받는다 (도메인은 이 FQDN 을 CNAME 으로 가리킨다)
resource "azurerm_application_load_balancer_frontend" "this" {
  for_each = local.agc.frontend

  name                         = "${local.namespace}-agc-fe-${each.value.name}"
  application_load_balancer_id = azurerm_application_load_balancer.this.id

  tags = local.tags
}

#
# ALB Controller 관리 ID
#   AKS 의 ALB Controller 서비스 계정이 이 관리 ID 로 로그인한다 (비밀번호 없이 OIDC 토큰으로)
#
resource "azurerm_user_assigned_identity" "alb_controller" {
  name                = "${local.namespace}-id-${local.alb_controller.name}"
  resource_group_name = local.resource_group_name
  location            = local.location

  tags = local.tags
}

resource "azurerm_federated_identity_credential" "alb_controller" {
  name                      = "aks-${local.alb_controller.service_account}"
  user_assigned_identity_id = azurerm_user_assigned_identity.alb_controller.id

  issuer   = local.alb_controller.oidc_issuer_url
  subject  = "system:serviceaccount:${local.alb_controller.namespace}:${local.alb_controller.service_account}"
  audience = ["api://AzureADTokenExchange"]
}

data "azurerm_resource_group" "aks_node" {
  name = local.alb_controller.node_resource_group_name
}

# 권한은 필요한 곳에만 준다
#   AGC 설정 바꾸기: 이 AGC 하나 / 서브넷 연결(join): AGC 서브넷 하나 / 노드 리소스 그룹: 읽기만
resource "azurerm_role_assignment" "alb_controller" {
  for_each = {
    agc    = { scope = azurerm_application_load_balancer.this.id, role = "AppGw for Containers Configuration Manager" }
    subnet = { scope = local.agc.subnet_id, role = "Network Contributor" }
    node   = { scope = data.azurerm_resource_group.aks_node.id, role = "Reader" }
  }

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.alb_controller.principal_id
  principal_type       = "ServicePrincipal"
}
