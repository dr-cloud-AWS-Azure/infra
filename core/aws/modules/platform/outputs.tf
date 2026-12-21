output "eks" {
  value = {
    name     = aws_eks_cluster.this.name
    arn      = aws_eks_cluster.this.arn
    version  = aws_eks_cluster.this.version
    endpoint = aws_eks_cluster.this.endpoint

    cluster_security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id

    node_role_arn = aws_iam_role.eks_node.arn

    # bootstrap-argocd/aws 가 이 CodeBuild 프로젝트로 helm 을 실행한다
    helm_project = aws_codebuild_project.helm.name
  }
}

output "rds" {
  value = {
    id      = aws_db_instance.this.identifier
    address = aws_db_instance.this.address
    port    = aws_db_instance.this.port
    version = aws_db_instance.this.engine_version_actual

    security_group_id = aws_security_group.rds.id

    # 관리자 접속 정보가 든 Secrets Manager 비밀
    secret_arn = one(aws_db_instance.this.master_user_secret[*].secret_arn)
  }
}
