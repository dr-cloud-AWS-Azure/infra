#
# helm 실행기 (CodeBuild)
#   비공개 EKS API 서버에 닿도록 EKS 노드와 같은 사설 서브넷에서 실행한다
#   차트와 helm 은 NAT Gateway 를 거쳐 인터넷에서 받는다
#
resource "aws_cloudwatch_log_group" "helm" {
  name              = "/aws/codebuild/${local.namespace}-cb-${local.helm.name}"
  retention_in_days = 30
}

resource "aws_security_group" "helm" {
  name        = "${local.namespace}-sg-${local.helm.name}"
  description = "CodeBuild helm runner for private EKS"
  vpc_id      = local.helm.vpc_id

  tags = {
    Name = "${local.namespace}-sg-${local.helm.name}"
  }
}

# 차트 저장소 · helm 다운로드(인터넷)와 EKS API 서버(VPC 안)로 나간다
resource "aws_vpc_security_group_egress_rule" "helm" {
  security_group_id = aws_security_group.helm.id
  description       = "HTTPS to EKS API, chart repositories"

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "tcp"
  from_port   = 443
  to_port     = 443
}

# EKS API 서버(클러스터 보안 그룹)가 helm 실행기의 접속을 받는다
resource "aws_vpc_security_group_ingress_rule" "eks_api_from_helm" {
  security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description       = "EKS API from CodeBuild helm runner"

  referenced_security_group_id = aws_security_group.helm.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_codebuild_project" "helm" {
  name          = "${local.namespace}-cb-${local.helm.name}"
  description   = "Run helm on the private EKS cluster (bootstrap-argocd/aws)"
  service_role  = aws_iam_role.helm.arn
  build_timeout = local.helm.timeout

  # 실행할 명령(buildspec)은 빌드를 시작할 때마다 bootstrap-argocd/aws 가 넘긴다
  source {
    type      = "NO_SOURCE"
    buildspec = "version: 0.2\nphases:\n  build:\n    commands:\n      - echo 'buildspec 은 빌드를 시작할 때 넘긴다' && exit 1\n"
  }

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    type         = "LINUX_CONTAINER"
    image        = local.helm.image
    compute_type = local.helm.compute_type

    environment_variable {
      name  = "CLUSTER"
      value = aws_eks_cluster.this.name
    }
  }

  vpc_config {
    vpc_id             = local.helm.vpc_id
    subnets            = local.helm.subnet_ids
    security_group_ids = [aws_security_group.helm.id]
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.helm.name
    }
  }

  tags = {
    Name = "${local.namespace}-cb-${local.helm.name}"
  }

  # VPC 에서 실행하는 프로젝트는 만들 때 역할의 네트워크 권한을 확인한다
  depends_on = [aws_iam_role_policy.helm]
}
