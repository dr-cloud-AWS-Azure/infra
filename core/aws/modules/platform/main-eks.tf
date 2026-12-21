#
# EKS Auto Mode
#   노드 그룹을 따로 만들지 않는다. Pod 가 생기면 Auto Mode 가 노드를 만들고, 없으면 줄인다
#   Pilot Light: 평상시에는 Argo CD 와 최소한의 add-on 만 돈다. 장애 전환 때 앱이 배포되며 노드가 늘어난다
#
resource "aws_eks_cluster" "this" {
  name = "${local.namespace}-eks-${local.eks.name}"

  version  = local.eks.version
  role_arn = aws_iam_role.eks_cluster.arn

  # Auto Mode 는 VPC CNI · kube-proxy · CoreDNS 를 노드에 내장하므로 기본 애드온을 설치하지 않는다
  bootstrap_self_managed_addons = false

  vpc_config {
    subnet_ids              = local.eks.subnet_ids
    endpoint_public_access  = local.eks.endpoint_public_access
    endpoint_private_access = local.eks.endpoint_private_access
  }

  access_config {
    authentication_mode                         = local.eks.access_config.authentication_mode
    bootstrap_cluster_creator_admin_permissions = local.eks.access_config.bootstrap_cluster_creator_admin_permissions
  }

  #
  # Auto Mode: compute · elastic_load_balancing · block_storage 는 함께 활성화한다
  #
  compute_config {
    enabled       = true
    node_pools    = local.eks.compute_config.node_pools
    node_role_arn = aws_iam_role.eks_node.arn
  }

  kubernetes_network_config {
    # VPC · Azure 와 겹치지 않게 network 계층에서 정한 대역
    service_ipv4_cidr = local.eks.service_cidr

    elastic_load_balancing {
      enabled = true
    }
  }

  storage_config {
    block_storage {
      enabled = true
    }
  }

  upgrade_policy {
    support_type = local.eks.upgrade_support_type
  }

  tags = {
    Name = "${local.namespace}-eks-${local.eks.name}"
  }

  # 역할의 정책이 먼저 연결되어 있어야 클러스터 생성 · 삭제 중에 권한이 유지된다
  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster,
    aws_iam_role_policy_attachment.eks_node,
  ]
}

#
# Gateway API CRD 관리
#   장애 때 ALB 를 Gateway API(GatewayClass alb)로 만든다. CRD 를 EKS 가 설치 · 관리하게 한다
#   AWS provider(6.x)의 aws_eks_cluster 에 아직 설정 항목이 없어 클러스터 생성 직후 AWS CLI 로 한 번 설정한다
#
resource "terraform_data" "eks_gateway_api" {
  triggers_replace = [aws_eks_cluster.this.id]

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      update_id=$(aws eks update-cluster-config \
        --region ${local.region} \
        --name ${aws_eks_cluster.this.name} \
        --kubernetes-network-config '{"elasticLoadBalancing":{"enabled":true,"gatewayApi":{"crds":{"managed":${local.eks.gateway_api_crds_managed}}}}}' \
        --query update.id --output text)

      while true; do
        status=$(aws eks describe-update --region ${local.region} --name ${aws_eks_cluster.this.name} --update-id $update_id --query update.status --output text)
        echo "gateway api crds: $status"
        case "$status" in
          Successful) break ;;
          Failed | Cancelled) exit 1 ;;
        esac
        sleep 15
      done
    EOT
  }
}

#
# 클러스터 접근 권한 (kubectl · helm)
#   key 는 계정 ID 를 뺀 IAM 주체 경로 (예: role/failover-dr-iamrole-github-actions-apply)
#
resource "aws_eks_access_entry" "this" {
  for_each = local.eks.access

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = "arn:aws:iam::${local.account_id}:${each.key}"
}

resource "aws_eks_access_policy_association" "this" {
  for_each = local.eks.access

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.this[each.key].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/${each.value}"

  access_scope {
    type = "cluster"
  }
}

#
# External Secrets 서비스 계정에 역할을 준다 (EKS Pod Identity, Auto Mode 에 에이전트가 들어 있다)
#   서비스 계정이 아직 없어도 만들 수 있다. k8s 레포가 같은 이름으로 만들면 바로 적용된다
#
resource "aws_eks_pod_identity_association" "external_secrets" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.external_secrets.namespace
  service_account = local.external_secrets.service_account
  role_arn        = aws_iam_role.external_secrets.arn
}
