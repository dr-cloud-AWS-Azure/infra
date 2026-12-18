# global: plan 용 · 이미지 push 용 OIDC 역할과 관리 ID
terraform {
  required_version = ">= 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }

  # bucket · region 은 CI 가 -backend-config 로 넘긴다 (README 3. state)
  backend "s3" {
    key          = "global/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = local.aws_region

  default_tags {
    tags = local.tags
  }
}

# 구독 · 테넌트 · 인증은 환경 변수로 받는다
#   CI   : ARM_USE_OIDC · ARM_CLIENT_ID · ARM_TENANT_ID · ARM_SUBSCRIPTION_ID (_terraform.yml)
#   로컬 : az login 후 export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
provider "azurerm" {
  features {}
}
