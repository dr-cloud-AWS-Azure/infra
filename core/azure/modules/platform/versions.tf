terraform {
  required_version = ">= 1.17.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    # AKS Automatic 의 서비스 · 파드 대역은 azurerm 리소스로 지정할 수 없어 Azure API 를 직접 쓴다
    # MySQL 비밀번호를 state 에 남기지 않고 Key Vault 에 넣을 때도 쓴다
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    # MySQL 비밀번호 사본을 AWS Secrets Manager 에 쓴다
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
