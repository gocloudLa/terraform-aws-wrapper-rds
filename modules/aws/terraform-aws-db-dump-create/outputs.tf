# AWS Batch
output "batch_job_queue_arn" {
  description = "ARN of the AWS Batch job queue."
  value       = try(aws_batch_job_queue.this[0].arn, "")
}

output "batch_job_definition_arn" {
  description = "ARN of the AWS Batch job definition."
  value       = try(aws_batch_job_definition.this[0].arn, "")
}

output "batch_job_definition_name" {
  description = "Name of the AWS Batch job definition."
  value       = try(aws_batch_job_definition.this[0].name, "")
}

# Image Builder / ECR
output "container_image_uri" {
  description = "Resolved ECR image URI used by container jobs."
  value       = local.condition_create ? local.resolved_container_image_uri : ""
}

output "ecr_repository_url" {
  description = "ECR repository URL when Image Builder is enabled."
  value       = try(aws_ecr_repository.this[0].repository_url, "")
}

output "image_builder_pipeline_arn" {
  description = "ARN of the Image Builder pipeline when build_container_image is enabled."
  value       = try(aws_imagebuilder_image_pipeline.this[0].arn, "")
}

# S3
output "s3_bucket_id" {
  description = "The name of the bucket."
  value       = try(module.s3_create_dump[0].s3_bucket_id, "")
}

output "s3_bucket_arn" {
  description = "The ARN of the bucket. Will be of format arn:aws:s3:::bucketname."
  value       = try(module.s3_create_dump[0].s3_bucket_arn, "")
}
