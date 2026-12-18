# ECR (서울): DR 쪽 EKS 가 pull 할 이미지 저장소. 앱마다 하나 (failover-dr-petclinic-web, failover-dr-petclinic-was)
#   EKS 노드의 pull 권한은 EKS 를 만드는 core/aws 에서 준다
resource "aws_ecr_repository" "app" {
  for_each = toset(local.apps)

  name = "${local.image_prefix}-${each.key}"

  # 리전을 명시한다. AWS provider 6 은 리소스마다 만든 리전을 state 에 저장해서,
  # provider 의 region 만 바꾸면 기존 저장소를 원래 리전(도쿄)에서 계속 관리한다 (2026-12-17 서울 이전 때 확인)
  region = local.aws_region

  # 태그가 커밋 sha 7자리라 같은 태그로 다시 push 할 일이 없다. 덮어쓰기를 막아 배포된 이미지가 바뀌지 않게 한다
  image_tag_mutability = "IMMUTABLE"

  # push 할 때마다 이미지 취약점을 검사한다
  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "${local.image_prefix}-${each.key}"
  }
}

# 오래된 이미지 정리: 저장소마다 최근 50개만 남기고 나머지는 자동으로 지운다 (저장 비용 관리)
resource "aws_ecr_lifecycle_policy" "app" {
  for_each = aws_ecr_repository.app

  region     = local.aws_region
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "최근 이미지 50개만 남긴다"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 50
      }
      action = {
        type = "expire"
      }
    }]
  })
}

# app 레포의 이미지 빌드 워크플로(release 역할)가 위 저장소에만 push 할 수 있게 한다
#   로그인 토큰 발급(ecr:GetAuthorizationToken)은 저장소로 좁힐 수 없는 권한이라 global 에서 준다
resource "aws_iam_role_policy" "release_ecr_push" {
  name = "ecr-push"
  role = data.aws_iam_role.release.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage",
      ]
      Resource = [for r in aws_ecr_repository.app : r.arn]
    }]
  })
}
