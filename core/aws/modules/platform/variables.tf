variable "namespace" {
  type = string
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
