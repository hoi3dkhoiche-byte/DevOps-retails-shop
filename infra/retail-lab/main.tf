module "vpc" {
  source       = "../modules/vpc"
  project_name = var.project_name
  aws_region   = var.aws_region
  azs          = local.azs
  public_cidrs = local.public_cidrs
  app_cidrs    = local.app_cidrs
  data_cidrs   = local.data_cidrs
}

module "eks" {
  source                 = "../modules/eks"
  cluster_name           = local.name
  app_subnet_ids         = module.vpc.app_subnet_ids
  worker_subnet_ids      = module.vpc.worker_subnet_ids
  node_security_group_id = module.vpc.node_security_group_id
  admin_cidrs            = var.admin_cidrs
  admin_role_arn         = var.admin_role_arn
  workload_boundary_arn  = data.aws_iam_policy.workload_boundary.arn
  lab_profile            = local.lab_profile
  node_groups            = local.groups
  addon_versions = {
    vpc_cni    = var.addon_versions.vpc_cni
    coredns    = var.addon_versions.coredns
    kube_proxy = var.addon_versions.kube_proxy
  }
}

module "managed_backends" {
  source                                = "../modules/managed-backends"
  project_name                          = var.project_name
  aws_region                            = var.aws_region
  account_id                            = data.aws_caller_identity.current.account_id
  partition                             = data.aws_partition.current.partition
  data_subnet_ids                       = module.vpc.data_subnet_ids
  backend_security_group_ids            = module.vpc.backend_security_group_ids
  mq_security_group_id                  = module.vpc.mq_security_group_id
  platform_secret_arns                  = var.platform_secret_arns
  lab_profile                           = local.lab_profile
  mysql_instance_class                  = local.mysql_instance_class
  mysql_storage_gib                     = local.mysql_storage_gib
  mysql_backup_days                     = local.mysql_backup_days
  mysql_multi_az                        = var.mysql_multi_az
  mq_instance_type                      = local.mq_instance_type
  mq_deployment_mode                    = local.mq_deployment_mode
  mq_subnet_indices                     = local.mq_subnet_indices
  search_volume_gib                     = local.search_volume_gib
  create_opensearch_service_linked_role = var.create_opensearch_service_linked_role
  domain                                = var.domain
  hosted_zone_id                        = var.hosted_zone_id
}

module "iam_irsa" {
  source                           = "../modules/iam-irsa"
  project_name                     = var.project_name
  aws_region                       = var.aws_region
  account_id                       = data.aws_caller_identity.current.account_id
  cluster_name                     = module.eks.cluster_name
  eks_oidc_issuer_url              = module.eks.oidc_issuer_url
  workload_boundary_arn            = data.aws_iam_policy.workload_boundary.arn
  github_oidc_provider_arn         = var.github_oidc_provider_arn
  github_oidc_subject              = var.github_oidc_subject
  terraform_policy_arn             = var.terraform_policy_arn
  terraform_additional_policy_arns = var.terraform_additional_policy_arns
  lb_policy_json                   = file("${path.module}/policies/load-balancer-controller.json")
  bucket_arns                      = module.managed_backends.bucket_arns
  mysql_master_secret_arn          = module.managed_backends.mysql_master_secret_arn
  platform_secret_arns             = var.platform_secret_arns
  application_secret_arns          = module.managed_backends.application_secret_arns
  monitoring_secret_arns           = module.managed_backends.monitoring_secret_arns
}

# Created after iam_irsa so the EBS CSI IRSA role and policy exist before addon registration.
resource "aws_eks_addon" "ebs_csi" {
  cluster_name             = module.eks.cluster_name
  addon_name               = "aws-ebs-csi-driver"
  addon_version            = var.addon_versions.ebs_csi
  service_account_role_arn = module.iam_irsa.ebs_csi_role_arn
  configuration_values = jsonencode({
    controller = {
      nodeSelector = { workload = "management" }
      tolerations  = [{ key = "workload", operator = "Equal", value = "management", effect = "NoSchedule" }]
    }
  })
  depends_on = [module.eks]
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = var.state_bucket
  lifecycle { prevent_destroy = true }
  versioning_configuration { status = "Enabled" }
}
