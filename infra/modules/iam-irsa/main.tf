data "tls_certificate" "eks" {
  url = var.eks_oidc_issuer_url
}

resource "aws_iam_openid_connect_provider" "eks" {
  url             = var.eks_oidc_issuer_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks.certificates[0].sha1_fingerprint]
}

locals {
  oidc_host = replace(var.eks_oidc_issuer_url, "https://", "")
  service_accounts = {
    ebs-csi        = "kube-system:ebs-csi-controller-sa"
    lb             = "kube-system:aws-load-balancer-controller"
    autoscaler     = "kube-system:cluster-autoscaler"
    rollouts       = "argo-rollouts:argo-rollouts"
    eso-dev        = "retail-dev:external-secrets-reader"
    eso-prod       = "retail-prod:external-secrets-reader"
    eso-monitoring = "monitoring:external-secrets-reader"
    eso-argocd     = "argocd:external-secrets-reader"
    grafana        = "monitoring:grafana"
    loki           = "monitoring:loki"
    velero         = "velero:velero"
    bootstrap      = "retail-ops:backend-bootstrap"
  }
  # The backend Job initializes generated platform credentials. Git repository
  # credentials are operator-supplied and must not be readable/writable by it.
  backend_bootstrap_platform_secret_keys = ["grafana/admin", "alertmanager/config", "argocd/admin", "argocd/redis"]
}

resource "aws_iam_role" "workload" {
  for_each             = local.service_accounts
  name                 = "${var.project_name}-${each.key}"
  permissions_boundary = var.workload_boundary_arn
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect    = "Allow", Principal = { Federated = aws_iam_openid_connect_provider.eks.arn }, Action = "sts:AssumeRoleWithWebIdentity"
    Condition = { StringEquals = { "${local.oidc_host}:aud" = "sts.amazonaws.com", "${local.oidc_host}:sub" = "system:serviceaccount:${each.value}" } }
  }] })
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.workload["ebs-csi"].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

resource "aws_iam_role_policy" "eso" {
  for_each = toset(["dev", "prod"])
  role     = aws_iam_role.workload["eso-${each.key}"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect   = "Allow", Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    Resource = "arn:aws:secretsmanager:${var.aws_region}:${var.account_id}:secret:/retail/${each.key}/*"
  }] })
}

resource "aws_iam_role_policy" "autoscaler" {
  role = aws_iam_role.workload["autoscaler"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["autoscaling:DescribeAutoScalingGroups", "autoscaling:DescribeAutoScalingInstances", "autoscaling:DescribeLaunchConfigurations", "autoscaling:DescribeScalingActivities", "autoscaling:DescribeTags", "ec2:DescribeImages", "ec2:DescribeInstanceTypes", "ec2:DescribeLaunchTemplateVersions", "ec2:GetInstanceTypesFromInstanceRequirements", "eks:DescribeNodegroup"], Resource = "*" },
    { Effect = "Allow", Action = ["autoscaling:SetDesiredCapacity", "autoscaling:TerminateInstanceInAutoScalingGroup"], Resource = "*", Condition = { StringEquals = { "aws:ResourceTag/k8s.io/cluster-autoscaler/enabled" = "true", "aws:ResourceTag/k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned" } } }
  ] })
}

resource "aws_iam_role_policy" "rollouts" {
  role   = aws_iam_role.workload["rollouts"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["elasticloadbalancing:DescribeTargetGroups", "elasticloadbalancing:DescribeTargetHealth", "elasticloadbalancing:DescribeLoadBalancers", "elasticloadbalancing:DescribeListeners", "elasticloadbalancing:DescribeRules"], Resource = "*" }] })
}

resource "aws_iam_role_policy" "object_store" {
  for_each = { loki = "logs", velero = "backup" }
  role     = aws_iam_role.workload[each.key].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["s3:ListBucket", "s3:GetBucketLocation"], Resource = var.bucket_arns[each.value] },
    { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"], Resource = "${var.bucket_arns[each.value]}/${each.key == "velero" ? "velero/" : ""}*" }
  ] })
}

