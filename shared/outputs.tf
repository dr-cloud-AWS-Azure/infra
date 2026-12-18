# 다른 레포 · 스택에 옮겨 적는 값 (terraform output 으로 확인)

# ECR 저장소 URL → k8s 레포 aws-prod overlay 의 images.newName
output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.app : k => r.repository_url }
}

# ACR 이름 → app 레포 Variable ACR_NAME
output "acr_name" {
  value = azurerm_container_registry.this.name
}

# ACR 로그인 서버(failoverdracr.azurecr.io) → k8s 레포 azure-* overlay 의 images.newName 앞부분
output "acr_login_server" {
  value = azurerm_container_registry.this.login_server
}

# ACR 리소스 ID → core/azure 가 AKS kubelet 에 AcrPull 을 줄 때 범위(scope)로 쓴다
output "acr_id" {
  value = azurerm_container_registry.this.id
}
