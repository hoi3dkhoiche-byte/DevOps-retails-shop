# The role is shared by every OpenSearch VPC domain in the account. Reuse an
# existing role by default, including the legacy Elasticsearch role AWS reuses.
data "aws_iam_roles" "opensearch" {
  count       = var.create_opensearch_service_linked_role ? 0 : 1
  name_regex  = "^AWSServiceRoleForAmazon(OpenSearch|Elasticsearch)Service$"
  path_prefix = "/aws-service-role/"
}

resource "aws_iam_service_linked_role" "opensearch" {
  count            = var.create_opensearch_service_linked_role ? 1 : 0
  aws_service_name = "opensearchservice.amazonaws.com"
  lifecycle { prevent_destroy = true }
}

locals {
  opensearch_service_linked_role_arns = [
    "arn:${var.partition}:iam::${var.account_id}:role/aws-service-role/opensearchservice.amazonaws.com/AWSServiceRoleForAmazonOpenSearchService",
    "arn:${var.partition}:iam::${var.account_id}:role/aws-service-role/es.amazonaws.com/AWSServiceRoleForAmazonElasticsearchService",
  ]
  application_secrets = toset(flatten([for env in ["dev", "prod"] : [
    "/retail/${env}/catalog/mysql", "/retail/${env}/cart/mysql", "/retail/${env}/orders/mysql",
    "/retail/${env}/checkout/redis", "/retail/${env}/orders/rabbitmq", "/retail/${env}/catalog/opensearch"
  ]]))
  data_bucket_names = toset(["logs", "backup"])
}

resource "aws_db_subnet_group" "mysql" {
  name       = "${var.project_name}-mysql"
  subnet_ids = var.data_subnet_ids
}

resource "aws_db_parameter_group" "mysql" {
  name_prefix = "retail-mysql84-"
  family      = "mysql8.4"
  parameter {
    name  = "require_secure_transport"
    value = "ON"
  }
}

resource "aws_db_instance" "mysql" {
  identifier                      = "${var.project_name}-mysql"
  engine                          = "mysql"
  engine_version                  = "8.4.11"
  instance_class                  = var.mysql_instance_class
  allocated_storage               = var.mysql_storage_gib
  max_allocated_storage           = var.lab_profile ? 0 : 100
  storage_type                    = "gp3"
  storage_encrypted               = true
  username                        = "retailadmin"
  manage_master_user_password     = true
  db_subnet_group_name            = aws_db_subnet_group.mysql.name
  vpc_security_group_ids          = [var.backend_security_group_ids["mysql"]]
  parameter_group_name            = aws_db_parameter_group.mysql.name
  publicly_accessible             = false
  multi_az                        = var.mysql_multi_az
  backup_retention_period         = var.mysql_backup_days
  backup_window                   = "18:00-19:00"
  maintenance_window              = "sun:19:00-sun:20:00"
  auto_minor_version_upgrade      = false
  deletion_protection             = !var.lab_profile
  skip_final_snapshot             = var.lab_profile
  final_snapshot_identifier       = var.lab_profile ? null : "${var.project_name}-mysql-final"
  enabled_cloudwatch_logs_exports = ["error", "slowquery"]
}

resource "aws_secretsmanager_secret" "application" {
  for_each                = local.application_secrets
  name                    = each.key
  recovery_window_in_days = var.lab_profile ? 0 : 7
}

resource "aws_secretsmanager_secret" "monitoring" {
  for_each                = toset(["grafana/admin", "alertmanager/config", "argocd/admin", "argocd/redis", "argocd/repositories"])
  name                    = "/retail/platform/${each.key}"
  recovery_window_in_days = var.lab_profile ? 0 : 7
}