resource "aws_iam_role_policy" "lb" {
  role   = aws_iam_role.workload["lb"].id
  policy = var.lb_policy_json
}

resource "aws_iam_role_policy" "eso_monitoring" {
  role = aws_iam_role.workload["eso-monitoring"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect   = "Allow"
    Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    Resource = [for key in ["grafana/admin", "alertmanager/config"] : var.monitoring_secret_arns[key]]
  }] })
}

resource "aws_iam_role_policy" "eso_argocd" {
  role = aws_iam_role.workload["eso-argocd"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect   = "Allow"
    Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    Resource = [for key in ["argocd/admin", "argocd/redis", "argocd/repositories"] : var.monitoring_secret_arns[key]]
  }] })
}

resource "aws_iam_role_policy" "grafana" {
  role = aws_iam_role.workload["grafana"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow"
    Action = ["cloudwatch:GetMetricData", "cloudwatch:GetMetricStatistics", "cloudwatch:ListMetrics",
      "cloudwatch:DescribeAlarms", "ec2:DescribeInstances", "ec2:DescribeRegions", "ec2:DescribeTags",
      "rds:DescribeDBInstances", "elasticache:DescribeCacheClusters", "elasticache:DescribeReplicationGroups",
    "elasticloadbalancing:DescribeLoadBalancers", "elasticloadbalancing:DescribeTargetGroups", "tag:GetResources"]
    Resource = "*"
  }] })
}

resource "aws_iam_role_policy" "backend_bootstrap" {
  name = "${var.project_name}-backend-bootstrap"
  role = aws_iam_role.workload["bootstrap"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    {
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = concat(
        [var.mysql_master_secret_arn],
        values(var.platform_secret_arns),
        values(var.application_secret_arns),
        [for key in local.backend_bootstrap_platform_secret_keys : var.monitoring_secret_arns[key]]
      )
    },
    {
      Effect = "Allow"
      Action = ["secretsmanager:PutSecretValue"]
      Resource = concat(
        values(var.application_secret_arns),
        [for key in local.backend_bootstrap_platform_secret_keys : var.monitoring_secret_arns[key]]
      )
    },
    {
      Effect = "Allow"
      Action = ["secretsmanager:PutSecretValue", "secretsmanager:UpdateSecretVersionStage"]
      Resource = concat(
        values(var.application_secret_arns),
        [var.platform_secret_arns.redis_dev, var.platform_secret_arns.redis_prod]
      )
    },
    {
      Effect   = "Allow"
      Action   = ["elasticache:ModifyUser"]
      Resource = [for env in ["dev", "prod"] : "arn:aws:elasticache:${var.aws_region}:${var.account_id}:user:retail-checkout-${env}"]
    },
    {
      Effect   = "Allow"
      Action   = ["elasticache:DescribeUsers", "sts:GetCallerIdentity"]
      Resource = ["*"]
    },
    {
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster"]
      Resource = ["arn:aws:eks:${var.aws_region}:${var.account_id}:cluster/${var.cluster_name}"]
    }
  ] })
}

resource "aws_iam_role" "terraform" {
  # Admin imports/reconciles this foundation role and attachments below.
  # The CI identity policy denies self-mutation; CI refreshes a no-op copy only.
  name                 = "${var.project_name}-terraform"
  max_session_duration = 7200
  lifecycle { prevent_destroy = true }
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect    = "Allow", Principal = { Federated = var.github_oidc_provider_arn }, Action = "sts:AssumeRoleWithWebIdentity"
    Condition = { StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com", "token.actions.githubusercontent.com:sub" = var.github_oidc_subject } }
  }] })
}

resource "aws_iam_role_policy_attachment" "terraform" {
  role       = aws_iam_role.terraform.name
  policy_arn = var.terraform_policy_arn
}

resource "aws_iam_role_policy_attachment" "terraform_additional" {
  for_each   = var.terraform_additional_policy_arns
  role       = aws_iam_role.terraform.name
  policy_arn = each.value
}
