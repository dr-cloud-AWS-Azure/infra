# core/azure: VNet · AKS Automatic · MySQL · Key Vault · DNS (Active, 한국)
terraform {
  required_version = ">= 1.17.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    # AKS Automatic 의 서비스 · 파드 대역은 azurerm 리소스로 지정할 수 없어 Azure API 를 직접 쓴다
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    # MySQL 비밀번호 사본을 AWS Secrets Manager 에 쓴다 (AWS 의 DB 작업 CodeBuild 는 Key Vault 를 읽을 수 없다)
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # bucket · region 은 CI 가 -backend-config 로 넘긴다 (README 3. state)
  backend "s3" {
    key          = "core/azure/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

# 구독 · 테넌트 · 인증은 환경 변수로 받는다
#   CI   : ARM_USE_OIDC · ARM_CLIENT_ID · ARM_TENANT_ID · ARM_SUBSCRIPTION_ID (_terraform.yml)
#   로컬 : az login 후 export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
provider "azurerm" {
  features {}
}

provider "azapi" {}

provider "aws" {
  region = local.aws_region

  default_tags {
    tags = local.tags
  }
}
