#
# Argo CD 설치
#   EKS 는 비공개 클러스터라 GitHub Actions 러너의 helm 이 API 서버에 직접 접속할 수 없다
#   그래서 VPC 안의 CodeBuild(core/aws 의 helm 실행기)로 클러스터 안에서 helm 을 실행한다 (scripts/helm-upgrade.sh)
#   AKS 의 az aks command invoke 방식과 같다
#
#   차트 버전이나 values 가 바뀌거나, 클러스터를 다시 만들면 다시 실행한다. 이 리소스를 지워도 Argo CD 는 클러스터에 남는다
#
resource "terraform_data" "argocd" {
  triggers_replace = [
    data.aws_eks_cluster.this.created_at,
    local.argocd.repository,
    local.argocd.server,
    local.helm,
    filesha256(local.argocd.server.values),
    filesha256("${path.module}/scripts/helm-upgrade.sh"),
  ]

  provisioner "local-exec" {
    command = "bash ${path.module}/scripts/helm-upgrade.sh"

    environment = {
      PROJECT       = local.helm.project
      HELM_VERSION  = local.helm.version
      HELM_SHA256   = local.helm.sha256
      NAMESPACE     = local.argocd.namespace
      REPOSITORY    = local.argocd.repository
      RELEASE       = local.argocd.server.name
      CHART         = local.argocd.server.chart
      CHART_VERSION = local.argocd.server.version
      VALUES_FILE   = local.argocd.server.values
    }
  }
}

resource "terraform_data" "argocd_apps" {
  triggers_replace = [
    data.aws_eks_cluster.this.created_at,
    local.argocd.repository,
    local.argocd.apps,
    local.helm,
    filesha256(local.argocd.apps.values),
    filesha256("${path.module}/scripts/helm-upgrade.sh"),
  ]

  provisioner "local-exec" {
    command = "bash ${path.module}/scripts/helm-upgrade.sh"

    environment = {
      PROJECT       = local.helm.project
      HELM_VERSION  = local.helm.version
      HELM_SHA256   = local.helm.sha256
      NAMESPACE     = local.argocd.namespace
      REPOSITORY    = local.argocd.repository
      RELEASE       = local.argocd.apps.name
      CHART         = local.argocd.apps.chart
      CHART_VERSION = local.argocd.apps.version
      VALUES_FILE   = local.argocd.apps.values
    }
  }

  # Application CRD 가 Argo CD 설치로 생성되므로 Argo CD 다음에 설치한다
  depends_on = [terraform_data.argocd]
}
