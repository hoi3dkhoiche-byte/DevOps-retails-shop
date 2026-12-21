mock_provider "aws" {
  mock_data "aws_iam_roles" {
    defaults = {
      names = ["AWSServiceRoleForAmazonOpenSearchService"]
      arns  = ["arn:aws:iam::111122223333:role/aws-service-role/opensearchservice.amazonaws.com/AWSServiceRoleForAmazonOpenSearchService"]
    }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:rds-master-offline" }] }
  }
}

variables {
  project_name               = "retail-lab"
  aws_region                 = "ap-southeast-1"
  account_id                 = "111122223333"
  partition                  = "aws"
  data_subnet_ids            = ["subnet-01111111111111111", "subnet-02222222222222222", "subnet-03333333333333333"]
  backend_security_group_ids = { mysql = "sg-01111111111111111", redis = "sg-02222222222222222", search = "sg-03333333333333333" }
  mq_security_group_id       = "sg-04444444444444444"
  platform_secret_arns = {
    mq_admin     = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:mq-offline"
    search_admin = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:search-offline"
    redis_dev    = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:redis-dev-offline"
    redis_prod   = "arn:aws:secretsmanager:ap-southeast-1:111122223333:secret:redis-prod-offline"
  }
  lab_profile                           = false
  mysql_instance_class                  = "db.t4g.small"
  mysql_storage_gib                     = 30
  mysql_backup_days                     = 7
  mysql_multi_az                        = false
  mq_instance_type                      = "mq.m7g.large"
  mq_deployment_mode                    = "CLUSTER_MULTI_AZ"
  mq_subnet_indices                     = [0, 1, 2]
  search_volume_gib                     = 50
  create_opensearch_service_linked_role = false
  domain                                = ""
  hosted_zone_id                        = ""
}

run "missing_account_role_stops_plan" {
  command = plan
  module {
    source = "../modules/managed-backends"
  }
  override_data {
    target = data.aws_iam_roles.opensearch[0]
    values = { names = [], arns = [] }
  }
  expect_failures = [aws_cloudformation_stack.managed_backends]
}

run "same_named_role_on_wrong_path_stops_plan" {
  command = plan
  module {
    source = "../modules/managed-backends"
  }
  override_data {
    target = data.aws_iam_roles.opensearch[0]
    values = {
      names = ["AWSServiceRoleForAmazonOpenSearchService"]
      arns  = ["arn:aws:iam::111122223333:role/incorrect/AWSServiceRoleForAmazonOpenSearchService"]
    }
  }
  expect_failures = [aws_cloudformation_stack.managed_backends]
}