# CloudFormation resolves Secrets Manager references server-side. Password values
# never enter a Terraform variable, data source, plan, output or state file.
# Populate the platform secrets before applying this stack.
resource "aws_cloudformation_stack" "managed_backends" {
  name       = "${var.project_name}-managed-backends"
  depends_on = [aws_iam_service_linked_role.opensearch, data.aws_iam_roles.opensearch]
  lifecycle {
    precondition {
      condition = var.create_opensearch_service_linked_role || length(setintersection(
        toset(local.opensearch_service_linked_role_arns), try(data.aws_iam_roles.opensearch[0].arns, toset([]))
      )) > 0
      error_message = "OpenSearch VPC domains require the account service-linked role. Reuse an existing OpenSearch/Elasticsearch role, or set create_opensearch_service_linked_role=true for a fresh account. Import an existing modern role before transferring ownership to Terraform."
    }
  }
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = {
      RabbitMQ = {
        Type = "AWS::AmazonMQ::Broker"
        Properties = {
          BrokerName              = "${var.project_name}-rabbitmq"
          EngineType              = "RABBITMQ"
          EngineVersion           = "4.2"
          HostInstanceType        = var.mq_instance_type
          DeploymentMode          = var.mq_deployment_mode
          PubliclyAccessible      = false
          AutoMinorVersionUpgrade = true
          SubnetIds               = [for index in var.mq_subnet_indices : var.data_subnet_ids[index]]
          SecurityGroups          = [var.mq_security_group_id]
          Logs                    = { General = true }
          Users = [{
            Username = "{{resolve:secretsmanager:${var.platform_secret_arns.mq_admin}:SecretString:username}}"
            Password = "{{resolve:secretsmanager:${var.platform_secret_arns.mq_admin}:SecretString:password}}"
          }]
        }
      }
      RedisSubnetGroup = {
        Type       = "AWS::ElastiCache::SubnetGroup"
        Properties = { Description = "Retail private data subnets", SubnetIds = var.data_subnet_ids }
      }
      RedisDefaultUser = {
        Type       = "AWS::ElastiCache::User"
        Properties = { Engine = "redis", UserId = "retail-disabled-default", UserName = "default", AccessString = "off -@all", NoPasswordRequired = true }
      }
      RedisDevUser = {
        Type = "AWS::ElastiCache::User"
        Properties = {
          Engine       = "redis", UserId = "retail-checkout-dev", UserName = "checkout-dev"
          AccessString = "on ~retail:dev:* +get +set +del +ping +info +client"
          Passwords    = ["{{resolve:secretsmanager:${var.platform_secret_arns.redis_dev}:SecretString:password}}"]
        }
      }
      RedisProdUser = {
        Type = "AWS::ElastiCache::User"
        Properties = {
          Engine       = "redis", UserId = "retail-checkout-prod", UserName = "checkout-prod"
          AccessString = "on ~retail:prod:* +get +set +del +ping +info +client"
          Passwords    = ["{{resolve:secretsmanager:${var.platform_secret_arns.redis_prod}:SecretString:password}}"]
        }
      }
      RedisUsers = {
        Type       = "AWS::ElastiCache::UserGroup"
        Properties = { Engine = "redis", UserGroupId = "retail-checkout", UserIds = [{ Ref = "RedisDefaultUser" }, { Ref = "RedisDevUser" }, { Ref = "RedisProdUser" }] }
      }
      Redis = {
        Type = "AWS::ElastiCache::ReplicationGroup"
        Properties = {
          ReplicationGroupId       = "${var.project_name}-redis", ReplicationGroupDescription = "Shared checkout cache with per-environment ACLs"
          Engine                   = "redis", EngineVersion = "7.1", CacheNodeType = "cache.t4g.small", NumCacheClusters = 1
          AutomaticFailoverEnabled = false, MultiAZEnabled = false
          CacheSubnetGroupName     = { Ref = "RedisSubnetGroup" }, SecurityGroupIds = [var.backend_security_group_ids["redis"]]
          AtRestEncryptionEnabled  = true, TransitEncryptionEnabled = true, TransitEncryptionMode = "required"
          SnapshotRetentionLimit   = 7, SnapshotWindow = "18:00-19:00", UserGroupIds = [{ Ref = "RedisUsers" }]
        }
      }
      Search = {
        Type = "AWS::OpenSearchService::Domain"
        Properties = {
          DomainName              = "${var.project_name}-search", EngineVersion = "OpenSearch_3.3"
          ClusterConfig           = { InstanceType = "r8g.medium.search", InstanceCount = 1, ZoneAwarenessEnabled = false }
          EBSOptions              = { EBSEnabled = true, VolumeType = "gp3", VolumeSize = var.search_volume_gib }
          VPCOptions              = { SubnetIds = [var.data_subnet_ids[0]], SecurityGroupIds = [var.backend_security_group_ids["search"]] }
          EncryptionAtRestOptions = { Enabled = true }, NodeToNodeEncryptionOptions = { Enabled = true }
          DomainEndpointOptions   = { EnforceHTTPS = true, TLSSecurityPolicy = "Policy-Min-TLS-1-2-2019-07" }
          AdvancedSecurityOptions = {
            Enabled = true, InternalUserDatabaseEnabled = true
            MasterUserOptions = {
              MasterUserName     = "{{resolve:secretsmanager:${var.platform_secret_arns.search_admin}:SecretString:username}}"
              MasterUserPassword = "{{resolve:secretsmanager:${var.platform_secret_arns.search_admin}:SecretString:password}}"
            }
          }
          AccessPolicies = { Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { AWS = "*" }, Action = "es:ESHttp*", Resource = "arn:aws:es:${var.aws_region}:${var.account_id}:domain/${var.project_name}-search/*" }] }
        }
      }
    }
    Outputs = {
      RabbitMQEndpoint = { Value = { "Fn::Select" = [0, { "Fn::GetAtt" = ["RabbitMQ", "AmqpEndpoints"] }] } }
      RedisEndpoint    = { Value = { "Fn::GetAtt" = ["Redis", "PrimaryEndPoint.Address"] } }
      SearchEndpoint   = { Value = { "Fn::GetAtt" = ["Search", "DomainEndpoint"] } }
    }
  })
}

resource "aws_s3_bucket" "data" {
  for_each = local.data_bucket_names
  bucket   = "${var.project_name}-${var.account_id}-${each.value}"
}

resource "aws_s3_bucket_public_access_block" "data" {
  for_each                = local.data_bucket_names
  bucket                  = aws_s3_bucket.data[each.key].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  for_each = local.data_bucket_names
  bucket   = aws_s3_bucket.data[each.key].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  for_each = local.data_bucket_names
  bucket   = aws_s3_bucket.data[each.key].id
  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload { days_after_initiation = 7 }
  }
}

resource "aws_acm_certificate" "ui" {
  count                     = var.domain == "" ? 0 : 1
  domain_name               = "retail.${var.domain}"
  subject_alternative_names = ["dev.retail.${var.domain}"]
  validation_method         = "DNS"
  lifecycle { create_before_destroy = true }
}

resource "aws_route53_record" "certificate" {
  for_each = var.domain == "" ? {} : { for option in aws_acm_certificate.ui[0].domain_validation_options : option.domain_name => option }
  zone_id  = var.hosted_zone_id
  name     = each.value.resource_record_name
  type     = each.value.resource_record_type
  records  = [each.value.resource_record_value]
  ttl      = 60
}

resource "aws_acm_certificate_validation" "ui" {
  count                   = var.domain == "" ? 0 : 1
  certificate_arn         = aws_acm_certificate.ui[0].arn
  validation_record_fqdns = [for record in aws_route53_record.certificate : record.fqdn]
}
