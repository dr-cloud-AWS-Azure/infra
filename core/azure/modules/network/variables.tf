variable "namespace" {
  type = string
}

# 프로젝트 리소스 그룹 (global 이 만든다). 루트가 data 로 조회해서 넘긴다
variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

# Azure 는 provider default_tags 가 없어서 리소스마다 직접 넣는다
variable "tags" {
  type = map(string)
}
