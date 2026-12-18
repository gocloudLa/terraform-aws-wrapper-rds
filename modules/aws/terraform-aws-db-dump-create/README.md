## Description:

This module dumps a database with an AWS Batch job, sanitizes it with SQL scripts and stores the result in an S3 bucket. See [container](container/README.md) for how the jobs work.

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.1.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 4.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 4.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_s3_create_dump"></a> [s3\_create\_dump](#module\_s3\_create\_dump) | terraform-aws-modules/s3-bucket/aws | 5.10.0 |
| <a name="module_s3_sanitize_objects"></a> [s3\_sanitize\_objects](#module\_s3\_sanitize\_objects) | terraform-aws-modules/s3-bucket/aws//modules/object | 5.10.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_batch_compute_environment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/batch_compute_environment) | resource |
| [aws_batch_job_definition.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/batch_job_definition) | resource |
| [aws_batch_job_queue.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/batch_job_queue) | resource |
| [aws_cloudwatch_event_rule.batch_schedule](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.batch_schedule_database](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.batch_schedule](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_event_target.batch_schedule_database](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_log_group.container](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_ecr_repository.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_repository) | resource |
| [aws_iam_instance_profile.imagebuilder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_instance_profile) | resource |
| [aws_iam_role.batch_execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.batch_job](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.eventbridge_batch](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.imagebuilder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.batch_job](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.eventbridge_batch](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.imagebuilder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.batch_execution](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.imagebuilder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_imagebuilder_component.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_component) | resource |
| [aws_imagebuilder_container_recipe.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_container_recipe) | resource |
| [aws_imagebuilder_distribution_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_distribution_configuration) | resource |
| [aws_imagebuilder_image.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_image) | resource |
| [aws_imagebuilder_image_pipeline.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_image_pipeline) | resource |
| [aws_imagebuilder_infrastructure_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_infrastructure_configuration) | resource |
| [aws_security_group.image_builder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_egress_rule.image_builder_all](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_subnet.image_builder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnet) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_assign_public_ip"></a> [assign\_public\_ip](#input\_assign\_public\_ip) | Assign a public IP to container tasks running in awsvpc mode. | `bool` | `false` | no |
| <a name="input_batch_max_vcpus"></a> [batch\_max\_vcpus](#input\_batch\_max\_vcpus) | Maximum vCPUs for the AWS Batch Fargate compute environment. | `number` | `4` | no |
| <a name="input_build_container_image"></a> [build\_container\_image](#input\_build\_container\_image) | Build and publish the container image automatically with AWS Image Builder and ECR. | `bool` | `true` | no |
| <a name="input_cloudwatch_logs_retention_in_days"></a> [cloudwatch\_logs\_retention\_in\_days](#input\_cloudwatch\_logs\_retention\_in\_days) | Specifies the number of days you want to retain log events in the specified log group. Possible values are: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, and 3653. | `number` | `14` | no |
| <a name="input_container_cpu"></a> [container\_cpu](#input\_container\_cpu) | CPU units for container jobs (256, 512, 1024, 2048, 4096). | `number` | `2048` | no |
| <a name="input_container_ephemeral_storage_gib"></a> [container\_ephemeral\_storage\_gib](#input\_container\_ephemeral\_storage\_gib) | Ephemeral storage in GiB for container jobs (21-200). | `number` | `50` | no |
| <a name="input_container_image_uri"></a> [container\_image\_uri](#input\_container\_image\_uri) | Optional ECR image URI override. When set, Image Builder is skipped. | `string` | `""` | no |
| <a name="input_container_memory"></a> [container\_memory](#input\_container\_memory) | Memory in MiB for container jobs. | `number` | `4096` | no |
| <a name="input_container_timeout_minutes"></a> [container\_timeout\_minutes](#input\_container\_timeout\_minutes) | Maximum job runtime in minutes, enforced by AWS Batch. Set to 0 to disable. | `number` | `50` | no |
| <a name="input_create"></a> [create](#input\_create) | Set to create resources | `bool` | `true` | no |
| <a name="input_databases"></a> [databases](#input\_databases) | Databases to dump, keyed by name. Replaces db\_name. | <pre>map(object({<br/>    schedule_expression         = optional(string, "")<br/>    retention_in_days           = optional(number)<br/>    local_path_sanitize_scripts = optional(string, "")<br/>  }))</pre> | `{}` | no |
| <a name="input_db_name"></a> [db\_name](#input\_db\_name) | Name of the destination database | `string` | `""` | no |
| <a name="input_engine"></a> [engine](#input\_engine) | Engine type ( mysql / postgresql). | `string` | `"mysql"` | no |
| <a name="input_engine_major_version"></a> [engine\_major\_version](#input\_engine\_major\_version) | Engine major version, used as the tag of the container parent image (e.g. 16, 11.4, 8.0). | `string` | `""` | no |
| <a name="input_image_builder_instance_type"></a> [image\_builder\_instance\_type](#input\_image\_builder\_instance\_type) | EC2 instance type used by AWS Image Builder to build the container image. | `string` | `"c5.large"` | no |
| <a name="input_image_builder_rebuild_schedule_enabled"></a> [image\_builder\_rebuild\_schedule\_enabled](#input\_image\_builder\_rebuild\_schedule\_enabled) | Enable periodic Image Builder pipeline rebuilds (base image and security updates). | `bool` | `false` | no |
| <a name="input_image_builder_rebuild_schedule_expression"></a> [image\_builder\_rebuild\_schedule\_expression](#input\_image\_builder\_rebuild\_schedule\_expression) | Schedule expression for periodic Image Builder rebuilds when image\_builder\_rebuild\_schedule\_enabled is true. | `string` | `"rate(30 days)"` | no |
| <a name="input_local_db_name"></a> [local\_db\_name](#input\_local\_db\_name) | Local database name inside the container. Defaults to db\_name (same as source) when empty. | `string` | `""` | no |
| <a name="input_local_db_root_password"></a> [local\_db\_root\_password](#input\_local\_db\_root\_password) | Local database root password used inside the container engine. | `string` | `"local_root_password"` | no |
| <a name="input_local_path_sanitize_scripts"></a> [local\_path\_sanitize\_scripts](#input\_local\_path\_sanitize\_scripts) | Local path of the SQL scripts that sanitize the dump before it is published. | `string` | `""` | no |
| <a name="input_name"></a> [name](#input\_name) | Name of your resources | `string` | `""` | no |
| <a name="input_retention_in_days"></a> [retention\_in\_days](#input\_retention\_in\_days) | Specifies the number of days you want to retain dumps in s3 | `number` | `7` | no |
| <a name="input_s3_arn_permission_accounts"></a> [s3\_arn\_permission\_accounts](#input\_s3\_arn\_permission\_accounts) | List of ARNs of root accounts that will be granted access to the bucket | `list(string)` | `[]` | no |
| <a name="input_schedule_expression"></a> [schedule\_expression](#input\_schedule\_expression) | Schedule expression for eventBridge | `string` | `"cron(0 * * * ? *)"` | no |
| <a name="input_secret_arn"></a> [secret\_arn](#input\_secret\_arn) | ARN of the secret holding the database connection. | `string` | `""` | no |
| <a name="input_secret_name"></a> [secret\_name](#input\_secret\_name) | Name of the secret holding the database connection. | `string` | `""` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | A map of tags to add to all resources | `map(string)` | `{}` | no |
| <a name="input_vpc_security_group_ids"></a> [vpc\_security\_group\_ids](#input\_vpc\_security\_group\_ids) | List of security group ids of the job. | `list(string)` | `null` | no |
| <a name="input_vpc_subnet_ids"></a> [vpc\_subnet\_ids](#input\_vpc\_subnet\_ids) | List of subnet ids where the job runs. Usually private or intra subnets. | `list(string)` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_batch_job_definition_arn"></a> [batch\_job\_definition\_arn](#output\_batch\_job\_definition\_arn) | ARN of the AWS Batch job definition. |
| <a name="output_batch_job_definition_name"></a> [batch\_job\_definition\_name](#output\_batch\_job\_definition\_name) | Name of the AWS Batch job definition. |
| <a name="output_batch_job_queue_arn"></a> [batch\_job\_queue\_arn](#output\_batch\_job\_queue\_arn) | ARN of the AWS Batch job queue. |
| <a name="output_container_image_uri"></a> [container\_image\_uri](#output\_container\_image\_uri) | Resolved ECR image URI used by container jobs. |
| <a name="output_ecr_repository_url"></a> [ecr\_repository\_url](#output\_ecr\_repository\_url) | ECR repository URL when Image Builder is enabled. |
| <a name="output_image_builder_pipeline_arn"></a> [image\_builder\_pipeline\_arn](#output\_image\_builder\_pipeline\_arn) | ARN of the Image Builder pipeline when build\_container\_image is enabled. |
| <a name="output_s3_bucket_arn"></a> [s3\_bucket\_arn](#output\_s3\_bucket\_arn) | The ARN of the bucket. Will be of format arn:aws:s3:::bucketname. |
| <a name="output_s3_bucket_id"></a> [s3\_bucket\_id](#output\_s3\_bucket\_id) | The name of the bucket. |
