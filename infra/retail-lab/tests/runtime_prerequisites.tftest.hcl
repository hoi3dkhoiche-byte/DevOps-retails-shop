mock_provider "aws" {
  mock_data "aws_iam_policy" {
    defaults = {
      policy = replace(replace(file("policies/workload-boundary.json"), "__AWS_ACCOUNT_ID__", "111122223333"), "__AWS_REGION__", "ap-southeast-1")
    }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_iam_roles" {
    defaults = {
      names = ["AWSServiceRoleForAmazonOpenSearchService"]
      arns  = ["arn:aws:iam::111122223333:role/aws-service-role/opensearchservice.amazonaws.com/AWSServiceRoleForAmazonOpenSearchService"]
    }
  }
  mock_resource "aws_eks_cluster" {
    defaults = { identity = [{ oidc = [{ issuer = "https://oidc.eks.ap-southeast-1.amazonaws.com/id/OFFLINE" }] }] }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/offline-role" }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 1 }
  }
  mock_resource "aws_eks_node_group" {
    defaults = { resources = [{ autoscaling_groups = [{ name = "offline-asg" }] }] }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:rds-master-offline" }] }
  }
}

mock_provider "tls" {
  mock_data "tls_certificate" {
    defaults = { certificates = [{ sha1_fingerprint = "1111111111111111111111111111111111111111" }] }
  }
}

variables {
  admin_cidrs                     = ["8.8.8.8/32"]
  admin_role_arn                  = "arn:aws:iam::111122223333:role/offline-admin"
  github_oidc_provider_arn        = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  terraform_workload_boundary_arn = "arn:aws:iam::111122223333:policy/retail-lab-workload-boundary"
  terraform_policy_arn            = "arn:aws:iam::111122223333:policy/offline-infra"
  addon_versions = {
    vpc_cni    = "v1.21.1-eksbuild.1"
    coredns    = "v1.13.0-eksbuild.1"
    kube_proxy = "v1.36.0-eksbuild.1"
    ebs_csi    = "v1.51.0-eksbuild.1"
  }
  platform_secret_arns = {
    mq_admin     = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:mq-offline"
    search_admin = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:search-offline"
    redis_dev    = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:redis-dev-offline"
    redis_prod   = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:redis-prod-offline"
  }
}

run "reuse_existing_opensearch_role" {
  command = plan

  assert {
    condition     = module.managed_backends.opensearch_service_linked_role_count == 0
    error_message = "Reusing the account role must not try to create another service-linked role."
  }
  assert {
    condition     = module.vpc.s3_gateway_endpoint_type == "Gateway" && module.vpc.s3_gateway_endpoint_service_name == "com.amazonaws.ap-southeast-1.s3"
    error_message = "Application S3 traffic must use the regional gateway endpoint."
  }
}

run "default_architecture_capacity_includes_all_environments" {
  command = apply
  assert {
    condition     = output.deployment_profile == "architecture" && output.production_workers_enabled && toset(keys(module.eks.node_groups)) == toset(["management", "dev", "prod"])
    error_message = "The architecture profile must retain management, dev and prod groups."
  }
  assert {
    condition = (
      module.eks.launch_templates["management"].instance_type == "m6i.xlarge" &&
      module.eks.launch_templates["dev"].instance_type == "m6i.large" &&
      !contains(keys(jsondecode(module.eks.cni_configuration_values).env), "ENABLE_PREFIX_DELEGATION") &&
      module.managed_backends.mysql_settings.instance_class == "db.t4g.small" &&
      module.managed_backends.mysql_settings.allocated_storage == 30 && module.managed_backends.mysql_settings.backup_retention_period == 7 &&
      module.managed_backends.mysql_settings.deletion_protection && !module.managed_backends.mysql_settings.skip_final_snapshot &&
      length(output.application_secret_arns) == 12 && length(output.monitoring_secret_arns) == 5 &&
      alltrue([for days in values(module.managed_backends.application_secret_recovery_days) : days == 7]) &&
      alltrue([for days in values(module.managed_backends.monitoring_secret_recovery_days) : days == 7]) &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.HostInstanceType == "mq.m7g.large" &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.DeploymentMode == "CLUSTER_MULTI_AZ" &&
      length(jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.SubnetIds) == 3 &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.Search.Properties.EBSOptions.VolumeSize == 50
    )
    error_message = "The architecture profile must preserve the original sizing, backups, deletion guards and three-subnet broker."
  }
}

