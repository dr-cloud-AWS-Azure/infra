variable "namespace" {
  type = string
}

#
# eks variables
#
variable "eks_vpc_id" {
  type = string
}

variable "eks_subnet_ids" {
  type = list(string)
}

variable "eks_service_cidr" {
  type = string
}

# 클러스터 접근 권한. key 는 계정 ID 를 뺀 IAM 주체 경로, value 는 EKS 접근 정책 이름
variable "eks_access" {
  type = map(string)
}

#
# rds variables
#
variable "rds_vpc_id" {
  type = string
}

variable "rds_subnet_ids" {
  type = list(string)
}

# RDS 에 접속할 수 있는 대역. key 는 구분용 이름이다
variable "rds_client_cidrs" {
  type = map(string)
}

# binlog 를 받아 올 Azure MySQL 서브넷 대역
variable "rds_replication_source_cidr" {
  type = string
}

#
# jump variables
#
# 점프 서버가 Grafana 에 닿을 대역 (eks: EKS VPC, azure: Azure VNet, VPN 경유)
variable "jump_target_cidrs" {
  type = map(string)
}
