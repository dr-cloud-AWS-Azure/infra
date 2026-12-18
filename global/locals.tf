locals {
  org     = "failover"
  project = "dr"

  # 리소스 이름 규칙: ${local.namespace}-<종류>-<이름> (예: failover-dr-vnet-main)
  # 하이픈을 못 쓰는 리소스(ACR · Storage Account)는 하이픈을 빼고 쓴다 (예: failoverdracr)
  namespace = "${local.org}-${local.project}"

  # Azure 리소스 그룹은 이 프로젝트 전체에 하나만 둔다. global 이 만들고 다른 스택은 data 로 조회한다
  resource_group_name = "${local.namespace}-rg-main"

  # DR 리전 (서울). Azure(Active)와 같은 한국에 둔다
  aws_region = "ap-northeast-2"

  # Active 리전 (한국 중부)
  azure_location = "koreacentral"

  # AWS 리소스에는 provider default_tags 로 자동으로 붙는다. Azure 리소스는 tags = local.tags 를 직접 넣는다
  tags = {
    Organization = local.org
    Project      = local.project
    ManagedBy    = "Terraform"
    Stack        = "global"
  }

  # bootstrap 이 만든 state 버킷(서울). plan 역할이 이 버킷의 state 를 읽을 수 있게 권한을 준다
  tfstate_bucket = "failover-dr-tfstate-kr"

  github = {
    owner    = "dr-cloud-AWS-Azure"
    owner_id = "370525772"
    oidc_url = "https://token.actions.githubusercontent.com"

    repo_ids = {
      infra = "1501425938"
      app   = "1501425694"
    }
  }

  # GitHub Actions 가 OIDC 로 로그인할 CI 자격 증명 목록 (apply 용은 bootstrap 이 만든다)
  #   key 가 AWS 역할 · Azure 관리 ID 이름 끝에 붙는다 (예: failover-dr-iamrole-github-actions-plan)
  #   subject = 어느 레포의 어느 environment job 이 이 자격 증명을 받을 수 있는지 (불변 형식, 와일드카드 없음)
  ci = {
    # infra plan: dev → main PR 에서 바뀐 스택을 plan 한다. 읽기 전용 권한만 준다
    plan = {
      subject = "repo:${local.github.owner}@${local.github.owner_id}/infra@${local.github.repo_ids.infra}:environment:plan"
    }

    # 이미지 push: app 레포 main 병합 때 ECR · ACR 에 이미지를 올린다 (레지스트리별 push 권한은 shared 에서 준다)
    release = {
      subject = "repo:${local.github.owner}@${local.github.owner_id}/app@${local.github.repo_ids.app}:environment:release"
    }
  }
}
