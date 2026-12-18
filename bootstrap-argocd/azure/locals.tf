locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vnet-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # Active 리전 (한국 중부)
  # tflint-ignore: terraform_unused_declarations
  azure_location = "koreacentral"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  # tflint-ignore: terraform_unused_declarations
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "bootstrap-argocd/azure"
  }

  # core/azure 가 만드는 클러스터와 같은 이름 규칙이다 (GitHub Variable AKS_CLUSTER_NAME · AKS_RESOURCE_GROUP 도 같은 값)
  aks = {
    name                = "${local.namespace}-aks-main"
    resource_group_name = "${local.namespace}-rg-main"
  }

  argocd = {
    namespace  = "argocd"
    repository = "https://argoproj.github.io/argo-helm"

    # Argo CD 본체
    server = {
      name    = "argocd"
      chart   = "argo-cd"
      version = "10.20.12" # Argo CD v3.6.6
      values  = "${path.module}/values/argo-cd.yaml"
    }

    # root Application. k8s 저장소 argocd/azure/ 의 Application 들을 동기화한다. 이후 앱 · add-on 추가는 Git 변경으로 진행한다
    apps = {
      name    = "argocd-apps"
      chart   = "argocd-apps"
      version = "2.0.10"
      values  = "${path.module}/values/argocd-apps.yaml"
    }
  }
}
