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