run "explicit_lab_is_small_and_disposable" {
  command = apply
  variables { deployment_profile = "lab" }
  assert {
    condition = (
      output.deployment_profile == "lab" && output.production_workers_enabled && toset(keys(module.eks.node_groups)) == toset(["management", "dev", "prod"]) &&
      alltrue([for template in values(module.eks.launch_templates) : template.instance_type == "m7i-flex.large"]) &&
      jsondecode(module.eks.cni_configuration_values).env.ENABLE_PREFIX_DELEGATION == "true" &&
      jsondecode(module.eks.cni_configuration_values).env.POD_SECURITY_GROUP_ENFORCING_MODE == "standard" &&
      alltrue([for group in values(module.eks.node_groups) : group.desired_size == 1 && group.max_size == 1]) &&
      module.managed_backends.mysql_settings.instance_class == "db.t4g.micro" && module.managed_backends.mysql_settings.allocated_storage == 20 &&
      module.managed_backends.mysql_settings.backup_retention_period == 1 && !module.managed_backends.mysql_settings.multi_az &&
      !module.managed_backends.mysql_settings.deletion_protection && module.managed_backends.mysql_settings.skip_final_snapshot &&
      length(output.application_secret_arns) == 12 && length(output.monitoring_secret_arns) == 5 &&
      alltrue([for days in values(module.managed_backends.application_secret_recovery_days) : days == 0]) &&
      alltrue([for days in values(module.managed_backends.monitoring_secret_recovery_days) : days == 0]) &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.HostInstanceType == "mq.m7g.medium" &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.DeploymentMode == "SINGLE_INSTANCE" &&
      length(jsondecode(module.managed_backends.cfn_template_body).Resources.RabbitMQ.Properties.SubnetIds) == 1 &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.Search.Properties.EBSOptions.VolumeSize == 10 &&
      jsondecode(module.managed_backends.cfn_template_body).Resources.Redis.Properties.CacheNodeType == "cache.t4g.small"
    )
    error_message = "Lab must keep three small amd64 workers (management, dev, prod), disposable small RDS and a one-subnet broker without changing Redis."
  }
}

run "reject_an_unknown_deployment_profile" {
  command = plan
  variables { deployment_profile = "production" }
  expect_failures = [var.deployment_profile]
}

run "lab_can_disable_production_workers" {
  command = apply
  variables {
    deployment_profile           = "lab"
    deploy_production_node_group = false
  }
  assert {
    condition = (
      output.deployment_profile == "lab" &&
      !output.production_workers_enabled &&
      toset(keys(module.eks.node_groups)) == toset(["management", "dev"]) &&
      toset(keys(module.eks.launch_templates)) == toset(["management", "dev"]) &&
      alltrue([for template in values(module.eks.launch_templates) : template.instance_type == "m7i-flex.large"])
    )
    error_message = "Lab must allow explicitly disabling production workers for a dev-only cluster."
  }
}

run "lab_cannot_expand_mysql" {
  command = plan
  variables {
    deployment_profile   = "lab"
    mysql_instance_class = "db.t4g.small"
  }
  expect_failures = [var.mysql_instance_class]
}

run "dev_only_capacity_omits_production_workers" {
  command = plan
  variables { deploy_production_node_group = false }
  assert {
    condition = alltrue([
      !output.production_workers_enabled,
      toset(keys(module.eks.node_groups)) == toset(["management", "dev"]),
      toset(keys(module.eks.launch_templates)) == toset(["management", "dev"]),
      toset(module.eks.asg_discovery_tag_keys) == toset(["management", "dev"]),
      toset(module.eks.asg_enabled_tag_keys) == toset(["management", "dev"]),
    ])
    error_message = "A dev-only deployment must omit production workers and their launch template/autoscaler tags."
  }
  assert {
    condition = (
      module.eks.node_groups["management"].node_group_name == "management" &&
      module.eks.node_groups["dev"].node_group_name == "dev" &&
      module.eks.node_groups["management"].desired_size == 1 &&
      module.eks.node_groups["dev"].desired_size == 1
    )
    error_message = "Dev-only mode must preserve the existing management/dev addresses, group names and initial capacity."
  }
}

run "reuse_legacy_elasticsearch_role" {
  command = plan

  override_data {
    target = module.managed_backends.data.aws_iam_roles.opensearch[0]
    values = {
      names = ["AWSServiceRoleForAmazonElasticsearchService"]
      arns  = ["arn:aws:iam::111122223333:role/aws-service-role/es.amazonaws.com/AWSServiceRoleForAmazonElasticsearchService"]
    }
  }
}

