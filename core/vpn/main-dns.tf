#
# AWS 에서 Azure MySQL 이름 찾기
#   Azure MySQL 이름(<서버>.mysql.database.azure.com)은 Azure 안에서만 사설 IP 로 풀린다
#   이 이름 하나만 AWS VPC 안에서 보이는 비공개 영역으로 만들어 같은 사설 IP 를 돌려준다
#   (Route 53 Resolver 와 Azure DNS Private Resolver 를 잇는 방법보다 훨씬 싸다. 복제에 필요한 이름이 이것 하나뿐이다)
#
resource "aws_route53_zone" "mysql" {
  name    = "${local.infra.azure.mysql_name}.mysql.database.azure.com"
  comment = "Azure MySQL (복제 원본) 사설 주소. VPN 으로 접속한다"

  vpc {
    vpc_id = data.aws_vpc.this.id
  }
}

resource "aws_route53_record" "mysql" {
  zone_id = aws_route53_zone.mysql.zone_id
  name    = aws_route53_zone.mysql.name
  type    = "A"
  ttl     = 60
  records = data.azurerm_private_dns_a_record.mysql.records
}
