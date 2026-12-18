/*----------------------------------------------------------------------*/
/* Common |                                                             */
/*----------------------------------------------------------------------*/

variable "metadata" {
  type = any
}

/*----------------------------------------------------------------------*/
/* ALB | Variable Definition                                            */
/*----------------------------------------------------------------------*/

variable "rds_parameters" {
  type        = any
  description = ""
  default     = {}

  validation {
    condition = alltrue(flatten([
      for rds in concat(values(var.rds_parameters), [var.rds_defaults]) : [
        for database in values(try(rds.db_dump_create_databases, {})) : !can(database.local_path_custom_scripts)
      ]
    ]))
    error_message = "db_dump_create_databases does not accept local_path_custom_scripts: set it in db_dump_restore_databases of the RDS being restored."
  }

  validation {
    condition     = alltrue([for rds in concat(values(var.rds_parameters), [var.rds_defaults]) : !can(rds.db_dump_create_local_path_custom_scripts)])
    error_message = "db_dump_create_local_path_custom_scripts was removed: use db_dump_restore_local_path_custom_scripts in the RDS being restored."
  }
}

variable "rds_defaults" {
  description = "Map of default values which will be used for each item."
  type        = any
  default     = {}
}
