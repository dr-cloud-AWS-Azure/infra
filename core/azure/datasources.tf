# 프로젝트 리소스 그룹 (global 이 만든다). 새로 만들지 않고 조회해서 모든 계층이 같이 쓴다
data "azurerm_resource_group" "this" {
  name = local.resource_group_name
}
