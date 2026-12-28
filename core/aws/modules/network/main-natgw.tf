# EIP 는 AWS 가 가용 영역마다 자동으로 붙인다
# 쉬는 동안(paused)에는 지운다. NAT 는 정지 기능이 없어 있는 동안 계속 과금된다
resource "aws_nat_gateway" "this" {
  count = var.paused ? 0 : 1

  vpc_id            = aws_vpc.this.id
  availability_mode = "regional"

  tags = {
    Name = "${local.namespace}-natgw-${local.natgw.name}"
  }

  # 인터넷 게이트웨이가 있어야 밖으로 나갈 수 있다
  depends_on = [aws_internet_gateway.this]
}
