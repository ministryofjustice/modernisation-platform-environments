# This template creates the ECS infrastructure required to host the script runner container.

locals {
  script_runner_task_definition_family         = "${local.application_name}-script-runner"
  script_runner_fargate_task_definition_family = "${local.application_name}-script-runner-fargate"
  script_runner_task_definition_families       = [local.script_runner_task_definition_family, local.script_runner_fargate_task_definition_family]
  script_runner_ecr_repository_name            = "modernisation-platform-ai-builder-core"
  script_runner_ecr_repository_url             = "${local.environment_management.account_ids["core-shared-services-production"]}.dkr.ecr.${data.aws_region.current.region}.${data.aws_partition.current.dns_suffix}/${local.script_runner_ecr_repository_name}"
  # The workflow stores the full prefixed tag; normalize the bootstrap SHA too.
  script_runner_image_tag = format(
    "%s%s",
    "script-runner-",
    trimprefix(data.aws_ssm_parameter.script_runner_container_image_tag.value, "script-runner-")
  )

  # IAM role names are capped at 64 characters, so the script runner roles use an
  # abbreviated, length-bounded prefix rather than the full application name.
  script_runner_role_name_prefix = substr("${local.application_name}-script-runner", 0, 47)

  script_runner_environment_variables = []
  script_runner_package_stem_path     = "States.ArrayGetItem(States.StringSplit(States.ArrayGetItem(States.StringSplit($.s3_file, '/'), States.MathAdd(States.ArrayLength(States.StringSplit($.s3_file, '/')), -1)), '.'), 0)"
  script_runner_app_id_path           = "$.package_identity.AppID"
  script_runner_forge_runtime_version = local.application_data.accounts[local.environment].forge_runtime_version

  # Cross-region inference profile (e.g. eu.anthropic.claude-...); the underlying foundation model has no geography prefix.
  bedrock_model_id            = local.application_data.accounts[local.environment].bedrock_model_id
  bedrock_foundation_model_id = join(".", slice(split(".", local.bedrock_model_id), 1, length(split(".", local.bedrock_model_id))))
  # Task capacity; adjust after the script requirements are known.
  script_runner_task_cpu    = 1024
  script_runner_task_memory = 2048

  script_runner_scratch_volumes = {
    workspace = "/workspace"
    tmp       = "/tmp"
  }

  script_runner_container_definition = {
    name      = "script-runner"
    image     = "${local.script_runner_ecr_repository_url}:${local.script_runner_image_tag}"
    essential = true
    # Root so the empty scratch volumes (root:root on Fargate) are writable and, on EC2, the Docker socket is usable.
    user = "root"

    # The image keeps everything immutable; /workspace (S3-synced stage output) and /tmp
    # (HOME, Docker config, temp files) are the only writable paths.
    readonlyRootFilesystem = true
    mountPoints = [
      for volume, path in local.script_runner_scratch_volumes : {
        sourceVolume  = volume
        containerPath = path
        readOnly      = false
      }
    ]

    environment = local.script_runner_environment_variables

    # Used by scripts/notification/send_notification.py.
    secrets = [{
      name      = "API_KEY"
      valueFrom = aws_secretsmanager_secret.gov_uk_notify_api_key.arn
    }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.script_runner.name
        awslogs-region        = data.aws_region.current.region
        awslogs-stream-prefix = "script-runner"
        mode                  = "blocking"
      }
    }
  }

  script_runner_ec2_container_definition = merge(local.script_runner_container_definition, {
    mountPoints = concat(local.script_runner_container_definition.mountPoints, [{
      sourceVolume  = "docker-socket"
      containerPath = "/var/run/docker.sock"
      readOnly      = false
    }])
  })
}

data "aws_partition" "current" {}

resource "aws_cloudwatch_log_group" "script_runner" {
  # checkov:skip=CKV_AWS_158:Encrypted at rest with the AWS-managed CloudWatch
  # Logs KMS key -- consistent with the UI task's log group (see ecs.tf).
  # checkov:skip=CKV_AWS_338:30-day retention is deliberate for a prototype;
  # logs are for short-term operational debugging of script runner stages.
  name              = "/ecs/${local.application_name}-script-runner"
  retention_in_days = 30
  tags              = local.tags
}

