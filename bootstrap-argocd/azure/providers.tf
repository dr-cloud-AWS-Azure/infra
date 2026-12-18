# bootstrap-argocd/azure: AKS 에 Argo CD(Helm) + root Application (site: azure)
terraform {
  required_version = ">= 1.17.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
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

# core 가 생성한 클러스터에 접속한다. AKS 는 Entra ID 인증이라 kubelogin 이 az CLI 토큰으로 인증한다 (CI: Setup kubelogin 단계)
# apply 관리 ID(kdt-github-action)에 Azure Kubernetes Service RBAC Cluster Admin 이 있어야 한다 → core/azure 에서 할당
provider "helm" {
  kubernetes = {
    host                   = data.azurerm_kubernetes_cluster.this.kube_config[0].host
    cluster_ca_certificate = base64decode(data.azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "kubelogin"
      # server-id 는 AKS AAD 서버 앱 ID 로 모든 테넌트에서 같다
      args = ["get-token", "--login", "azurecli", "--server-id", "6dae42f8-4368-4678-94ff-3960e28e3630"]
    }
  }
}
