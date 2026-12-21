output "azure_gateway" {
  value = {
    id         = azurerm_virtual_network_gateway.this.id
    public_ips = [for ip in azurerm_public_ip.this : ip.ip_address]
  }
}

output "aws_gateway" {
  value = {
    id                = aws_vpn_gateway.this.id
    vpn_connection_id = aws_vpn_connection.this.id
  }
}

# RDS 에서 복제를 연결할 때 이 이름을 원본 주소로 쓴다
output "mysql_dns" {
  value = {
    name    = aws_route53_record.mysql.fqdn
    records = aws_route53_record.mysql.records
  }
}