resource "aws_ecs_cluster" "script_runner" {
  name = "${local.application_name}-script-runner"
  tags = local.tags

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

# Egress-only security group: script runner tasks never accept inbound traffic,
# they only call out to AWS APIs used by the configured scripts.
resource "aws_security_group" "script_runner_task" {
  #checkov:skip=CKV2_AWS_5:Attached at runtime by the Step Functions ecs:runTask network configuration, not by a Terraform-managed resource.
  name        = "${local.application_name}-script-runner-ecs"
  description = "Controls egress for AI prototype script runner ECS/Fargate tasks"
  vpc_id      = data.terraform_remote_state.justice_eng_ai.outputs.vpc_id
  tags        = merge(local.tags, { Name = "${local.application_name}-script-runner-ecs" })
}

resource "aws_vpc_security_group_egress_rule" "script_runner_task_https" {
  security_group_id = aws_security_group.script_runner_task.id
  description       = "HTTPS egress for AWS APIs"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"
}

data "aws_iam_policy_document" "script_runner_ecs_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# ---------- Execution role: pulls the image and writes container logs ----------

resource "aws_iam_role" "script_runner_ecs_execution" {
  name               = "${local.script_runner_role_name_prefix}-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.script_runner_ecs_assume_role.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "script_runner_ecs_execution" {
  role       = aws_iam_role.script_runner_ecs_execution.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# The task role provides AWS credentials to code running inside the container.
# Script permissions are defined in the policy document below and attached as
# a separate managed policy. Keep image-pull and log-write permissions on the
# execution role above.
resource "aws_iam_role" "script_runner_ecs_task" {
  name               = "${local.script_runner_role_name_prefix}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.script_runner_ecs_assume_role.json
  tags               = local.tags
}

data "aws_iam_policy_document" "script_runner_ecs_task" {
  source_policy_documents = [data.aws_iam_policy_document.script_runner_common.json]

  statement {
    sid       = "ListBucketsOwnedByCurrentAccount"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets"]
    resources = ["*"]
  }

  statement {
    sid       = "ManageBucketsInCurrentAccount"
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::*", "arn:${data.aws_partition.current.partition}:s3:::*/*"]

    condition {
      test     = "StringEquals"
      variable = "s3:ResourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }

  statement {
    sid    = "ManageEcsClustersInCurrentAccount"
    effect = "Allow"
    actions = [
      "ecs:CreateCluster",
      "ecs:DeleteCluster",
      "ecs:DescribeClusters",
      "ecs:TagResource",
      "ecs:UntagResource",
      "ecs:UpdateCluster",
    ]
    resources = ["arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:cluster/*"]
  }

  statement {
    sid       = "ListEcsClusters"
    effect    = "Allow"
    actions   = ["ecs:ListClusters"]
    resources = ["*"]
  }

  statement {
    sid    = "CreateEcsServicesInCurrentAccount"
    effect = "Allow"
    actions = [
      "ecs:CreateService",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:service/*/*",
      "arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:cluster/*",
    ]
  }

  statement {
    sid       = "AllowDescribeTaskDefinition"
    effect    = "Allow"
    actions   = ["ecs:DescribeTaskDefinition"]
    resources = ["*"]
  }

  statement {
    sid    = "ManageEcsServicesInCurrentAccount"
    effect = "Allow"
    actions = [
      "ecs:DeleteService",
      "ecs:DescribeServices",
      "ecs:TagResource",
      "ecs:UntagResource",
      "ecs:UpdateService",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:service/*/*",
    ]
  }

  statement {
    sid       = "ListEcsServices"
    effect    = "Allow"
    actions   = ["ecs:ListServices"]
    resources = ["arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:cluster/*"]
  }

  statement {
    sid    = "ManageEcsTaskDefinitionsInCurrentAccount"
    effect = "Allow"
    actions = [
      "ecs:DeregisterTaskDefinition",
      "ecs:DescribeTaskDefinition",
      "ecs:RegisterTaskDefinition",
      "ecs:TagResource",
      "ecs:UntagResource",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:ecs:*:${data.aws_caller_identity.current.account_id}:task-definition/*",
    ]
  }

  statement {
    sid       = "ListEcsTaskDefinitions"
    effect    = "Allow"
    actions   = ["ecs:ListTaskDefinitions"]
    resources = ["*"]
  }

  statement {
    sid     = "PassEcsTaskAndExecutionRoles"
    effect  = "Allow"
    actions = ["iam:PassRole"]
    resources = [
      aws_iam_role.script_runner_ecs_task.arn,
      aws_iam_role.script_runner_ecs_execution.arn,
    ]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  # RunInstances authorizes several resource types; scope each created or
  # selected resource to this account rather than granting ec2:* on "*".
  statement {
    sid    = "LaunchEc2InstancesInCurrentAccount"
    effect = "Allow"
    actions = [
      "ec2:RunInstances",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:instance/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:image/*",
      "arn:${data.aws_partition.current.partition}:ec2:*::image/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:volume/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:network-interface/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:security-group/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:subnet/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:key-pair/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:launch-template/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:placement-group/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:snapshot/*",
    ]
  }

  statement {
    sid    = "ManageEc2InstancesAndEbsVolumesInCurrentAccount"
    effect = "Allow"
    actions = [
      "ec2:StartInstances",
      "ec2:StopInstances",
      "ec2:TerminateInstances",
      "ec2:ModifyInstanceAttribute",
      "ec2:CreateVolume",
      "ec2:AttachVolume",
      "ec2:DetachVolume",
      "ec2:ModifyVolume",
      "ec2:DeleteVolume",
      "ec2:CreateTags",
      "ec2:DeleteTags",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:instance/*",
      "arn:${data.aws_partition.current.partition}:ec2:*:${data.aws_caller_identity.current.account_id}:volume/*",
    ]
  }

  statement {
    sid    = "DescribeEc2Resources"
    effect = "Allow"
    actions = [
      "ec2:DescribeAvailabilityZones",
      "ec2:DescribeImages",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeKeyPairs",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSnapshots",
      "ec2:DescribeSubnets",
      "ec2:DescribeTags",
      "ec2:DescribeVolumes",
      "ec2:DescribeVpcs",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageCloudWatchLogGroupsInCurrentAccount"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
      "logs:ListTagsForResource",
      "logs:ListTagsLogGroup"
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:logs:*:${data.aws_caller_identity.current.account_id}:log-group:*",
      "arn:${data.aws_partition.current.partition}:logs:*:${data.aws_caller_identity.current.account_id}:log-group:*:*",
    ]
  }

  statement {
    sid       = "DescribeCloudWatchLogGroups"
    effect    = "Allow"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }

  statement {
    sid    = "ManageAlbListenerRulesAndTargetGroupsInCurrentAccount"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:CreateRule",
      "elasticloadbalancing:ModifyRule",
      "elasticloadbalancing:DeleteRule",
      "elasticloadbalancing:CreateTargetGroup",
      "elasticloadbalancing:ModifyTargetGroup",
      "elasticloadbalancing:ModifyTargetGroupAttributes",
      "elasticloadbalancing:DeleteTargetGroup",
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags",
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:elasticloadbalancing:*:${data.aws_caller_identity.current.account_id}:targetgroup/*/*",
      "arn:${data.aws_partition.current.partition}:elasticloadbalancing:*:${data.aws_caller_identity.current.account_id}:listener-rule/app/*/*/*",
      "arn:${data.aws_partition.current.partition}:elasticloadbalancing:*:${data.aws_caller_identity.current.account_id}:listener/app/*/*/*",
    ]
  }

  statement {
    sid    = "DescribeAlbResources"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:DescribeListeners",
      "elasticloadbalancing:DescribeLoadBalancers",
      "elasticloadbalancing:DescribeRules",
      "elasticloadbalancing:DescribeTags",
      "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTargetHealth",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "script_runner_ecs_task" {
  name        = "${local.application_name}-script-runner-task"
  description = "Permissions for script-runner tasks to manage configured resources in this account."
  policy      = data.aws_iam_policy_document.script_runner_ecs_task.json
  tags        = local.tags
}

resource "aws_iam_role_policy_attachment" "script_runner_ecs_task" {
  role       = aws_iam_role.script_runner_ecs_task.name
  policy_arn = aws_iam_policy.script_runner_ecs_task.arn
}

# A managed policy is limited to 6,144 characters, so the build flow's permissions
# (events table, Step Functions callback, Bedrock) are a second policy on the same role.
data "aws_iam_policy_document" "script_runner_ecs_task_build_flow" {
  statement {
    sid       = "ReadWriteBuildEvents"
    effect    = "Allow"
    actions   = ["dynamodb:GetItem", "dynamodb:Query", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.build_review.arn]
  }

  statement {
    sid       = "PublishJobCompletionAlert"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.job_completion.arn]
  }

  statement {
    sid       = "UseJobCompletionKey"
    effect    = "Allow"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [aws_kms_key.job_completion.arn]
  }

  statement {
    sid       = "ReportScriptResult"
    effect    = "Allow"
    actions   = ["states:SendTaskSuccess", "states:SendTaskFailure"]
    resources = ["*"]
  }

  statement {
    sid       = "InvokeBedrockInferenceProfile"
    effect    = "Allow"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:${data.aws_partition.current.partition}:bedrock:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:inference-profile/${local.bedrock_model_id}"]
  }

  # prototype_deployment.py creates one table per prototype application.
  statement {
    sid    = "ManagePrototypeAppTables"
    effect = "Allow"
    actions = [
      "dynamodb:CreateTable",
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:UpdateTimeToLive",
      "dynamodb:ListTagsOfResource",
      "dynamodb:TagResource",
    ]
    resources = [local.prototype_app_table_arn_pattern]
  }

  statement {
    sid       = "PassPrototypeAppTaskRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.prototype_app_task.arn]
  }

  # The dns stage upserts the prototype CNAME and waits for the change to propagate.
  statement {
    sid    = "ManagePrototypeDnsRecords"
    effect = "Allow"
    actions = [
      "route53:GetHostedZone",
      "route53:ListResourceRecordSets",
      "route53:ChangeResourceRecordSets",
    ]
    resources = [data.aws_route53_zone.prototype_deployment.arn]
  }

  statement {
    sid       = "ReadPrototypeDnsChange"
    effect    = "Allow"
    actions   = ["route53:GetChange"]
    resources = ["arn:${data.aws_partition.current.partition}:route53:::change/*"]
  }

  # The profile routes to the foundation model in any of its geography's regions.
  statement {
    sid       = "InvokeBedrockFoundationModel"
    effect    = "Allow"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:${data.aws_partition.current.partition}:bedrock:*::foundation-model/${local.bedrock_foundation_model_id}*"]

    condition {
      test     = "StringLike"
      variable = "bedrock:InferenceProfileArn"
      values   = ["arn:${data.aws_partition.current.partition}:bedrock:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:inference-profile/${local.bedrock_model_id}"]
    }
  }
}

# The role is created here, so the account-role lookup in s3.tf cannot see it; grant the staging bucket key directly.
resource "aws_iam_role_policy" "script_runner_ecs_task_staging_bucket_kms" {
  name   = "${local.application_name}-script-runner-staging-bucket-kms"
  role   = aws_iam_role.script_runner_ecs_task.name
  policy = data.aws_iam_policy_document.ecs_staging_bucket_kms.json
}

resource "aws_iam_policy" "script_runner_ecs_task_build_flow" {
  name        = "${local.application_name}-script-runner-task-build-flow"
  description = "Permissions for script-runner tasks to write build events, report results to Step Functions and invoke Bedrock."
  policy      = data.aws_iam_policy_document.script_runner_ecs_task_build_flow.json
  tags        = local.tags
}

resource "aws_iam_role_policy_attachment" "script_runner_ecs_task_build_flow" {
  role       = aws_iam_role.script_runner_ecs_task.name
  policy_arn = aws_iam_policy.script_runner_ecs_task_build_flow.arn
}

# ---------- Prototype application task role ----------
# Shared by every deployed prototype app (prototype_deployment.py sets it as the
# task role). Access is limited to the per-app tables, named prototype-<request id>.
locals {
  prototype_app_table_arn_pattern = "arn:${data.aws_partition.current.partition}:dynamodb:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/prototype-*"
}

resource "aws_iam_role" "prototype_app_task" {
  name               = "${local.application_name}-prototype-app-task"
  assume_role_policy = data.aws_iam_policy_document.script_runner_ecs_assume_role.json
  tags               = local.tags
}

data "aws_iam_policy_document" "prototype_app_task" {
  statement {
    sid    = "ReadWritePrototypeAppTables"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:DeleteItem",
      "dynamodb:Scan",
    ]
    resources = [local.prototype_app_table_arn_pattern]
  }
}

resource "aws_iam_role_policy" "prototype_app_task" {
  name   = "${local.application_name}-prototype-app-task"
  role   = aws_iam_role.prototype_app_task.id
  policy = data.aws_iam_policy_document.prototype_app_task.json
}

# ---------- EC2 capacity: gives the task access to a Docker daemon ----------
# Fargate cannot run docker, and the prototype image build needs docker/buildx,
# so each script runner build runs on a disposable ECS-optimised EC2 instance and
# use its Docker daemon via the mounted socket.

data "aws_ssm_parameter" "ecs_optimized_ami" {
  name = "/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id"
}

data "aws_iam_policy_document" "script_runner_ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "script_runner_ec2_instance" {
  name               = "${local.script_runner_role_name_prefix}-ec2-instance"
  assume_role_policy = data.aws_iam_policy_document.script_runner_ec2_assume_role.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "script_runner_ec2_instance" {
  for_each = toset([
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonEC2ContainerServiceforEC2Role",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore",
  ])

  role       = aws_iam_role.script_runner_ec2_instance.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "script_runner_ec2_instance" {
  name = "${local.script_runner_role_name_prefix}-ec2-instance"
  role = aws_iam_role.script_runner_ec2_instance.name
  tags = local.tags
}

resource "aws_launch_template" "script_runner" {
  name_prefix                          = "${local.application_name}-script-runner-"
  image_id                             = data.aws_ssm_parameter.ecs_optimized_ami.value
  instance_type                        = "t3.medium"
  instance_initiated_shutdown_behavior = "terminate"
  vpc_security_group_ids               = [aws_security_group.script_runner_task.id]
  user_data                            = base64encode("#!/bin/bash\necho ECS_CLUSTER=${aws_ecs_cluster.script_runner.name} >> /etc/ecs/ecs.config\n")
  tags                                 = local.tags

  iam_instance_profile {
    arn = aws_iam_instance_profile.script_runner_ec2_instance.arn
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 50
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = aws_kms_key.script_runner_ebs.arn
      delete_on_termination = true
    }
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.tags, { Name = "${local.application_name}-script-runner" })
  }
}

