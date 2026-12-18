locals {
  condition_create                = var.create && (var.db_name != "" || length(var.databases) > 0) && var.s3_bucket_name != ""
  condition_create_scripts_bucket = local.condition_create && anytrue([for database in values(local.databases) : database.local_path_custom_scripts != ""])
  condition_build_container_image = local.condition_create && var.build_container_image && var.container_image_uri == ""
}
