variable "namespace" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "tags" {
  type = map(string)
}

#
# aks variables
#

# 클러스터가 쓰는 관리 ID. 직접 만든 VNet · 사설 DNS 영역을 다룰 권한이 있어야 한다
variable "aks_identity_id" {
  type = string
}

# 서비스 · 파드 대역 (network 계층이 정한다)
variable "aks_network" {
  type = object({
    service_cidr   = string
    dns_service_ip = string
    pod_cidr       = string
  })
}

variable "aks_subnet_ids" {
  type = object({
    apiserver = string
    system    = string
    user      = string
  })
}

# 이미지를 pull 할 ACR (shared 가 만든다)
variable "aks_acr_id" {
  type = string
}

# 클러스터 관리자로 지정할 관리 ID 의 principal ID. key 는 구분용 이름이다
variable "aks_access_admin_principal_ids" {
  type = map(string)
}

#
# agc variables
#

# Application Gateway for Containers 에 위임한 서브넷
variable "agc_subnet_id" {
  type = string
}

#
# mysql variables
#

# MySQL 에 위임한 서브넷
variable "mysql_subnet_id" {
  type = string
}

# 사설 DNS 영역을 연결할 VNet
variable "mysql_vnet_id" {
  type = string
}

#
# key vault variables
#
variable "key_vault_tenant_id" {
  type = string
}

# true 면 AGC 서브넷 연결을 만들지 않는다 (쉬는 동안 비용 절감)
variable "paused" {
  type = bool
}
