################################################################################
# Container Image Builder — dump-restore
#
# Scripts live in container/scripts/*.sh. Terraform embeds them inline in the
# Image Builder component (base64 + ExecuteBash). No S3 staging required.
################################################################################

data "aws_subnet" "image_builder" {
  count = local.condition_build_container_image ? 1 : 0

  id = var.vpc_subnet_ids[0]
}

resource "aws_security_group" "image_builder" {
  count = local.condition_build_container_image ? 1 : 0

  name        = "${var.name}-imagebuilder"
  description = "Egress-only SG for the Image Builder build instance"
  vpc_id      = data.aws_subnet.image_builder[0].vpc_id
  tags        = var.tags
}

resource "aws_vpc_security_group_egress_rule" "image_builder_all" {
  count = local.condition_build_container_image ? 1 : 0

  security_group_id = aws_security_group.image_builder[0].id
  description       = "Allow all egress for package managers and AWS API calls"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_ecr_repository" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name                 = var.name
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = var.tags
}

resource "aws_iam_role" "imagebuilder" {
  count = local.condition_build_container_image ? 1 : 0

  name = "${var.name}-imagebuilder"
  tags = var.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "imagebuilder" {
  for_each = local.condition_build_container_image ? toset([
    "EC2InstanceProfileForImageBuilder",
    "AmazonSSMManagedInstanceCore",
    "EC2InstanceProfileForImageBuilderECRContainerBuilds"
  ]) : toset([])

  role       = aws_iam_role.imagebuilder[0].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

resource "aws_iam_role_policy" "imagebuilder" {
  count = local.condition_build_container_image ? 1 : 0

  name = "${var.name}-imagebuilder"
  role = values(aws_iam_role_policy_attachment.imagebuilder)[0].role

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr-public:GetAuthorizationToken",
          "ecr-public:BatchCheckLayerAvailability",
          "ecr-public:GetDownloadUrlForLayer",
          "ecr-public:BatchGetImage"
        ]
        Resource = "*"
      }
    ]
  })
}

# Takes the role from its policy, so the build starts with all the permissions in place.
resource "aws_iam_instance_profile" "imagebuilder" {
  count = local.condition_build_container_image ? 1 : 0

  name = "${var.name}-imagebuilder"
  role = aws_iam_role_policy.imagebuilder[0].role
  tags = var.tags
}

resource "aws_imagebuilder_component" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name     = local.image_builder_component_name
  version  = local.image_builder_component_version
  platform = "Linux"
  data     = local.image_builder_component_data
  tags     = var.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_imagebuilder_container_recipe" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name              = var.name
  version           = local.image_builder_recipe_version
  container_type    = "DOCKER"
  parent_image      = local.image_builder_parent_image
  platform_override = "Linux"
  tags              = var.tags

  component {
    component_arn = aws_imagebuilder_component.this[0].arn
  }

  target_repository {
    repository_name = aws_ecr_repository.this[0].name
    service         = "ECR"
  }

  dockerfile_template_data = local.image_builder_dockerfile_template

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_imagebuilder_infrastructure_configuration" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name                          = var.name
  instance_types                = [var.image_builder_instance_type]
  instance_profile_name         = aws_iam_instance_profile.imagebuilder[0].name
  subnet_id                     = var.vpc_subnet_ids[0]
  security_group_ids            = [aws_security_group.image_builder[0].id]
  terminate_instance_on_failure = true
  tags                          = var.tags
}

resource "aws_imagebuilder_distribution_configuration" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name = var.name
  tags = var.tags

  distribution {
    region = data.aws_region.current.region

    container_distribution_configuration {
      container_tags = ["latest"]

      target_repository {
        service         = "ECR"
        repository_name = aws_ecr_repository.this[0].name
      }
    }
  }
}

resource "aws_imagebuilder_image_pipeline" "this" {
  count = local.condition_build_container_image ? 1 : 0

  name                             = var.name
  status                           = "ENABLED"
  container_recipe_arn             = aws_imagebuilder_container_recipe.this[0].arn
  infrastructure_configuration_arn = aws_imagebuilder_infrastructure_configuration.this[0].arn
  distribution_configuration_arn   = aws_imagebuilder_distribution_configuration.this[0].arn
  tags                             = var.tags

  image_tests_configuration {
    image_tests_enabled = false
  }

  dynamic "schedule" {
    for_each = var.image_builder_rebuild_schedule_enabled ? [1] : []
    content {
      schedule_expression                = var.image_builder_rebuild_schedule_expression
      pipeline_execution_start_condition = "EXPRESSION_MATCH_AND_DEPENDENCY_UPDATES_AVAILABLE"
    }
  }
}

resource "aws_imagebuilder_image" "this" {
  count = local.condition_build_container_image ? 1 : 0

  container_recipe_arn             = aws_imagebuilder_container_recipe.this[0].arn
  infrastructure_configuration_arn = aws_imagebuilder_infrastructure_configuration.this[0].arn
  distribution_configuration_arn   = aws_imagebuilder_distribution_configuration.this[0].arn

  image_tests_configuration {
    image_tests_enabled = false
  }

  lifecycle {
    replace_triggered_by = [
      aws_imagebuilder_container_recipe.this[0],
    ]
  }
}
