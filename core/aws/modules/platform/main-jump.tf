#
# 점프 서버 (Grafana 화면 접속용)
#   Grafana 를 인터넷에 열지 않는다. 사람은 SSM 포트 포워딩으로 이 서버를 거쳐
#   EKS Grafana(VPC 안)와 AKS Grafana(Azure 내부 로드밸런서, VPN)에 붙는다
#   공인 IP · 인바운드 규칙 · SSH 키가 없다. SSM 은 사설 서브넷의 NAT Gateway 로 나간다
#
#   aws ssm start-session --target <instance id> \
#     --document-name AWS-StartPortForwardingSessionToRemoteHost \
#     --parameters host=<Grafana 주소>,portNumber=<포트>,localPortNumber=3000
#
data "aws_ssm_parameter" "jump_ami" {
  name = local.jump.ami_parameter
}

resource "aws_security_group" "jump" {
  name        = "${local.namespace}-sg-${local.jump.name}"
  description = "SSM jump host for Grafana (no inbound)"
  vpc_id      = local.jump.vpc_id

  tags = {
    Name = "${local.namespace}-sg-${local.jump.name}"
  }
}

# SSM 에이전트. DNS 는 VPC 기본 리졸버라 보안 그룹 규칙이 필요 없다
resource "aws_vpc_security_group_egress_rule" "jump_https" {
  security_group_id = aws_security_group.jump.id
  description       = "HTTPS to SSM endpoints"

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "tcp"
  from_port   = 443
  to_port     = 443
}

# Grafana: EKS VPC 와 Azure VNet(VPN) 의 정해진 포트로만 나간다
resource "aws_vpc_security_group_egress_rule" "jump_grafana" {
  for_each = local.jump.grafana_targets

  security_group_id = aws_security_group.jump.id
  description       = "Grafana ${each.key}"

  cidr_ipv4   = each.value.cidr
  ip_protocol = "tcp"
  from_port   = each.value.port
  to_port     = each.value.port
}

# EKS 노드(Auto Mode 는 클러스터 보안 그룹만 쓴다)가 점프 서버에서 오는 Grafana NodePort 를 받는다
resource "aws_vpc_security_group_ingress_rule" "eks_grafana_from_jump" {
  security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description       = "Grafana NodePort from jump host"

  referenced_security_group_id = aws_security_group.jump.id
  ip_protocol                  = "tcp"
  from_port                    = local.jump.grafana_targets["eks"].port
  to_port                      = local.jump.grafana_targets["eks"].port

  tags = {
    Name = "${local.namespace}-sgr-eks-grafana-jump"
  }
}

resource "aws_iam_role" "jump" {
  name = "${local.namespace}-iamrole-${local.jump.name}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# SSM 에이전트가 세션을 받는 데 필요한 최소 권한 (AWS 관리형 정책)
resource "aws_iam_role_policy_attachment" "jump_ssm" {
  role       = aws_iam_role.jump.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "jump" {
  name = "${local.namespace}-iamprofile-${local.jump.name}"
  role = aws_iam_role.jump.name
}

resource "aws_instance" "jump" {
  ami                         = data.aws_ssm_parameter.jump_ami.insecure_value
  instance_type               = local.jump.instance_type
  subnet_id                   = local.jump.subnet_id
  vpc_security_group_ids      = [aws_security_group.jump.id]
  iam_instance_profile        = aws_iam_instance_profile.jump.name
  associate_public_ip_address = false

  # 인스턴스 메타데이터는 IMDSv2 만 쓴다
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = local.jump.volume_size
    encrypted   = true
  }

  # AMI 새 버전이 나와도 서버를 다시 만들지 않는다 (SSM 에이전트는 스스로 업데이트한다)
  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name = "${local.namespace}-ec2-${local.jump.name}"
  }
}
