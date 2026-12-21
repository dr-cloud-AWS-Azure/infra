# core/vpn: Azure VNet 와 AWS VPC 를 잇는 Site-to-Site VPN (DB 복제 사설 경로)
#   두 쪽이 서로의 주소를 알아야 해서 한 스택에 둔다. core/aws 는 Azure 장애와 상관없이 따로 배포할 수 있다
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

    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
  }

  # bucket · region 은 CI 가 -backend-config 로 넘긴다 (README 3. state)
  backend "s3" {
    key          = "core/vpn/terraform.tfstate"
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

provider "azurerm" {
  features {}
}