resource "aws_ecs_task_definition" "script_runner" {
  family                   = local.script_runner_task_definition_family
  requires_compatibilities = ["EC2"]
  # Host networking so the build script can reach containers it publishes on
  # the instance's Docker daemon (the image smoke test hits 127.0.0.1).
  network_mode       = "host"
  cpu                = local.script_runner_task_cpu
  memory             = local.script_runner_task_memory
  execution_role_arn = aws_iam_role.script_runner_ecs_execution.arn
  task_role_arn      = aws_iam_role.script_runner_ecs_task.arn
  tags               = local.tags

  volume {
    name      = "docker-socket"
    host_path = "/var/run/docker.sock"
  }

  dynamic "volume" {
    for_each = local.script_runner_scratch_volumes

    content {
      name = volume.key
    }
  }

  container_definitions = jsonencode([local.script_runner_ec2_container_definition])
}

resource "aws_ecs_task_definition" "script_runner_fargate" {
  family                   = local.script_runner_fargate_task_definition_family
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = local.script_runner_task_cpu
  memory                   = local.script_runner_task_memory
  execution_role_arn       = aws_iam_role.script_runner_ecs_execution.arn
  task_role_arn            = aws_iam_role.script_runner_ecs_task.arn
  container_definitions    = jsonencode([local.script_runner_container_definition])
  tags                     = local.tags

  dynamic "volume" {
    for_each = local.script_runner_scratch_volumes

    content {
      name = volume.key
    }
  }
}

data "aws_iam_policy_document" "script_runner_ebs" {
  statement {
    sid       = "EnableAccountIAMPermissions"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid    = "AllowBuildOrchestrationKeyUse"
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.step_functions_common.arn]
    }
  }

  statement {
    sid       = "AllowBuildOrchestrationResourceGrants"
    effect    = "Allow"
    actions   = ["kms:CreateGrant"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.step_functions_common.arn]
    }

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

resource "aws_kms_key" "script_runner_ebs" {
  description             = "Encrypt EBS volumes for the script runner EC2 instances"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.script_runner_ebs.json
  tags                    = local.tags
}

resource "aws_kms_alias" "script_runner_ebs" {
  name          = "alias/${local.application_name}-script-runner-ebs"
  target_key_id = aws_kms_key.script_runner_ebs.key_id
}