run "fresh_account_creates_modern_role" {
  command = plan

  variables {
    create_opensearch_service_linked_role = true
  }
  assert {
    condition     = module.managed_backends.opensearch_service_linked_role_count == 1 && module.managed_backends.opensearch_existing_roles_lookup_count == 0
    error_message = "Fresh-account mode must create one role without depending on an existing-role lookup."
  }
  assert {
    condition     = module.managed_backends.opensearch_service_linked_role_service_name == "opensearchservice.amazonaws.com"
    error_message = "The created role must belong to Amazon OpenSearch Service."
  }
}

run "repository_credentials_are_only_read_by_argocd_eso" {
  command = apply

  assert {
    condition = contains(
      jsondecode(module.iam_irsa.eso_argocd_policy).Statement[0].Resource,
      output.monitoring_secret_arns["argocd/repositories"]
    )
    error_message = "Argo CD's ESO reader must be able to read the repository credential container."
  }
  assert {
    condition = alltrue([
      for statement in jsondecode(module.iam_irsa.backend_bootstrap_policy).Statement :
      !contains(statement.Resource, output.monitoring_secret_arns["argocd/repositories"])
    ])
    error_message = "The backend bootstrap Job must not read or overwrite repository credentials."
  }
}

run "all_runtime_roles_use_the_admin_owned_boundary" {
  command = plan
  assert {
    condition = alltrue(concat(
      [module.eks.cluster_role_permissions_boundary == var.terraform_workload_boundary_arn,
      module.eks.node_role_permissions_boundary == var.terraform_workload_boundary_arn],
      [for boundary in module.iam_irsa.workload_role_boundaries : boundary == var.terraform_workload_boundary_arn]
    ))
    error_message = "Every delegated EKS, node and IRSA role must retain the admin-owned permission ceiling."
  }
  assert {
    condition = toset(concat(
      [module.eks.cluster_role_name, module.eks.node_role_name],
      module.iam_irsa.workload_role_names
      )) == toset([
      for arn in one([for statement in jsondecode(file("${path.module}/policies/terraform-infra.json")).Statement : statement if statement.Sid == "ProjectIam"]).Resource :
      reverse(split("/", arn))[0]
    ])
    error_message = "The CI IAM allowlist must cover exactly the runtime roles declared in Terraform."
  }
}

run "reject_an_unreviewed_boundary_arn" {
  command = plan
  variables { terraform_workload_boundary_arn = "arn:aws:iam::111122223333:policy/unreviewed" }
  expect_failures = [var.terraform_workload_boundary_arn]
}

run "reject_a_tampered_boundary_document" {
  command = plan
  override_data {
    target = data.aws_iam_policy.workload_boundary
    values = { policy = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"*\",\"Resource\":\"*\"}]}" }
  }
  expect_failures = [data.aws_iam_policy.workload_boundary]
}

run "parameterized_project_and_region_plan_cleanly" {
  command = plan
  variables {
    project_name                    = "acme-shop"
    aws_region                      = "us-west-2"
    state_bucket                    = "acme-tfstate-2026"
    terraform_workload_boundary_arn = "arn:aws:iam::111122223333:policy/acme-shop-workload-boundary"
    platform_secret_arns = {
      mq_admin     = "arn:aws:secretsmanager:us-west-2:111122223333:secret:mq-offline"
      search_admin = "arn:aws:secretsmanager:us-west-2:111122223333:secret:search-offline"
      redis_dev    = "arn:aws:secretsmanager:us-west-2:111122223333:secret:redis-dev-offline"
      redis_prod   = "arn:aws:secretsmanager:us-west-2:111122223333:secret:redis-prod-offline"
    }
  }
  override_data {
    target = data.aws_iam_policy.workload_boundary
    values = {
      policy = replace(replace(file("policies/workload-boundary.json"), "__AWS_ACCOUNT_ID__", "111122223333"), "__AWS_REGION__", "us-west-2")
    }
  }
  assert {
    condition = (
      output.cluster_name == "acme-shop-eks" &&
      module.vpc.s3_gateway_endpoint_service_name == "com.amazonaws.us-west-2.s3" &&
      aws_s3_bucket_versioning.state.bucket == "acme-tfstate-2026"
    )
    error_message = "Stack must parameterize cluster name, regional S3 endpoint and state bucket via tfvars."
  }
}
