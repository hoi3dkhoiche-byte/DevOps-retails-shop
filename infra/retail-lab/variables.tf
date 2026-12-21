variable "project_name" {
  description = "Project prefix for tags, cluster naming, IAM roles, managed backends and S3 buckets."
  type        = string
  default     = "retail-lab"
  nullable    = false
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.project_name))
    error_message = "project_name must be lowercase letters, digits and hyphens."
  }
}

variable "aws_region" {
  description = "AWS region for the VPC, EKS cluster and managed backends."
  type        = string
  default     = "ap-southeast-1"
  nullable    = false
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "aws_region must be a valid AWS region identifier (for example ap-southeast-1)."
  }
}

variable "state_bucket" {
  description = "Existing S3 bucket storing Terraform state; protected from accidental destruction."
  type        = string
  default     = "manhnguyen1131"
  nullable    = false
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket)) && !strcontains(var.state_bucket, "..")
    error_message = "state_bucket must be a valid S3 bucket name."
  }
}

variable "github_oidc_subject" {
  description = "Exact GitHub Actions OIDC subject permitted to assume the Terraform CI role."
  type        = string
  default     = "repo:hoi3dkhoiche-byte@233548395/DevOps-retails-shop@1433879689:ref:refs/heads/main"
  nullable    = false
}

variable "admin_cidrs" {
  description = "Actual public IPv4 /32 addresses allowed to administer EKS and access the lab UI."
  type        = list(string)
  validation {
    condition = length(var.admin_cidrs) > 0 && alltrue([for cidr in var.admin_cidrs : try(
      can(cidrnetmask(cidr)) && cidr == "${cidrhost(cidr, 0)}/32" && alltrue([
        for blocked in local.admin_blocked_ipv4_cidrs :
        sum([for index, octet in split(".", cidrhost(cidr, 0)) : tonumber(octet) * pow(256, 3 - index)]) <
        sum([for index, octet in split(".", cidrhost(blocked, 0)) : tonumber(octet) * pow(256, 3 - index)]) ||
        sum([for index, octet in split(".", cidrhost(cidr, 0)) : tonumber(octet) * pow(256, 3 - index)]) >
        sum([for index, octet in split(".", cidrhost(blocked, -1)) : tonumber(octet) * pow(256, 3 - index)])
      ]), false)
    ])
    error_message = "Supply real public administration IPv4 /32 addresses; private, documentation, multicast and reserved ranges are not allowed."
  }
}

variable "admin_role_arn" {
  description = "IAM role ARN (not an STS session ARN) granted cluster-admin through an EKS Access Entry."
  type        = string
  validation {
    condition = can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$", var.admin_role_arn)) && !can(regex("(?i)REPLACE|CHANGE_ME|YOUR_", var.admin_role_arn)) && try(
      !contains(["000000000000", "123456789012"], regex("^arn:aws:iam::([0-9]{12}):role/", var.admin_role_arn)[0]) &&
      regex("^arn:aws:iam::([0-9]{12}):role/", var.admin_role_arn)[0] == data.aws_caller_identity.current.account_id, false
    )
    error_message = "Use a real administration IAM role ARN in the active AWS account, without example account IDs or placeholders."
  }
}

variable "addon_versions" {
  description = "Explicit EKS 1.36-compatible builds returned by aws eks describe-addon-versions. No most_recent updates."
  type = object({
    vpc_cni    = string
    coredns    = string
    kube_proxy = string
    ebs_csi    = string
  })
  validation {
    condition     = alltrue([for version in values(var.addon_versions) : can(regex("^v[0-9].*-eksbuild\\.[0-9]+$", version))])
    error_message = "Pin every add-on to a complete EKS build version."
  }
}

variable "platform_secret_arns" {
  description = "Pre-created Secrets Manager credentials; Terraform stores ARNs only. Each secret has username/password."
  type        = object({ mq_admin = string, search_admin = string, redis_dev = string, redis_prod = string })
  validation {
    condition = alltrue([for arn in values(var.platform_secret_arns) :
      can(regex("^arn:aws:secretsmanager:${var.aws_region}:${try(regex("^arn:aws:iam::([0-9]{12}):role/", var.admin_role_arn)[0], "INVALID")}:secret:[A-Za-z0-9/_+=.@-]+$", arn)) &&
      !can(regex("(?i)REPLACE|CHANGE_ME|YOUR_", arn))
    ])
    error_message = "Platform secret ARNs must be non-placeholder Secrets Manager ARNs in the administration account and configured AWS region."
  }
}

variable "domain" {
  description = "Optional controlled DNS domain. Empty means the IP-restricted HTTP lab ingress."
  type        = string
  default     = ""
  validation {
    condition = (var.domain == "" && var.hosted_zone_id == "") || (
      length(var.domain) <= 253 && can(regex("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$", var.domain)) &&
      !anytrue([for suffix in [".example", ".test", ".invalid", ".localhost", ".local"] : endswith(lower(var.domain), suffix)]) &&
      !can(regex("(^|\\.)example\\.(com|net|org)$", lower(var.domain))) && can(regex("^Z[A-Z0-9]+$", var.hosted_zone_id))
    )
    error_message = "Supply a real controlled domain together with its Route 53 hosted zone ID, or leave both empty."
  }
}

variable "hosted_zone_id" {
  type    = string
  default = ""
}

variable "deployment_profile" {
  description = "architecture enables the full design by default; choose lab explicitly for a short-lived dev environment. Review replacements/data loss before changing an existing deployment."
  type        = string
  default     = "architecture"
  nullable    = false
  validation {
    condition     = contains(["lab", "architecture"], var.deployment_profile)
    error_message = "deployment_profile must be lab or architecture."
  }
}

