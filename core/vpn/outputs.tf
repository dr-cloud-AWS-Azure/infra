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
