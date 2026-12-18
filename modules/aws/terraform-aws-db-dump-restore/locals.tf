locals {
  is_mysql_engine = can(regex("mysql", var.engine)) || can(regex("mariadb", var.engine))

  s3_bucket_arn      = "arn:aws:s3:::${var.s3_bucket_name}"
  backup_latest_name = local.is_mysql_engine ? "latest_backup.sql" : "latest_backup.dump"

  # Bucket names are limited to 63 characters.
  scripts_bucket_name = length(var.name) <= 63 ? var.name : "${substr(var.name, 0, 54)}-${substr(md5(var.name), 0, 8)}"
  s3_read_bucket_arns = concat([local.s3_bucket_arn], local.condition_create_scripts_bucket ? ["arn:aws:s3:::${local.scripts_bucket_name}"] : [])

  # db_name reads its files from the bucket root; each entry of databases uses the prefix of its source.
  # scripts_prefix is where this module uploads the scripts of each target.
  databases = merge(
    {
      for db_name in compact([var.db_name]) : db_name => {
        prefix                    = ""
        scripts_prefix            = "custom_scripts/"
        owner                     = var.restore_owner
        quarantine_user           = var.quarantine_enabled ? var.quarantine_user : ""
        quarantine_kill_sessions  = var.quarantine_kill_sessions
        local_path_custom_scripts = var.local_path_custom_scripts
      }
    },
    {
      for db_name, database in var.databases : db_name => {
        prefix                    = "${database.source_db_name != "" ? database.source_db_name : db_name}/"
        scripts_prefix            = "${db_name}/custom_scripts/"
        owner                     = database.owner
        quarantine_user           = database.quarantine_user
        quarantine_kill_sessions  = database.quarantine_kill_sessions
        local_path_custom_scripts = database.local_path_custom_scripts
      }
    }
  )

  custom_scripts = merge([
    for db_name, database in(local.condition_create ? local.databases : {}) : {
      for file in(database.local_path_custom_scripts != "" ? fileset(database.local_path_custom_scripts, "*.sql") : []) :
      "${database.scripts_prefix}${file}" => "${database.local_path_custom_scripts}/${file}"
    }
  ]...)

  container_databases = {
    for db_name, database in local.databases : db_name => {
      prefix                   = database.prefix
      custom_scripts_uri       = database.local_path_custom_scripts != "" ? "s3://${local.scripts_bucket_name}/${database.scripts_prefix}" : ""
      owner                    = database.owner
      quarantine_user          = database.quarantine_user
      quarantine_kill_sessions = database.quarantine_kill_sessions
    }
  }

  container_environment = {
    SECRET_NAME        = var.secret_name
    BUCKET_NAME        = var.s3_bucket_name
    BUCKET_BACKUP_FILE = local.backup_latest_name
    DATABASES_CONFIG   = jsonencode(local.container_databases)
  }

  container_environment_all = [
    for key, value in local.container_environment : {
      name  = key
      value = value
    }
  ]

  image_builder_script_source_path = local.is_mysql_engine ? "${path.module}/container/scripts/dump-restore-mysql.sh" : "${path.module}/container/scripts/dump-restore-postgres.sh"
  image_builder_script_content     = file(local.image_builder_script_source_path)
  image_builder_component_name     = var.name
  image_builder_entrypoint_path    = "/usr/local/bin/dump-restore.sh"
  # Compressed: Image Builder limits the inline component document to 16000 characters.
  image_builder_entrypoint_install_commands = [
    "echo '${base64gzip(local.image_builder_script_content)}' | base64 -d | gunzip > ${local.image_builder_entrypoint_path}",
    "chmod 0755 ${local.image_builder_entrypoint_path}",
  ]

  # Debian/Ubuntu (postgres, mariadb) or Oracle Linux (mysql, which already ships curl).
  image_builder_dependencies_install_command = <<-EOT
    if command -v apt-get >/dev/null 2>&1; then
      apt-get update && apt-get install -y --no-install-recommends curl unzip jq ca-certificates && rm -rf /var/lib/apt/lists/*
    elif command -v microdnf >/dev/null 2>&1; then
      microdnf install -y unzip jq ca-certificates && microdnf clean all
    elif command -v dnf >/dev/null 2>&1; then
      dnf install -y unzip jq ca-certificates && dnf clean all
    elif command -v yum >/dev/null 2>&1; then
      yum install -y unzip jq ca-certificates && yum clean all
    else
      echo "no supported package manager found" >&2
      exit 1
    fi
  EOT

  image_builder_aws_cli_install_commands = [
    "curl https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o awscliv2.zip",
    "unzip awscliv2.zip",
    "./aws/install",
    "rm -rf awscliv2.zip aws",
  ]

  image_builder_component_data = yamlencode({
    phases = [{
      name = "build"
      steps = [
        {
          name   = "InstallDependencies"
          action = "ExecuteBash"
          inputs = {
            commands = concat(
              [local.image_builder_dependencies_install_command],
              local.image_builder_aws_cli_install_commands,
            )
          }
        },
        {
          name   = "InstallEntrypointScript"
          action = "ExecuteBash"
          inputs = {
            commands = local.image_builder_entrypoint_install_commands
          }
        },
      ]
    }]
    schemaVersion = "1.0"
  })

  image_builder_dockerfile_template = <<-EOT
    FROM {{{ imagebuilder:parentImage }}}
    {{{ imagebuilder:environments }}}
    {{{ imagebuilder:components }}}
    ENTRYPOINT ["/usr/local/bin/dump-restore.sh"]
  EOT

  image_builder_parent_image_name = can(regex("mariadb", var.engine)) ? "mariadb" : (can(regex("mysql", var.engine)) ? "mysql" : "postgres")
  image_builder_parent_image      = "public.ecr.aws/docker/library/${local.image_builder_parent_image_name}:${var.engine_major_version}"

  image_builder_component_version = "1.0.${parseint(substr(md5(join("|", [
    local.image_builder_component_data,
    local.image_builder_script_content,
  ])), 0, 6), 16)}"
  image_builder_recipe_version = "1.0.${parseint(substr(md5(join("|", [
    local.image_builder_component_version,
    local.image_builder_parent_image,
    local.image_builder_dockerfile_template,
  ])), 0, 6), 16)}"

  image_builder_output_uri = local.condition_build_container_image ? try(
    one(flatten([
      for resource in aws_imagebuilder_image.this[0].output_resources : [
        for container in resource.containers :
        one(container.image_uris)
      ]
    ])),
    ""
  ) : ""

  ecr_fallback_image_uri = local.condition_build_container_image ? "${aws_ecr_repository.this[0].repository_url}:latest" : ""

  resolved_container_image_uri = !local.condition_create ? "" : (
    var.container_image_uri != "" ? var.container_image_uri : (
      !local.condition_build_container_image ? "" : (
        local.image_builder_output_uri != "" ? local.image_builder_output_uri : local.ecr_fallback_image_uri
      )
    )
  )
}