variable "mysql_instance_class" {
  description = "Optional architecture-profile override. The lab profile uses db.t4g.micro."
  type        = string
  default     = null
  validation {
    condition     = var.deployment_profile == "architecture" || var.mysql_instance_class == null || var.mysql_instance_class == "db.t4g.micro"
    error_message = "The lab profile requires db.t4g.micro; use architecture for a reviewed override."
  }
}

variable "mysql_multi_az" {
  type     = bool
  default  = false
  nullable = false
  validation {
    condition     = var.deployment_profile == "architecture" || !var.mysql_multi_az
    error_message = "The lab profile uses a Single-AZ database."
  }
}

variable "deploy_production_node_group" {
  description = "Defaults to true for both lab and architecture; set false explicitly for a dev-only cluster. Disabling an existing group destroys its workers."
  type        = bool
  default     = null
}

variable "create_opensearch_service_linked_role" {
  description = "Create the account-wide OpenSearch service-linked role only for a fresh account. False reuses an existing OpenSearch or legacy Elasticsearch role; import before enabling for an existing role."
  type        = bool
  default     = false
}

variable "github_oidc_provider_arn" {
  description = "Existing account-wide GitHub OIDC provider ARN, created once by the administrator."
  type        = string
  validation {
    condition     = var.github_oidc_provider_arn == "arn:aws:iam::${try(regex("^arn:aws:iam::([0-9]{12}):role/", var.admin_role_arn)[0], "INVALID")}:oidc-provider/token.actions.githubusercontent.com"
    error_message = "Use the token.actions.githubusercontent.com OIDC provider in the administration account."
  }
}

# Operator supplies an explicit reviewed AWS infrastructure policy during bootstrap.
# Application CI is never granted this role or an EKS Access Entry.
variable "terraform_policy_arn" {
  description = "Reviewed infrastructure policy attached to the dedicated GitHub Terraform role."
  type        = string
  validation {
    condition = can(regex("^arn:aws:iam::[0-9]{12}:policy/[A-Za-z0-9+=,.@_/-]+$", var.terraform_policy_arn)) && !strcontains(lower(var.terraform_policy_arn), "replace") && try(
      split(":", var.terraform_policy_arn)[4] == split(":", var.admin_role_arn)[4], false
    )
    error_message = "Use the reviewed customer-managed infrastructure policy ARN in the administration role's account, without placeholders."
  }
}

variable "terraform_additional_policy_arns" {
  description = "Additional reviewed infrastructure policy parts when the complete policy exceeds the IAM managed-policy size limit."
  type        = set(string)
  default     = []
  validation {
    condition = length(var.terraform_additional_policy_arns) <= 9 && !contains(var.terraform_additional_policy_arns, var.terraform_policy_arn) && alltrue([
      for arn in var.terraform_additional_policy_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:policy/[A-Za-z0-9+=,.@_/-]+$", arn)) && !strcontains(lower(arn), "replace") && try(
        split(":", arn)[4] == split(":", var.admin_role_arn)[4], false
      )
    ])
    error_message = "Use at most nine distinct additional reviewed policy ARNs in the administration role's account; exclude the primary policy and placeholders."
  }
}

locals {
  admin_blocked_ipv4_cidrs = [
    "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16",
    "172.16.0.0/12", "192.0.0.0/24", "192.0.2.0/24", "192.88.99.0/24", "192.168.0.0/16",
    "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "224.0.0.0/4", "240.0.0.0/4",
  ]
  name                 = "${var.project_name}-eks"
  azs                  = ["${var.aws_region}a", "${var.aws_region}b", "${var.aws_region}c"]
  public_cidrs         = ["10.0.10.0/24", "10.0.20.0/24", "10.0.30.0/24"]
  app_cidrs            = ["10.0.40.0/22", "10.0.60.0/22", "10.0.80.0/22"]
  data_cidrs           = ["10.0.100.0/24", "10.0.110.0/24", "10.0.120.0/24"]
  lab_profile          = var.deployment_profile == "lab"
  production_workers   = var.deploy_production_node_group == null ? true : var.deploy_production_node_group
  mysql_instance_class = var.mysql_instance_class == null ? (local.lab_profile ? "db.t4g.micro" : "db.t4g.small") : var.mysql_instance_class
  mysql_storage_gib    = local.lab_profile ? 20 : 30
  mysql_backup_days    = local.lab_profile ? 1 : 7
  mq_instance_type     = local.lab_profile ? "mq.m7g.medium" : "mq.m7g.large"
  mq_deployment_mode   = local.lab_profile ? "SINGLE_INSTANCE" : "CLUSTER_MULTI_AZ"
  mq_subnet_indices    = local.lab_profile ? [0] : [0, 1, 2]
  search_volume_gib    = local.lab_profile ? 10 : 50
  architecture_groups = {
    management = { instance = "m6i.xlarge", disk = 80, maximum = 2, subnets = [0] }
    dev        = { instance = "m6i.large", disk = 50, maximum = 2, subnets = [0, 1, 2] }
    prod       = { instance = "m6i.large", disk = 50, maximum = 3, subnets = [0, 1, 2] }
  }
  lab_groups = {
    management = { instance = "m7i-flex.large", disk = 30, maximum = 1, subnets = [0] }
    dev        = { instance = "m7i-flex.large", disk = 30, maximum = 1, subnets = [0, 1, 2] }
    prod       = { instance = "m7i-flex.large", disk = 30, maximum = 1, subnets = [0, 1, 2] }
  }
  groups = { for name, group in(local.lab_profile ? local.lab_groups : local.architecture_groups) :
    name => group if name != "prod" || local.production_workers
  }
}
