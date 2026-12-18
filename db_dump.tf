/*----------------------------------------------------------------------*/
/* DB DUMP CREATE                                                       */
/*----------------------------------------------------------------------*/
module "db_dump_create" {
  source = "./modules/aws/terraform-aws-db-dump-create/"

  for_each = var.rds_parameters

  create = try(each.value.enable_db_dump_create, var.rds_defaults.enable_db_dump_create, false)
  name   = "${local.common_name}-${each.key}-db-dump-create"
  engine = try(each.value.engine, var.rds_defaults.engine, null)

  vpc_subnet_ids         = data.aws_subnets.this[each.key].ids
  vpc_security_group_ids = [data.aws_security_group.default[each.key].id]

  secret_name = try(each.value.secret.name, var.rds_defaults.secret.name, "rds-${local.common_name}-${each.key}")
  secret_arn  = try(aws_secretsmanager_secret.this[each.key].arn, null)
  db_name     = try(each.value.db_dump_create_db_name, var.rds_defaults.db_dump_create_db_name, "")
  databases   = try(each.value.db_dump_create_databases, var.rds_defaults.db_dump_create_databases, {})

  cloudwatch_logs_retention_in_days = try(each.value.cloudwatch_logs_retention_in_days, var.rds_defaults.cloudwatch_logs_retention_in_days, 14)

  schedule_expression         = try(each.value.db_dump_create_schedule_expression, var.rds_defaults.db_dump_create_schedule_expression, "cron(0 5 * * ? *)")
  s3_arn_permission_accounts  = try(each.value.db_dump_create_s3_arn_permission_accounts, var.rds_defaults.db_dump_create_s3_arn_permission_accounts, [])
  retention_in_days           = try(each.value.db_dump_create_retention_in_days, var.rds_defaults.db_dump_create_retention_in_days, 2)
  local_path_sanitize_scripts = try(each.value.db_dump_create_local_path_sanitize_scripts, var.rds_defaults.db_dump_create_local_path_sanitize_scripts, "")

  engine_major_version                      = try(each.value.major_engine_version, var.rds_defaults.major_engine_version, "10.6")
  build_container_image                     = try(each.value.db_dump_create_build_container_image, var.rds_defaults.db_dump_create_build_container_image, true)
  container_image_uri                       = try(each.value.db_dump_create_container_image_uri, var.rds_defaults.db_dump_create_container_image_uri, "")
  container_cpu                             = try(each.value.db_dump_create_container_cpu, var.rds_defaults.db_dump_create_container_cpu, 2048)
  container_memory                          = try(each.value.db_dump_create_container_memory, var.rds_defaults.db_dump_create_container_memory, 4096)
  assign_public_ip                          = try(each.value.db_dump_create_assign_public_ip, var.rds_defaults.db_dump_create_assign_public_ip, false)
  container_timeout_minutes                 = try(each.value.db_dump_create_container_timeout_minutes, var.rds_defaults.db_dump_create_container_timeout_minutes, 50)
  container_ephemeral_storage_gib           = try(each.value.db_dump_create_container_ephemeral_storage_gib, var.rds_defaults.db_dump_create_container_ephemeral_storage_gib, 50)
  local_db_name                             = try(each.value.db_dump_create_local_db_name, var.rds_defaults.db_dump_create_local_db_name, "")
  local_db_root_password                    = try(each.value.db_dump_create_local_db_root_password, var.rds_defaults.db_dump_create_local_db_root_password, "local_root_password")
  batch_max_vcpus                           = try(each.value.db_dump_create_batch_max_vcpus, var.rds_defaults.db_dump_create_batch_max_vcpus, 4)
  image_builder_instance_type               = try(each.value.db_dump_create_image_builder_instance_type, var.rds_defaults.db_dump_create_image_builder_instance_type, "c5.large")
  image_builder_rebuild_schedule_enabled    = try(each.value.db_dump_create_image_builder_rebuild_schedule_enabled, var.rds_defaults.db_dump_create_image_builder_rebuild_schedule_enabled, false)
  image_builder_rebuild_schedule_expression = try(each.value.db_dump_create_image_builder_rebuild_schedule_expression, var.rds_defaults.db_dump_create_image_builder_rebuild_schedule_expression, "rate(30 days)")

  tags = merge(local.common_tags, try(each.value.tags, var.rds_defaults.tags, null))
}

