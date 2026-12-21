#
# EKS 클러스터 역할
#
resource "aws_iam_role" "eks_cluster" {
  name = "${local.namespace}-iamrole-${local.iamrole.eks_cluster.name}"

  assume_role_policy = local.iamrole.eks_cluster.assume_role_policy

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.eks_cluster.name}"
  }
}

resource "aws_iam_role_policy_attachment" "eks_cluster" {
  for_each = local.iamrole.eks_cluster.policy_arns

  role       = aws_iam_role.eks_cluster.name
  policy_arn = each.value
}

#
# EKS 노드 역할 (Auto Mode 가 만드는 노드가 쓴다)
#
resource "aws_iam_role" "eks_node" {
  name = "${local.namespace}-iamrole-${local.iamrole.eks_node.name}"

  assume_role_policy = local.iamrole.eks_node.assume_role_policy

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.eks_node.name}"
  }
}

resource "aws_iam_role_policy_attachment" "eks_node" {
  for_each = local.iamrole.eks_node.policy_arns

  role       = aws_iam_role.eks_node.name
  policy_arn = each.value
}

#
# helm 실행기 역할 (CodeBuild). 클러스터 관리자 권한은 EKS access entry 로 받는다
#
resource "aws_iam_role" "helm" {
  name = "${local.namespace}-iamrole-${local.iamrole.helm.name}"

  assume_role_policy = local.iamrole.helm.assume_role_policy

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.helm.name}"
  }
}

resource "aws_iam_role_policy" "helm" {
  name   = "codebuild-vpc"
  role   = aws_iam_role.helm.id
  policy = data.aws_iam_policy_document.helm.json
}

#
# External Secrets 역할 (EKS Pod Identity 로 파드에 준다)
#
resource "aws_iam_role" "external_secrets" {
  name = "${local.namespace}-iamrole-${local.iamrole.external_secrets.name}"

  assume_role_policy = local.iamrole.external_secrets.assume_role_policy

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.external_secrets.name}"
  }
}

resource "aws_iam_role_policy" "external_secrets" {
  name   = "secretsmanager-read"
  role   = aws_iam_role.external_secrets.id
  policy = data.aws_iam_policy_document.external_secrets.json
}

#
# DB 작업 실행기 역할 (CodeBuild, bootstrap-DB)
#
resource "aws_iam_role" "db_ops" {
  name = "${local.namespace}-iamrole-${local.iamrole.db_ops.name}"

  assume_role_policy = local.iamrole.db_ops.assume_role_policy

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.db_ops.name}"
  }
}

resource "aws_iam_role_policy" "db_ops" {
  name   = "db-ops"
  role   = aws_iam_role.db_ops.id
  policy = data.aws_iam_policy_document.db_ops.json
}
