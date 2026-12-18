# CI 용 IAM 역할. local.ci 의 key 마다 하나씩 만든다 (plan, release)
resource "aws_iam_role" "ci" {
  for_each = local.ci

  name = "${local.namespace}-iamrole-github-actions-${each.key}"

  # 신뢰 정책: subject 가 정확히 같은 GitHub job 의 OIDC 토큰만 이 역할을 받을 수 있다
  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Action = "sts:AssumeRoleWithWebIdentity"
      Effect = "Allow"

      Principal = {
        Federated = data.aws_iam_openid_connect_provider.github.arn
      }

      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = each.value.subject
        }
      }
    }]
  })

  tags = {
    Name = "${local.namespace}-iamrole-github-actions-${each.key}"
  }
}

# plan: 계정 전체를 읽기만 할 수 있다
resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.ci["plan"].name
  policy_arn = data.aws_iam_policy.readonly.arn
}

# plan: state 버킷 읽기
#   ReadOnlyAccess 만으로는 S3 객체를 못 읽어서 따로 준다. plan 은 -lock=false 로 돌아 lock 파일을 쓰지 않는다
resource "aws_iam_role_policy" "plan_tfstate" {
  name = "tfstate-read"
  role = aws_iam_role.ci["plan"].id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:aws:s3:::${local.tfstate_bucket}"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "arn:aws:s3:::${local.tfstate_bucket}/*"
      }
    ]
  })
}

# release: ECR 로그인 토큰 발급
#   이 권한은 특정 저장소로 좁힐 수 없는 계정 단위 권한이라 여기서 준다. 저장소별 push 권한은 shared 에서 준다
resource "aws_iam_role_policy" "release_ecr_login" {
  name = "ecr-login"
  role = aws_iam_role.ci["release"].id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect   = "Allow"
      Action   = ["ecr:GetAuthorizationToken"]
      Resource = "*"
    }]
  })
}
