locals {
  is_mysql_engine = can(regex("mysql", var.engine)) || can(regex("mariadb", var.engine))

  backup_latest_name = local.is_mysql_engine ? "latest_backup.sql" : "latest_backup.dump"

  # db_name keeps its files in the bucket root; each entry of databases uses its own prefix.
  databases = local.condition_create ? merge(
    {
      for db_name in compact([var.db_name]) : db_name => {
        prefix                      = ""
        local_name                  = var.local_db_name != "" ? var.local_db_name : db_name
        retention_in_days           = var.retention_in_days
        local_path_sanitize_scripts = var.local_path_sanitize_scripts
      }
    },
    {
      for db_name, database in var.databases : db_name => {
        prefix                      = "${db_name}/"
        local_name                  = db_name
        retention_in_days           = database.retention_in_days != null ? database.retention_in_days : var.retention_in_days
        local_path_sanitize_scripts = database.local_path_sanitize_scripts
      }
    }
  ) : {}

  sanitize_scripts = merge([
    for db_name, database in local.databases : {
      for file in(database.local_path_sanitize_scripts != "" ? fileset(database.local_path_sanitize_scripts, "**/*.sql") : []) :
      "${database.prefix}${file}" => {
        db_name = db_name
        key     = "${database.prefix}sanitize_scripts/${file}"
        source  = "${database.local_path_sanitize_scripts}/${file}"
      }
    }
  ]...)

  # EventBridge rule names are limited to 64 characters.
  batch_schedules = {
    for db_name, database in(local.condition_create ? var.databases : {}) : db_name => {
      rule_name = length("${var.name}-batch-${db_name}") <= 64 ? "${var.name}-batch-${db_name}" : (
        "${substr("${var.name}-batch-${db_name}", 0, 55)}-${substr(md5("${var.name}-batch-${db_name}"), 0, 8)}"
      )
      schedule_expression = database.schedule_expression != "" ? database.schedule_expression : var.schedule_expression
    }
  }

  container_environment = {
    SECRET_NAME        = var.secret_name
    BUCKET_NAME        = var.name
    BACKUP_LATEST_NAME = local.backup_latest_name
    DATABASES_CONFIG = jsonencode({
      for db_name, database in local.databases : db_name => {
        prefix         = database.prefix
        local_name     = database.local_name
        sanitize_count = length([for script in local.sanitize_scripts : script if script.db_name == db_name])
      }
    })
  }

  container_environment_list = [
    for key, value in local.container_environment : {
      name  = key
      value = value
    }
  ]

  container_engine_environment = local.is_mysql_engine ? [
    {
      name  = "MYSQL_ROOT_PASSWORD"
      value = var.local_db_root_password
    }
    ] : [
    {
      name  = "POSTGRES_PASSWORD"
      value = var.local_db_root_password
    }
  ]

  container_environment_all = concat(
    local.container_environment_list,
    local.container_engine_environment
  )

  image_builder_script_source_path = local.is_mysql_engine ? "${path.module}/container/scripts/dump-create-mysql.sh" : "${path.module}/container/scripts/dump-create-postgres.sh"
  image_builder_script_content     = file(local.image_builder_script_source_path)
  image_builder_component_name     = var.name
  image_builder_entrypoint_path    = "/usr/local/bin/dump-create.sh"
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

  image_builder_dockerfile_template_mysql = <<-EOT
    FROM {{{ imagebuilder:parentImage }}}
    {{{ imagebuilder:environments }}}
    {{{ imagebuilder:components }}}
    ENV MYSQL_ROOT_PASSWORD=local_root_password
    ENTRYPOINT ["docker-entrypoint.sh"]
    CMD ["/usr/local/bin/dump-create.sh"]
  EOT

  image_builder_dockerfile_template_postgres = <<-EOT
    FROM {{{ imagebuilder:parentImage }}}
    {{{ imagebuilder:environments }}}
    {{{ imagebuilder:components }}}
    ENV POSTGRES_PASSWORD=local_postgres_password
    ENTRYPOINT ["docker-entrypoint.sh"]
    CMD ["/usr/local/bin/dump-create.sh"]
  EOT

  image_builder_dockerfile_template = local.is_mysql_engine ? local.image_builder_dockerfile_template_mysql : local.image_builder_dockerfile_template_postgres

  image_builder_parent_image_name = can(regex("mariadb", var.engine)) ? "mariadb" : (can(regex("mysql", var.engine)) ? "mysql" : "postgres")
  image_builder_parent_image      = "public.ecr.aws/docker/library/${local.image_builder_parent_image_name}:${var.engine_major_version}"

  # Image Builder resources are immutable per name+version. Use numeric semver derived
  # from content hashes (never wildcards like 1.0.x — AWS resolves those to 1.0.0 and
  # create_before_destroy then hits ResourceAlreadyExistsException).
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
