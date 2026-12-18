# SQL scripts executed after the restore. The dumps stay in the bucket of the source.
module "s3_custom_scripts" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.10.0"

  count = local.condition_create_scripts_bucket ? 1 : 0

  bucket                   = local.scripts_bucket_name
  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  versioning = {
    status     = false
    mfa_delete = false
  }

  tags = var.tags
}

module "s3_custom_scripts_objects" {
  source  = "terraform-aws-modules/s3-bucket/aws//modules/object"
  version = "5.10.0"

  for_each    = local.custom_scripts
  bucket      = module.s3_custom_scripts[0].s3_bucket_id
  key         = each.key
  file_source = each.value
  source_hash = filemd5(each.value)
}
