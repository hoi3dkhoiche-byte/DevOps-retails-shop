variable "project_name" {
  description = "Project prefix for IAM role names."
  type        = string
}

variable "aws_region" {
  description = "AWS region for Secrets Manager, ElastiCache and EKS ARNs."
  type        = string
}

variable "account_id" {
  description = "Active AWS account ID."
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name used for cluster autoscaler tags and bootstrap DescribeCluster scope."
  type        = string
}

variable "eks_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer HTTPS URL."
  type        = string
}

variable "workload_boundary_arn" {
  description = "Admin-owned permissions boundary ARN required on all delegated IRSA roles."
  type        = string
}

variable "github_oidc_provider_arn" {
  description = "Existing account-wide GitHub OIDC provider ARN."
  type        = string
}

variable "github_oidc_subject" {
  description = "Exact GitHub Actions OIDC subject allowed to assume the Terraform CI role."
  type        = string
}

variable "terraform_policy_arn" {
  description = "Reviewed primary infrastructure policy ARN attached to the Terraform role."
  type        = string
}

variable "terraform_additional_policy_arns" {
  description = "Additional reviewed infrastructure policy ARNs attached to the Terraform role."
  type        = set(string)
}

variable "lb_policy_json" {
  description = "Reviewed AWS Load Balancer Controller IAM policy JSON."
  type        = string
}

variable "bucket_arns" {
  description = "Map of data bucket ARNs keyed by logs and backup."
  type        = map(string)
}

variable "mysql_master_secret_arn" {
  description = "RDS managed master secret ARN readable by the bootstrap Job."
  type        = string
}

variable "platform_secret_arns" {
  description = "Pre-created Secrets Manager ARNs for managed backend admin/Redis credentials."
  type = object({
    mq_admin     = string
    search_admin = string
    redis_dev    = string
    redis_prod   = string
  })
}

variable "application_secret_arns" {
  description = "Map of application Secrets Manager ARNs."
  type        = map(string)
}

variable "monitoring_secret_arns" {
  description = "Map of monitoring/platform Secrets Manager ARNs."
  type        = map(string)
}
