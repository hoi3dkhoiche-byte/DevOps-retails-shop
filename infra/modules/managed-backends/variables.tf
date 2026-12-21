variable "project_name" {
  description = "Project prefix for RDS, CloudFormation stack, RabbitMQ, Redis, OpenSearch and S3 buckets."
  type        = string
}

variable "aws_region" {
  description = "AWS region for OpenSearch access policies."
  type        = string
}

variable "account_id" {
  description = "Active AWS account ID."
  type        = string
}

variable "partition" {
  description = "Active AWS partition (aws)."
  type        = string
}

variable "data_subnet_ids" {
  description = "Isolated private data subnet IDs for RDS, ElastiCache, Amazon MQ and OpenSearch."
  type        = list(string)
}

variable "backend_security_group_ids" {
  description = "Security group IDs keyed by mysql, redis and search."
  type        = map(string)
}

variable "mq_security_group_id" {
  description = "Security group ID for Amazon MQ."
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

variable "lab_profile" {
  description = "Whether the disposable lab deployment profile is active."
  type        = bool
}

variable "mysql_instance_class" {
  type = string
}

variable "mysql_storage_gib" {
  type = number
}

variable "mysql_backup_days" {
  type = number
}

variable "mysql_multi_az" {
  type = bool
}

variable "mq_instance_type" {
  type = string
}

variable "mq_deployment_mode" {
  type = string
}

variable "mq_subnet_indices" {
  type = list(number)
}

variable "search_volume_gib" {
  type = number
}

variable "create_opensearch_service_linked_role" {
  description = "Create the account-wide OpenSearch service-linked role only for a fresh account."
  type        = bool
}

variable "domain" {
  description = "Optional controlled DNS domain for ACM certificate."
  type        = string
}

variable "hosted_zone_id" {
  description = "Route 53 hosted zone ID when domain is non-empty."
  type        = string
}
