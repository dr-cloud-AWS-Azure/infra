output "argocd" {
  value = {
    namespace = local.argocd.namespace

    server = {
      chart_version = local.argocd.server.version
    }

    apps = {
      chart_version = local.argocd.apps.version
    }
  }

  depends_on = [terraform_data.argocd_apps]
}
