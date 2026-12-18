locals {
  condition_create                = var.create && (var.db_name != "" || length(var.databases) > 0)
  condition_build_container_image = local.condition_create && var.build_container_image && var.container_image_uri == ""
}
