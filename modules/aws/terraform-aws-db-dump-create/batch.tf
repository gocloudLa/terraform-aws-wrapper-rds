resource "aws_cloudwatch_log_group" "container" {
  count = local.condition_create ? 1 : 0

  name              = "/${var.name}/dump-create"
  retention_in_days = var.cloudwatch_logs_retention_in_days
  tags              = var.tags
}

resource "aws_iam_role" "batch_execution" {
  count = local.condition_create ? 1 : 0

  name = "${var.name}-batch-exec"
  tags = var.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "batch_execution" {
  count = local.condition_create ? 1 : 0

  role       = aws_iam_role.batch_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "batch_job" {
  count = local.condition_create ? 1 : 0

  name = "${var.name}-batch-job"
  tags = var.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "batch_job" {
  count = local.condition_create ? 1 : 0

  name = "${var.name}-batch-job"
  role = aws_iam_role.batch_job[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket"
        ]
        Resource = [
          module.s3_create_dump[0].s3_bucket_arn,
          "${module.s3_create_dump[0].s3_bucket_arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue"
        ]
        Resource = [var.secret_arn]
      }
    ]
  })
}

# Without service_role, AWS Batch uses (and creates if missing) its service-linked role.
resource "aws_batch_compute_environment" "this" {
  count = local.condition_create ? 1 : 0

  name = var.name
  type = "MANAGED"

  compute_resources {
    type               = "FARGATE"
    max_vcpus          = var.batch_max_vcpus
    subnets            = var.vpc_subnet_ids
    security_group_ids = var.vpc_security_group_ids
  }

  tags = var.tags
}

resource "aws_batch_job_queue" "this" {
  count = local.condition_create ? 1 : 0

  name     = var.name
  state    = "ENABLED"
  priority = 1

  compute_environment_order {
    order               = 1
    compute_environment = aws_batch_compute_environment.this[0].arn
  }

  tags = var.tags
}

resource "aws_batch_job_definition" "this" {
  count = local.condition_create ? 1 : 0

  name = var.name
  type = "container"

  platform_capabilities = ["FARGATE"]

  retry_strategy {
    attempts = 2
  }

  dynamic "timeout" {
    for_each = var.container_timeout_minutes > 0 ? [1] : []
    content {
      attempt_duration_seconds = var.container_timeout_minutes * 60
    }
  }

  tags = var.tags

  # Choose databases per job: submit-job --parameters '{"databases":"db1,db2"}'
  parameters = {
    databases = "all"
  }

  container_properties = jsonencode({
    image   = local.resolved_container_image_uri
    command = [local.image_builder_entrypoint_path, "Ref::databases"]
    resourceRequirements = [
      {
        type  = "VCPU"
        value = format("%g", var.container_cpu / 1024.0)
      },
      {
        type  = "MEMORY"
        value = tostring(var.container_memory)
      }
    ]
    ephemeralStorage = {
      sizeInGiB = var.container_ephemeral_storage_gib
    }
    executionRoleArn = aws_iam_role.batch_execution[0].arn
    jobRoleArn       = aws_iam_role.batch_job[0].arn
    environment = concat(
      local.container_environment_all,
      [{
        name  = "AWS_REGION"
        value = data.aws_region.current.region
      }]
    )
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.container[0].name
        awslogs-region        = data.aws_region.current.region
        awslogs-stream-prefix = "dump-create"
      }
    }
    networkConfiguration = {
      assignPublicIp = var.assign_public_ip ? "ENABLED" : "DISABLED"
    }
    fargatePlatformConfiguration = {
      platformVersion = "LATEST"
    }
  })
}

resource "aws_iam_role" "eventbridge_batch" {
  count = local.condition_create ? 1 : 0

  name = "${var.name}-event-batch"
  tags = var.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "events.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "eventbridge_batch" {
  count = local.condition_create ? 1 : 0

  name = "${var.name}-event-batch"
  role = aws_iam_role.eventbridge_batch[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "batch:SubmitJob"
      ]
      Resource = [
        aws_batch_job_queue.this[0].arn,
        aws_batch_job_definition.this[0].arn
      ]
    }]
  })
}

resource "aws_cloudwatch_event_rule" "batch_schedule" {
  count = local.condition_create && var.db_name != "" ? 1 : 0

  name                = "${var.name}-batch"
  description         = "Run ${var.name} AWS Batch job"
  schedule_expression = var.schedule_expression
  tags                = var.tags
}

resource "aws_cloudwatch_event_target" "batch_schedule" {
  count = local.condition_create && var.db_name != "" ? 1 : 0

  rule      = aws_cloudwatch_event_rule.batch_schedule[0].name
  target_id = var.name
  arn       = aws_batch_job_queue.this[0].arn
  role_arn  = aws_iam_role.eventbridge_batch[0].arn

  batch_target {
    job_definition = aws_batch_job_definition.this[0].arn
    job_name       = var.name
  }
}

# One job per database, so each one has its own schedule, timeout, retries and logs.
resource "aws_cloudwatch_event_rule" "batch_schedule_database" {
  for_each = local.batch_schedules

  name                = each.value.rule_name
  description         = "Run ${var.name} AWS Batch job for database ${each.key}"
  schedule_expression = each.value.schedule_expression
  tags                = var.tags
}

resource "aws_cloudwatch_event_target" "batch_schedule_database" {
  for_each = local.batch_schedules

  rule      = aws_cloudwatch_event_rule.batch_schedule_database[each.key].name
  target_id = each.value.rule_name
  arn       = aws_batch_job_queue.this[0].arn
  role_arn  = aws_iam_role.eventbridge_batch[0].arn
  input = jsonencode({
    Parameters = {
      databases = each.key
    }
  })

  batch_target {
    job_definition = aws_batch_job_definition.this[0].arn
    job_name       = "${var.name}-${each.key}"
  }
}
