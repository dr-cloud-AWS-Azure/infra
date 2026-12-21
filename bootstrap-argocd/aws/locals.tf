locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름: ${local.namespace}-<종류>-<이름> (예: failover-dr-vnet-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # DR 리전 (서울). Azure(Active)와 같은 한국에 둔다
  aws_region = "ap-northeast-2"

  # AWS 는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "bootstrap-argocd/aws"
  }

  # core/aws 가 만드는 클러스터와 같은 이름 규칙이다 (GitHub Variable EKS_CLUSTER_NAME 도 같은 값)
  eks = {
    name = "${local.namespace}-eks-main"
  }

  # core/aws 의 helm 실행기 (비공개 클러스터 안에서 helm 을 실행하는 CodeBuild)
  helm = {
    project = "${local.namespace}-cb-eks-helm"

    # 빌드 안에서 내려받는 helm. 체크섬은 https://get.helm.sh/helm-<버전>-linux-amd64.tar.gz.sha256sum
    version = "v3.22.2"
    sha256  = "ceb5ab7ba9f8e973a79c23fe68b5932dbf4f943cb2de0679aaf54e68794a9ffd"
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

    # root Application. k8s 저장소 argocd/aws/ 의 Application 들을 동기화한다. 이후 앱 · add-on 추가는 Git 변경으로 진행한다
    apps = {
      name    = "argocd-apps"
      chart   = "argocd-apps"
      version = "2.0.10"
      values  = "${path.module}/values/argocd-apps.yaml"
    }
  }
}
