# GitHub Actions OIDC provider: AWS 계정마다 하나뿐이라 bootstrap 이 만들고 여기서는 조회만 한다
data "aws_iam_openid_connect_provider" "github" {
  url = local.github.oidc_url
}

# plan 역할에 붙일 AWS 관리형 읽기 전용 정책
data "aws_iam_policy" "readonly" {
  name = "ReadOnlyAccess"
}

# 지금 로그인한 Azure 구독 (plan 관리 ID 에 구독 Reader 를 줄 때 범위로 쓴다)
data "azurerm_subscription" "current" {}

# CI 흐름 검증용 주석 (2026-12-17, 동작 변경 없음)