/*----------------------------------------------------------------------*/
/* DB DUMP RESTORE                                                      */
/*----------------------------------------------------------------------*/
module "db_dump_restore" {
  source = "./modules/aws/terraform-aws-db-dump-restore/"

  for_each = var.rds_parameters

  create = try(each.value.enable_db_dump_restore, var.rds_defaults.enable_db_dump_restore, false)
  name   = "${local.common_name}-${each.key}-db-dump-restore"
  engine = try(each.value.engine, var.rds_defaults.engine, null)

  vpc_subnet_ids         = data.aws_subnets.this[each.key].ids
  vpc_security_group_ids = [data.aws_security_group.default[each.key].id]

  secret_name = try(each.value.secret.name, var.rds_defaults.secret.name, "rds-${local.common_name}-${each.key}")
  secret_arn  = try(aws_secretsmanager_secret.this[each.key].arn, null)
  db_name     = try(each.value.db_dump_restore_db_name, var.rds_defaults.db_dump_restore_db_name, "")
  databases   = try(each.value.db_dump_restore_databases, var.rds_defaults.db_dump_restore_databases, {})

  cloudwatch_logs_retention_in_days = try(each.value.cloudwatch_logs_retention_in_days, var.rds_defaults.cloudwatch_logs_retention_in_days, 14)

  s3_bucket_name = try(each.value.db_dump_restore_s3_bucket_name, var.rds_defaults.db_dump_restore_s3_bucket_name, "")

  engine_major_version                      = try(each.value.major_engine_version, var.rds_defaults.major_engine_version, "10.6")
  build_container_image                     = try(each.value.db_dump_restore_build_container_image, var.rds_defaults.db_dump_restore_build_container_image, true)
  container_image_uri                       = try(each.value.db_dump_restore_container_image_uri, var.rds_defaults.db_dump_restore_container_image_uri, "")
  container_cpu                             = try(each.value.db_dump_restore_container_cpu, var.rds_defaults.db_dump_restore_container_cpu, 1024)
  container_memory                          = try(each.value.db_dump_restore_container_memory, var.rds_defaults.db_dump_restore_container_memory, 2048)
  assign_public_ip                          = try(each.value.db_dump_restore_assign_public_ip, var.rds_defaults.db_dump_restore_assign_public_ip, false)
  container_timeout_minutes                 = try(each.value.db_dump_restore_container_timeout_minutes, var.rds_defaults.db_dump_restore_container_timeout_minutes, 50)
  container_ephemeral_storage_gib           = try(each.value.db_dump_restore_container_ephemeral_storage_gib, var.rds_defaults.db_dump_restore_container_ephemeral_storage_gib, 21)
  batch_max_vcpus                           = try(each.value.db_dump_restore_batch_max_vcpus, var.rds_defaults.db_dump_restore_batch_max_vcpus, 4)
  image_builder_instance_type               = try(each.value.db_dump_restore_image_builder_instance_type, var.rds_defaults.db_dump_restore_image_builder_instance_type, "c5.large")
  image_builder_rebuild_schedule_enabled    = try(each.value.db_dump_restore_image_builder_rebuild_schedule_enabled, var.rds_defaults.db_dump_restore_image_builder_rebuild_schedule_enabled, false)
  image_builder_rebuild_schedule_expression = try(each.value.db_dump_restore_image_builder_rebuild_schedule_expression, var.rds_defaults.db_dump_restore_image_builder_rebuild_schedule_expression, "rate(30 days)")

  local_path_custom_scripts = try(each.value.db_dump_restore_local_path_custom_scripts, var.rds_defaults.db_dump_restore_local_path_custom_scripts, "")

  restore_owner = try(each.value.db_dump_restore_owner, var.rds_defaults.db_dump_restore_owner, "")

  quarantine_enabled       = try(each.value.db_dump_restore_quarantine_enabled, var.rds_defaults.db_dump_restore_quarantine_enabled, false)
  quarantine_user          = try(each.value.db_dump_restore_quarantine_user, var.rds_defaults.db_dump_restore_quarantine_user, "")
  quarantine_kill_sessions = try(each.value.db_dump_restore_quarantine_kill_sessions, var.rds_defaults.db_dump_restore_quarantine_kill_sessions, true)

  tags = merge(local.common_tags, try(each.value.tags, var.rds_defaults.tags, null))
}
