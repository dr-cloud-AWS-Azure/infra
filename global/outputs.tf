# apply 후 GitHub 설정에 옮겨 넣을 값 (terraform output 으로 확인)
#   infra Environment `plan`  : AWS_ROLE_ARN = aws_role_arn.plan,    AZURE_CLIENT_ID = azure_client_id.plan
#   app   Environment `release`: AWS_ROLE_ARN = aws_role_arn.release, AZURE_CLIENT_ID = azure_client_id.release
output "aws_role_arn" {
  value = { for k, r in aws_iam_role.ci : k => r.arn }
}

output "azure_client_id" {
  value = { for k, id in azurerm_user_assigned_identity.ci : k => id.client_id }
}
