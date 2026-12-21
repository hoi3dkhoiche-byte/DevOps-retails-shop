output "mysql_endpoint" { value = aws_db_instance.mysql.address }
output "mysql_master_secret_arn" { value = aws_db_instance.mysql.master_user_secret[0].secret_arn }
output "mysql_settings" {
  value = {
    instance_class          = aws_db_instance.mysql.instance_class
    allocated_storage       = aws_db_instance.mysql.allocated_storage
    backup_retention_period = aws_db_instance.mysql.backup_retention_period
    multi_az                = aws_db_instance.mysql.multi_az
    deletion_protection     = aws_db_instance.mysql.deletion_protection
    skip_final_snapshot     = aws_db_instance.mysql.skip_final_snapshot
  }
}
output "backend_endpoints" { value = aws_cloudformation_stack.managed_backends.outputs }
output "cfn_template_body" { value = aws_cloudformation_stack.managed_backends.template_body }
output "application_secret_arns" { value = { for name, secret in aws_secretsmanager_secret.application : name => secret.arn } }
output "application_secret_recovery_days" { value = { for name, secret in aws_secretsmanager_secret.application : name => secret.recovery_window_in_days } }
output "monitoring_secret_arns" { value = { for name, secret in aws_secretsmanager_secret.monitoring : name => secret.arn } }
output "monitoring_secret_recovery_days" { value = { for name, secret in aws_secretsmanager_secret.monitoring : name => secret.recovery_window_in_days } }
output "buckets" { value = { for name, bucket in aws_s3_bucket.data : name => bucket.id } }
output "bucket_arns" { value = { for name, bucket in aws_s3_bucket.data : name => bucket.arn } }
output "certificate_arn" { value = try(aws_acm_certificate_validation.ui[0].certificate_arn, "") }
output "opensearch_service_linked_role_count" { value = length(aws_iam_service_linked_role.opensearch) }
output "opensearch_service_linked_role_service_name" { value = try(aws_iam_service_linked_role.opensearch[0].aws_service_name, "") }
output "opensearch_existing_roles_lookup_count" { value = length(data.aws_iam_roles.opensearch) }
