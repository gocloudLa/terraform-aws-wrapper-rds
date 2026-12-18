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
/* Source and Network | Variable Definition                             */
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

variable "s3_bucket_name" {
  type        = string
  description = "Name of the bucket where the files are located."
  default     = ""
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
  default     = 1024
}

variable "container_memory" {
  type        = number
  description = "Memory in MiB for container jobs."
  default     = 2048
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
  default     = 21

  validation {
    condition     = var.container_ephemeral_storage_gib >= 21 && var.container_ephemeral_storage_gib <= 200
    error_message = "container_ephemeral_storage_gib must be between 21 and 200."
  }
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

/*----------------------------------------------------------------------*/
/* Restore | Variable Definition                                        */
/*----------------------------------------------------------------------*/

variable "local_path_custom_scripts" {
  type        = string
  description = "Local path of the SQL scripts executed after the restore."
  default     = ""

  validation {
    condition     = var.local_path_custom_scripts == "" ? true : length(fileset(var.local_path_custom_scripts, "*.sql")) > 0
    error_message = "local_path_custom_scripts must contain at least one .sql file at its top level."
  }
}

variable "databases" {
  type = map(object({
    source_db_name            = optional(string, "")
    owner                     = optional(string, "")
    quarantine_user           = optional(string, "")
    quarantine_kill_sessions  = optional(bool, true)
    local_path_custom_scripts = optional(string, "")
  }))
  description = "Databases that can be restored, keyed by target name. Replaces db_name."
  default     = {}

  validation {
    condition = alltrue([
      for db_name, database in var.databases :
      can(regex("^[A-Za-z0-9_][A-Za-z0-9_-]*$", db_name)) && !contains(["all", "none"], db_name) && can(regex("^([A-Za-z0-9_][A-Za-z0-9_-]*)?$", database.source_db_name))
    ])
    error_message = "Keys of databases and source_db_name can only contain letters, numbers, underscores and hyphens, and the keys cannot be \"all\" or \"none\"."
  }

  validation {
    condition     = length(var.databases) == 0 || (var.db_name == "" && var.restore_owner == "" && var.quarantine_user == "" && !var.quarantine_enabled && var.local_path_custom_scripts == "")
    error_message = "databases cannot be combined with db_name, restore_owner, quarantine_enabled, quarantine_user or local_path_custom_scripts: set them inside each database."
  }

  validation {
    condition     = alltrue([for database in values(var.databases) : can(regex("^[A-Za-z0-9_.-]*$", database.owner))])
    error_message = "The owner of each database can only contain letters, numbers, underscores, dots and hyphens."
  }

  validation {
    condition     = alltrue([for database in values(var.databases) : database.owner == "" || !can(regex("mysql|mariadb", var.engine))])
    error_message = "The owner of a database requires a PostgreSQL engine."
  }

  validation {
    condition     = alltrue([for database in values(var.databases) : can(regex("^([A-Za-z0-9_.-]+(@'?[A-Za-z0-9_.%:/-]+'?)?)?$", database.quarantine_user))])
    error_message = "The quarantine_user of each database must be a login name or a MySQL-style user@host."
  }

  validation {
    condition = alltrue([
      for database in values(var.databases) :
      database.local_path_custom_scripts == "" ? true : length(fileset(database.local_path_custom_scripts, "*.sql")) > 0
    ])
    error_message = "Each local_path_custom_scripts in databases must contain at least one .sql file at its top level."
  }
}

variable "restore_owner" {
  type        = string
  description = "PostgreSQL user that will own the restored database and its objects."
  default     = ""

  validation {
    condition     = var.restore_owner == "" || can(regex("^[A-Za-z0-9_.-]+$", var.restore_owner))
    error_message = "restore_owner can only contain letters, numbers, underscores, dots and hyphens."
  }

  validation {
    condition     = var.restore_owner == "" || !can(regex("mysql|mariadb", var.engine))
    error_message = "restore_owner requires a PostgreSQL engine."
  }
}

variable "quarantine_enabled" {
  type        = bool
  description = "Lock an application DB user and kill its sessions before restore, and unlock it afterwards."
  default     = false
}

variable "quarantine_user" {
  type        = string
  description = "User to quarantine: login name or MySQL-style user@host (e.g. appuser or appuser@'%')."
  default     = ""

  validation {
    condition     = !var.quarantine_enabled || trimspace(var.quarantine_user) != ""
    error_message = "quarantine_user is required when quarantine_enabled is true."
  }
}

variable "quarantine_kill_sessions" {
  type        = bool
  description = "Kill all remaining sessions on the target database before DROP DATABASE."
  default     = true
}
