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

# bootstrap-DB 가 쓰는 값
output "db_ops" {
  value = {
    project     = aws_codebuild_project.db_ops.name
    repl_secret = aws_secretsmanager_secret.repl.name

    exporter_secret = aws_secretsmanager_secret.exporter.name
  }
}

# k8s 레포의 External Secrets 설정에 넣는 값
output "external_secrets" {
  value = {
    role_arn        = aws_iam_role.external_secrets.arn
    namespace       = local.external_secrets.namespace
    service_account = local.external_secrets.service_account
    secrets         = { for k, s in aws_secretsmanager_secret.app : k => s.name }
  }
}

output "jump" {
  value = {
    instance_id = aws_instance.jump.id
    private_ip  = aws_instance.jump.private_ip
  }
}
