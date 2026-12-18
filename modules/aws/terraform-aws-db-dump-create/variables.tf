/*----------------------------------------------------------------------*/
/* General | Variable Definition                                        */
/*----------------------------------------------------------------------*/

variable "create" {
  type        = bool
  description = "Set to create resources"
  default     = true
}

variable "name" {
  type        = string
  description = "Name of your resources"
  default     = ""
}

variable "tags" {
  description = "A map of tags to add to all resources"
  type        = map(string)
  default     = {}
}

variable "engine" {
  description = "Engine type ( mysql / postgresql)."
  type        = string
  default     = "mysql"
}

/*----------------------------------------------------------------------*/
/* Dump | Variable Definition                                           */
/*----------------------------------------------------------------------*/

variable "vpc_subnet_ids" {
  description = "List of subnet ids where the job runs. Usually private or intra subnets."
  type        = list(string)
  default     = null
}

variable "vpc_security_group_ids" {
  description = "List of security group ids of the job."
  type        = list(string)
  default     = null
}

variable "cloudwatch_logs_retention_in_days" {
  description = "Specifies the number of days you want to retain log events in the specified log group. Possible values are: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, and 3653."
  type        = number
  default     = 14
}

variable "schedule_expression" {
  type        = string
  description = "Schedule expression for eventBridge"
  default     = "cron(0 * * * ? *)" #1hour
}

variable "s3_arn_permission_accounts" {
  type        = list(string)
  description = "List of ARNs of root accounts that will be granted access to the bucket"
  default     = []
}

variable "retention_in_days" {
  type        = number
  description = "Specifies the number of days you want to retain dumps in s3"
  default     = 7
}

variable "local_path_sanitize_scripts" {
  type        = string
  description = "Local path of the SQL scripts that sanitize the dump before it is published."
  default     = ""

  validation {
    condition     = var.local_path_sanitize_scripts == "" ? true : length(fileset(var.local_path_sanitize_scripts, "**/*.sql")) > 0
    error_message = "local_path_sanitize_scripts must contain at least one .sql file."
  }
}

variable "secret_name" {
  type        = string
  description = "Name of the secret holding the database connection."
  default     = ""
}

variable "secret_arn" {
  type        = string
  description = "ARN of the secret holding the database connection."
  default     = ""
}

variable "db_name" {
  type        = string
  description = "Name of the destination database"
  default     = ""
}

variable "databases" {
  type = map(object({
    schedule_expression         = optional(string, "")
    retention_in_days           = optional(number)
    local_path_sanitize_scripts = optional(string, "")
  }))
  description = "Databases to dump, keyed by name. Replaces db_name."
  default     = {}

  validation {
    condition     = alltrue([for db_name in keys(var.databases) : can(regex("^[A-Za-z0-9_][A-Za-z0-9_-]*$", db_name)) && !contains(["all", "none"], db_name)])
    error_message = "Keys of databases can only contain letters, numbers, underscores and hyphens, and cannot be \"all\" or \"none\"."
  }

  validation {
    condition     = length(var.databases) == 0 || (var.db_name == "" && var.local_db_name == "" && var.local_path_sanitize_scripts == "")
    error_message = "databases cannot be combined with db_name, local_db_name or local_path_sanitize_scripts."
  }

  validation {
    condition = alltrue([
      for database in values(var.databases) :
      database.local_path_sanitize_scripts == "" ? true : length(fileset(database.local_path_sanitize_scripts, "**/*.sql")) > 0
    ])
    error_message = "Each local_path_sanitize_scripts in databases must contain at least one .sql file."
  }
}

/*----------------------------------------------------------------------*/
/* Compute | Variable Definition                                        */
/*----------------------------------------------------------------------*/

variable "engine_major_version" {
  type        = string
  description = "Engine major version, used as the tag of the container parent image (e.g. 16, 11.4, 8.0)."
  default     = ""

  validation {
    condition     = !var.create || var.engine_major_version != "" || var.container_image_uri != "" || !var.build_container_image
    error_message = "engine_major_version is required when the container image is built by Image Builder."
  }
}

variable "build_container_image" {
  type        = bool
  description = "Build and publish the container image automatically with AWS Image Builder and ECR."
  default     = true

  validation {
    condition     = !var.create || var.build_container_image || var.container_image_uri != ""
    error_message = "Either build_container_image must be true or container_image_uri must be provided."
  }
}

variable "container_image_uri" {
  type        = string
  description = "Optional ECR image URI override. When set, Image Builder is skipped."
  default     = ""
}

variable "container_cpu" {
  type        = number
  description = "CPU units for container jobs (256, 512, 1024, 2048, 4096)."
  default     = 2048
}

variable "container_memory" {
  type        = number
  description = "Memory in MiB for container jobs."
  default     = 4096
}

variable "assign_public_ip" {
  type        = bool
  description = "Assign a public IP to container tasks running in awsvpc mode."
  default     = false
}

variable "container_timeout_minutes" {
  type        = number
  description = "Maximum job runtime in minutes, enforced by AWS Batch. Set to 0 to disable."
  default     = 50

  validation {
    condition     = var.container_timeout_minutes == 0 || var.container_timeout_minutes >= 1
    error_message = "container_timeout_minutes must be 0 (disabled) or at least 1."
  }
}

variable "container_ephemeral_storage_gib" {
  type        = number
  description = "Ephemeral storage in GiB for container jobs (21-200)."
  default     = 50

  validation {
    condition     = var.container_ephemeral_storage_gib >= 21 && var.container_ephemeral_storage_gib <= 200
    error_message = "container_ephemeral_storage_gib must be between 21 and 200."
  }
}

variable "local_db_name" {
  type        = string
  description = "Local database name inside the container. Defaults to db_name (same as source) when empty."
  default     = ""
}

variable "local_db_root_password" {
  type        = string
  description = "Local database root password used inside the container engine."
  default     = "local_root_password"
  sensitive   = true
}

variable "batch_max_vcpus" {
  type        = number
  description = "Maximum vCPUs for the AWS Batch Fargate compute environment."
  default     = 4
}

variable "image_builder_instance_type" {
  type        = string
  description = "EC2 instance type used by AWS Image Builder to build the container image."
  default     = "c5.large"
}

variable "image_builder_rebuild_schedule_enabled" {
  type        = bool
  description = "Enable periodic Image Builder pipeline rebuilds (base image and security updates)."
  default     = false
}

variable "image_builder_rebuild_schedule_expression" {
  type        = string
  description = "Schedule expression for periodic Image Builder rebuilds when image_builder_rebuild_schedule_enabled is true."
  default     = "rate(30 days)"
}
