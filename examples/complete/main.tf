module "wrapper_rds" {
  source = "../../"

  metadata = local.metadata

  rds_parameters = {
    "mariadb-00" = {

      engine               = "mariadb"
      engine_version       = "11.4"
      major_engine_version = "11.4"
      family               = "mariadb11.4"
      # DEBUG
      deletion_protection = false
      apply_immediately   = true
      skip_final_snapshot = true

      subnet_ids = data.aws_subnets.public.ids # Default: ""
      # subnet_name                 = "${local.common_name_prefix}-public*" # Default: "${local.common_name_prefix}-private*"
      # defalut_security_group_name = "${local.common_name_prefix}-shared-default" # Default: "${local.common_name_prefix}-default"
      publicly_accessible = true
      ingress_with_cidr_blocks = [
        {
          rule        = "mysql-tcp"
          cidr_blocks = "0.0.0.0/0"
        }
      ]

      dns_records = {
        "" = {
          # zone_name    = local.zone_private
          # private_zone = true
          # DEBUG
          zone_name    = local.zone_public
          private_zone = false
        }
      }

      parameters = [
        {
          name  = "max_connections"
          value = "150"
        }
      ]
      maintenance_window      = "Sun:04:00-Sun:06:00"
      backup_window           = "03:00-03:30"
      backup_retention_period = "7"

      ## ENABLE DB BACKUP TO S3
      enable_db_dump_create              = true
      db_dump_create_schedule_expression = "cron(0 * * * ? *)" # Default: cron(0 5 * * ? *) — 02:00 UTC-3 daily.
      db_dump_create_retention_in_days   = 7                   # Default: 2
      db_dump_create_databases = {
        "mydb1" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/mariadb/mydb1/sanitize"
        }
        "mydb2" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/mariadb/mydb2/sanitize"
          schedule_expression         = "cron(30 * * * ? *)" # Default: db_dump_create_schedule_expression
          retention_in_days           = 3                    # Default: db_dump_create_retention_in_days
        }
        "mydb3" = {} # Published without sanitization
      }
      # db_dump_create_s3_arn_permission_accounts = [
      #   "arn:aws:iam::123456789012:root", # Must be an existing account, S3 rejects the policy otherwise.
      # ]

      ## ENABLE DB RESTORE FROM S3
      # Restores the dumps of another RDS (for example production) into this one. Never point it to the
      # dump bucket of this same RDS: the restore replaces the databases.
      # The target databases must exist: create them with db_management.
      # Needs log_bin_trust_function_creators = 1 (parameters) if the dumps contain triggers or functions.
      # Choose what to restore in each job:
      #   aws batch submit-job --job-name restore \
      #     --job-queue dmc-lab-example-mariadb-00-db-dump-restore \
      #     --job-definition dmc-lab-example-mariadb-00-db-dump-restore \
      #     --parameters '{"databases":"mydb1,mydb2"}' # or "all"
      # enable_db_dump_restore         = true
      # db_dump_restore_s3_bucket_name = "dmc-prd-mariadb-00-db-dump-create"
      # db_dump_restore_databases = {
      #   "mydb1" = {
      #     quarantine_user           = "user1@%"                                         # Locked during the restore
      #     local_path_custom_scripts = "${path.module}/content/custom_sql/mariadb/mydb1" # Executed after the restore
      #   }
      #   "mydb2" = {
      #     quarantine_user          = "user2@%"
      #     quarantine_kill_sessions = false # Default: true — only the sessions of user2 are killed.
      #   }
      #   "mydb3_copy" = {
      #     source_db_name = "mydb3" # Default: same name
      #   }
      # }

      # DB MANAGEMENT
      enable_db_management                    = true
      enable_db_management_logs_notifications = true
      # db_management_logs_notifications_lambda_name = "dmc-prd-notifications"
      # db_management_parameter_store_tier = "Standard" # Standard, Advanced, Intelligent-Tiering
      db_management_parameters = {
        databases = [
          {
            name    = "mydb1"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          },
          {
            name    = "mydb2"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          },
          {
            name    = "mydb3"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          }
        ],
        users = [
          {
            username = "user1"
            host     = "%"
            password = "password1"
            grants = [
              {
                database   = "mydb1"
                table      = "*"
                privileges = "ALL"
              },
              {
                database   = "mydb2"
                table      = "*"
                privileges = "SELECT, UPDATE"
              }
            ]
          },
          {
            username = "user2"
            host     = "%"
            password = "password2"
            grants = [
              {
                database   = "mydb2"
                table      = "*"
                privileges = "ALL"
              }
            ]
          }
        ],
        excluded_users = ["rdsadmin", "root", "mariadb.sys", "healthcheck", "rds_superuser_role", "mysql.infoschema", "mysql.session", "mysql.sys"]
      }
    }

    "mysql-00" = {
      engine               = "mysql"
      engine_version       = "8.0"
      major_engine_version = "8.0"
      family               = "mysql8.0"

      # DEBUG
      deletion_protection = false
      apply_immediately   = true
      skip_final_snapshot = true

      subnet_ids          = data.aws_subnets.public.ids
      publicly_accessible = true
      ingress_with_cidr_blocks = [
        {
          rule        = "mysql-tcp"
          cidr_blocks = "0.0.0.0/0"
        }
      ]

      dns_records = {
        "" = {
          zone_name    = local.zone_public
          private_zone = false
        }
      }

      # Monitoring & logs
      enabled_cloudwatch_logs_exports = ["error", "slowquery"]

      parameters = [
        {
          name  = "max_connections"
          value = "150"
        },
        {
          name  = "log_bin_trust_function_creators" # Needed to create triggers and functions
          value = "1"
        }
      ]
      maintenance_window      = "Sun:04:00-Sun:06:00"
      backup_window           = "03:00-03:30"
      backup_retention_period = "7"

      ## ENABLE DB BACKUP TO S3
      enable_db_dump_create              = true
      db_dump_create_schedule_expression = "cron(0 * * * ? *)" # Default: cron(0 5 * * ? *) — 02:00 UTC-3 daily.
      db_dump_create_retention_in_days   = 7                   # Default: 2
      db_dump_create_databases = {
        "mydb1" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/mysql/mydb1/sanitize"
        }
        "mydb2" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/mysql/mydb2/sanitize"
        }
        "mydb3" = {} # Published without sanitization
      }

      ## ENABLE DB RESTORE FROM S3 (see mariadb-00 for the details)
      # enable_db_dump_restore         = true
      # db_dump_restore_s3_bucket_name = "dmc-prd-mysql-00-db-dump-create"
      # db_dump_restore_databases = {
      #   "mydb1" = {
      #     quarantine_user           = "user1@%"                                       # Locked during the restore
      #     local_path_custom_scripts = "${path.module}/content/custom_sql/mysql/mydb1" # Executed after the restore
      #   }
      #   "mydb2" = {
      #     quarantine_user = "user2@%"
      #   }
      #   "mydb3_copy" = {
      #     source_db_name = "mydb3" # Default: same name
      #   }
      # }

      # DB MANAGEMENT
      enable_db_management                    = true
      enable_db_management_logs_notifications = true
      db_management_parameters = {
        databases = [
          {
            name    = "mydb1"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          },
          {
            name    = "mydb2"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          },
          {
            name    = "mydb3"
            charset = "utf8mb4"
            collate = "utf8mb4_general_ci"
          }
        ],
        users = [
          {
            username = "user1"
            host     = "%"
            password = "password1"
            grants = [
              {
                database   = "mydb1"
                table      = "*"
                privileges = "ALL"
              },
              {
                database   = "mydb2"
                table      = "*"
                privileges = "SELECT, UPDATE"
              }
            ]
          },
          {
            username = "user2"
            host     = "%"
            password = "password2"
            grants = [
              {
                database   = "mydb2"
                table      = "*"
                privileges = "ALL"
              }
            ]
          }
        ],
        excluded_users = ["rdsadmin", "root", "healthcheck", "rds_superuser_role", "mysql.infoschema", "mysql.session", "mysql.sys"]
      }
    }

    "pgsql-00" = {
      engine               = "postgres"
      engine_version       = "16"
      family               = "postgres16" # DB parameter group
      major_engine_version = "16"         # DB option group

      port = "5432"

      # ALARMS CONFIGURATION
      enable_alarms = true # Default: false

      alarms_disabled = ["critical-CPUUtilization", "critical-EBSByteBalance", "critical-EBSIOBalance"] # if you need to disable an alarm

      alarms_overrides = {
        # "warning-CPUUtilization" = {
        #   "actions_enabled"     = true
        #   "description"         = "Custom descripcion for CPUUtilization alarm"
        #   "evaluation_periods"  = 2
        #   "datapoints_to_alarm" = 2
        #   "threshold"           = 30
        #   "period"              = 180
        #   "treat_missing_data"  = "ignore"
        # }
      }

      alarms_custom = {
        # "warning-FreeableMemory" = {
        #   # This alarm helps to monitor low freeable memory which can mean that there is a spike in database connections or that your instance may be under high memory pressure.
        #   description = "FreeableMemory below 350 MB"
        #   threshold   = 367001600
        #   unit        = "Bytes"
        #   metric_name = "FreeableMemory"
        #   statistic   = "Average"
        #   namespace   = "AWS/RDS"
        #   period      = 60
        #   evaluation_periods = 15
        #   datapoints_to_alarm = 15
        #   comparison_operator = "LessThanThreshold"
        #   alarms_tags = {
        #     "alarm-level" = "WARN"
        #   }
        # }
        # "critical-FreeableMemory" = {
        #   description = "FreeableMemory below 250 MB"
        #   # This alarm helps to monitor low freeable memory which can mean that there is a spike in database connections or that your instance may be under high memory pressure.
        #   threshold   = 262144000
        #   unit        = "Bytes"
        #   metric_name = "FreeableMemory"
        #   statistic   = "Average"
        #   namespace   = "AWS/RDS"
        #   period      = 60
        #   evaluation_periods = 15
        #   datapoints_to_alarm = 15
        #   comparison_operator = "LessThanThreshold"
        #   alarms_tags = {
        #     "alarm-level" = "CRIT"
        #   }
        # }
        # "warning-CPUCreditBalance" = {
        #   description = "RDS CPUCreditBalance below 12 creditcs"
        #   # This alarm helps to monitor the number of earned CPU credits that an instance has accrued since it was launched or started. The min period you can use in this metric is 300 seconds (5 min).
        #   threshold   = 12
        #   unit        = "Count"
        #   metric_name = "CPUCreditBalance"
        #   statistic   = "Average"
        #   namespace   = "AWS/RDS"
        #   period      = 300
        #   evaluation_periods = 4
        #   datapoints_to_alarm = 3
        #   comparison_operator = "LessThanThreshold"
        #   alarms_tags = {
        #     "alarm-level" = "WARN"
        #   }
        # }
        # "critical-CPUCreditBalance" = {
        #   description = "RDS CPUCreditBalance below 30 credits"
        #   # This alarm helps to monitor the number of earned CPU credits that an instance has accrued since it was launched or started. The min period you can use in this metric is 300 seconds (5 min).
        #   threshold   = 30
        #   unit        = "Count"
        #   metric_name = "CPUCreditBalance"
        #   statistic   = "Average"
        #   namespace   = "AWS/RDS"
        #   period      = 300
        #   evaluation_periods = 4
        #   datapoints_to_alarm = 3
        #   comparison_operator = "LessThanThreshold"
        #   alarms_tags = {
        #     "alarm-level" = "CRIT"
        #   }
        # }
      }

      # Database Insights - standard mode (free, 7 days retention)
      database_insights_mode                = "standard" # Default = null
      performance_insights_enabled          = true       # Default = null
      performance_insights_retention_period = 7          # Default = null

      # DEBUG
      deletion_protection = false
      apply_immediately   = true
      skip_final_snapshot = true

      subnet_ids          = data.aws_subnets.public.ids
      publicly_accessible = true
      ingress_with_cidr_blocks = [
        {
          rule        = "postgresql-tcp"
          cidr_blocks = "0.0.0.0/0"
        }
      ]

      dns_records = {
        "" = {
          # zone_name    = local.zone_private
          # private_zone = true
          # DEBUG
          zone_name    = local.zone_public
          private_zone = false
        }
      }
      # parameters = [
      #   {
      #     name  = "max_connections"
      #     value = "150"
      #   }
      # ]
      maintenance_window      = "Sun:04:00-Sun:06:00"
      backup_window           = "03:00-03:30"
      backup_retention_period = "7"
      apply_immediately       = true

      ## ENABLE DB BACKUP TO S3
      enable_db_dump_create              = true
      db_dump_create_schedule_expression = "cron(0 * * * ? *)" # Default: cron(0 5 * * ? *) — 02:00 UTC-3 daily.
      db_dump_create_retention_in_days   = 7                   # Default: 2
      db_dump_create_databases = {
        "db1" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/postgres/db1/sanitize"
        }
        "db2" = {
          local_path_sanitize_scripts = "${path.module}/content/custom_sql/postgres/db2/sanitize"
        }
        "db3" = {} # Published without sanitization
      }
      # db_dump_create_s3_arn_permission_accounts = [
      #   "arn:aws:iam::123456789012:root", # Must be an existing account, S3 rejects the policy otherwise.
      # ]

      ## ENABLE DB RESTORE FROM S3 (see mariadb-00 for the details)
      # enable_db_dump_restore         = true
      # db_dump_restore_s3_bucket_name = "dmc-prd-pgsql-00-db-dump-create"
      # db_dump_restore_databases = {
      #   # One application user, owner of everything.
      #   "db1" = {
      #     owner           = "usr1"
      #     quarantine_user = "usr1" # Locked during the restore
      #   }
      #   # Several users: usr2 is the owner, the custom scripts grant access to usr1 and usr3.
      #   "db2" = {
      #     owner                     = "usr2"
      #     local_path_custom_scripts = "${path.module}/content/custom_sql/postgres/db2" # Executed after the restore
      #   }
      #   "db3_copy" = {
      #     source_db_name            = "db3" # Default: same name
      #     owner                     = "usr3"
      #     local_path_custom_scripts = "${path.module}/content/custom_sql/postgres/db3_copy"
      #   }
      # }

      # DB MANAGEMENT
      enable_db_management                    = true
      enable_db_management_logs_notifications = true
      # db_management_parameter_store_tier = "Standard" # Standard, Advanced, Intelligent-Tiering
      db_management_parameters = {
        databases = [
          {
            "name" : "db1",
            "owner" : "root",
            "schemas" : [
              {
                "name" : "public",
                "owner" : "root"
              },
              {
                "name" : "schema1",
                "owner" : "usr1"
              }
            ]
          },
          {
            "name" : "db2",
            "owner" : "usr2",
          },
          {
            "name" : "db3",
            "owner" : "usr3",
          }
        ],
        roles = [
          { "rolename" : "example_role_1" },
          { "rolename" : "example_role_2" }
        ],
        users = [
          {
            "username" : "usr1",
            "password" : "passwd1",
            "grants" : [
              {
                "database" : "db1",
                "schema" : "public",
                "privileges" : "ALL PRIVILEGES",
                "table" : "*"
              }
            ]
          },
          {
            "username" : "usr2",
            "password" : "passwd2",
            "grants" : [
              {
                "privileges" : "example_role_1",
                "options" : "WITH SET TRUE"
              },
              {
                "privileges" : "example_role_2",
                "options" : "WITH SET TRUE"
              }
            ]
          },
          {
            "username" : "usr3",
            "password" : "passwd3",
            "grants" : []
          }
        ],
        excluded_users = ["rdsadmin", "root", "healthcheck"]
      }
    }
  }

  rds_defaults = var.rds_defaults
}