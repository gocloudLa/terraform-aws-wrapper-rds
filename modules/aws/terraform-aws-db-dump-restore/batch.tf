resource "aws_cloudwatch_log_group" "container" {
  count = local.condition_create ? 1 : 0

  name              = "/${var.name}/dump-restore"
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
          "s3:GetObject",
          "s3:ListBucket"
        ]
        Resource = flatten([for arn in local.s3_read_bucket_arns : [arn, "${arn}/*"]])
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

  # A restore drops the database: never retry it automatically.
  retry_strategy {
    attempts = 1
  }

  dynamic "timeout" {
    for_each = var.container_timeout_minutes > 0 ? [1] : []
    content {
      attempt_duration_seconds = var.container_timeout_minutes * 60
    }
  }

  tags = var.tags

  # Choose databases per job: submit-job --parameters '{"databases":"db1,db2"}' (or "all").
  # With several databases there is no default: a restore drops them.
  parameters = {
    databases = length(local.databases) == 1 ? "all" : "none"
  }

  container_properties = jsonencode({
    image   = local.resolved_container_image_uri
    command = ["Ref::databases"]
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
        awslogs-stream-prefix = "dump-restore"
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
