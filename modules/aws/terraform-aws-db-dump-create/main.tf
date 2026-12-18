module "s3_create_dump" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.10.0"

  count = local.condition_create ? 1 : 0

  bucket                   = var.name
  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  versioning = {
    status     = false
    mfa_delete = false
  }

  attach_policy = length(var.s3_arn_permission_accounts) > 0
  policy = length(var.s3_arn_permission_accounts) > 0 ? jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCrossAccountAccess"
        Effect = "Allow"
        Principal = {
          AWS = var.s3_arn_permission_accounts
        }
        Action = ["s3:GetObject", "s3:ListBucket"]
        Resource = [
          "${module.s3_create_dump[0].s3_bucket_arn}",
          "${module.s3_create_dump[0].s3_bucket_arn}/*"
        ]
      },
      {
        Sid    = "DenyCrossAccountWrite"
        Effect = "Deny"
        Principal = {
          AWS = var.s3_arn_permission_accounts
        }
        Action = [
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:PutObjectAcl",
          "s3:DeleteObjectVersion",
          "s3:AbortMultipartUpload"
        ]
        Resource = [
          "${module.s3_create_dump[0].s3_bucket_arn}",
          "${module.s3_create_dump[0].s3_bucket_arn}/*"
        ]
      }
    ]
  }) : null

  lifecycle_rule = [
    for db_name, database in local.databases : {
      id      = "delete_${database.prefix != "" ? "${db_name}_" : ""}files_after_${database.retention_in_days}_days"
      enabled = true
      filter = {
        prefix = "${database.prefix}history/"
      }

      expiration = {
        days = database.retention_in_days
      }
    }
  ]
}

module "s3_sanitize_objects" {
  source  = "terraform-aws-modules/s3-bucket/aws//modules/object"
  version = "5.10.0"

  for_each    = local.sanitize_scripts
  bucket      = module.s3_create_dump[0].s3_bucket_id
  key         = each.value.key
  file_source = each.value.source
  source_hash = filemd5(each.value.source)
}
