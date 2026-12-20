# bootstrap-argocd/azure: AKS 에 Argo CD(Helm) + root Application (site: azure)
terraform {
  required_version = ">= 1.17.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    # azurerm 의 AKS data 는 Automatic 클러스터를 조회하지 못해 Azure API 로 조회한다
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
  }

  # bucket · region 은 CI 가 -backend-config 로 넘긴다 (README 3. state)
  backend "s3" {
    key          = "bootstrap-argocd/azure/terraform.tfstate"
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
