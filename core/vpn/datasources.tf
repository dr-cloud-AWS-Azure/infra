#
# core/azure 가 만든 것
#
data "azurerm_resource_group" "this" {
  name = local.resource_group_name
}

data "azurerm_subnet" "gateway" {
  name                 = local.infra.azure.subnet_name
  virtual_network_name = local.infra.azure.vnet_name
  resource_group_name  = data.azurerm_resource_group.this.name
}

#
# core/aws 가 만든 것
#
data "aws_vpc" "this" {
  tags = {
    Name = local.infra.aws.vpc_name
  }
}

data "aws_route_table" "this" {
  for_each = toset(local.infra.aws.subnets)

  vpc_id = data.aws_vpc.this.id

  tags = {
    Name = "${local.namespace}-rtb-${each.key}"
  }
}
