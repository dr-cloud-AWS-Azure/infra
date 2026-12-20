output "vpc" {
  value = {
    id         = aws_vpc.this.id
    cidr_block = aws_vpc.this.cidr_block
  }
}

# 뒤 계층(platform · VPN)이 module.network.subnet["private-a"].id 처럼 이름으로 찾는다
output "subnet" {
  value = {
    (local.public_subnet[0].name) = {
      id             = aws_subnet.public_0.id
      cidr_block     = aws_subnet.public_0.cidr_block
      route_table_id = aws_route_table.public_0.id
    }

    (local.public_subnet[1].name) = {
      id             = aws_subnet.public_1.id
      cidr_block     = aws_subnet.public_1.cidr_block
      route_table_id = aws_route_table.public_1.id
    }

    (local.private_subnet[0].name) = {
      id             = aws_subnet.private_0.id
      cidr_block     = aws_subnet.private_0.cidr_block
      route_table_id = aws_route_table.private_0.id
    }

    (local.private_subnet[1].name) = {
      id             = aws_subnet.private_1.id
      cidr_block     = aws_subnet.private_1.cidr_block
      route_table_id = aws_route_table.private_1.id
    }

    (local.db_subnet[0].name) = {
      id             = aws_subnet.db_0.id
      cidr_block     = aws_subnet.db_0.cidr_block
      route_table_id = aws_route_table.db_0.id
    }

    (local.db_subnet[1].name) = {
      id             = aws_subnet.db_1.id
      cidr_block     = aws_subnet.db_1.cidr_block
      route_table_id = aws_route_table.db_1.id
    }
  }
}

# EKS 를 만드는 platform 계층이 그대로 넣는다
output "kubernetes" {
  value = local.kubernetes
}
