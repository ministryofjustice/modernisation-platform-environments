
## sg for ftp
resource "aws_security_group" "ftp_sg" {
  name        = "${var.lambda_name}-sg"
  description = "Allow outbound connection"
  vpc_id      = var.vpc_id

  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  dynamic "egress" {
    for_each = var.lambda_name == lower("LAA-ftp-1stlocate-ccms-inbound-${var.env}") ? [1] : []

    content {
      from_port       = 8022
      to_port         = 8022
      protocol        = "tcp"
      security_groups = [data.aws_security_group.ec2_sg_ftp.id]
    }
  }

  egress {
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [data.aws_security_group.ec2_sg_ftp.id]
  }

  dynamic "egress" {
    for_each = contains(["preproduction", "production"], var.env) && var.lambda_name == lower("LAA-ftp-1stlocate-ccms-inbound-${var.env}") ? [1] : []

    content {
      from_port   = 8022
      to_port     = 8022
      protocol    = "tcp"
      cidr_blocks = [jsondecode(data.aws_secretsmanager_secret_version.secrets["LAA-ftp-1stlocate-ccms-inbound"].secret_string)["HOST_CIDR"]]
    }
  }

  dynamic "egress" {
    for_each = contains(["preproduction", "production"], var.env) && contains([
      lower("LAA-ftp-xerox-ccms-outbound-${var.env}"),
      lower("LAA-ftp-xerox-ccms-outbound-peterborough-${var.env}")
    ], var.lambda_name) ? [1] : []

    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [jsondecode(data.aws_secretsmanager_secret_version.secrets["LAA-ftp-xerox-outbound"].secret_string)["HOST_CIDR"]]
    }
  }

  dynamic "egress" {
    for_each = contains(["preproduction", "production"], var.env) && contains([
      lower("LAA-ftp-eckoh-inbound-ccms-${var.env}"),
      lower("LAA-ftp-eckoh-outbound-ccms-${var.env}")
    ], var.lambda_name) ? [1] : []

    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [jsondecode(data.aws_secretsmanager_secret_version.secrets["LAA-ftp-eckoh-inbound-ccms"].secret_string)["HOST_CIDR"]]
    }
  }

  dynamic "egress" {
    for_each = contains(["preproduction", "production"], var.env) && contains([
      lower("LAA-ftp-allpay-inbound-ccms-${var.env}"),
      lower("LAA-ftp-allpay-outbound-ccms-${var.env}")
    ], var.lambda_name) ? [1] : []

    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [jsondecode(data.aws_secretsmanager_secret_version.secrets["LAA-ftp-allpay-inbound-ccms"].secret_string)["HOST_CIDR"]]
    }
  }

  dynamic "egress" {
    for_each = contains(["preproduction", "production"], var.env) && var.lambda_name == lower("LAA-ftp-rossendales-ccms-inbound-${var.env}") ? [1] : []

    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [jsondecode(data.aws_secretsmanager_secret_version.secrets["LAA-ftp-rossendales-ccms-inbound"].secret_string)["HOST_CIDR"]]
    }
  }

}

# Reference FTP EC2 security group
data "aws_security_group" "ec2_sg_ftp" {
  vpc_id = var.vpc_id
  filter {
    name   = "group-name"
    values = ["ec2_sg_ftp"]
  }
}

## lambda role for ftp
resource "aws_iam_role" "ftp_lambda_role" {
  name = "${var.lambda_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.ftp_lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_policy" "ftp_policy" {
  name = "${var.lambda_name}-policy"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Action   = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DeleteNetworkInterface"],
        Effect   = "Allow",
        Resource = "*"
      },
      {
        Action : [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:DeleteObject"
        ],
        Effect = "Allow",
        Resource = [
          "arn:aws:s3:::${var.ftp_bucket}",
          "arn:aws:s3:::${var.ftp_bucket}/*",
          "arn:aws:s3:::${var.s3_bucket_ftp}",
          "arn:aws:s3:::${var.s3_bucket_ftp}/*",
          "arn:aws:s3:::${var.s3_bucket_layer_ftp}",
          "arn:aws:s3:::${var.s3_bucket_layer_ftp}/*"
        ]
      },
      {
        Action : [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret",
          "secretsmanager:ListSecretVersionIds"
        ],
        Effect   = "Allow",
        Resource = var.secret_arn
      }
    ]
  })
}




resource "aws_iam_role_policy_attachment" "ftp_lambda_policy_attach" {
  role       = aws_iam_role.ftp_lambda_role.name
  policy_arn = aws_iam_policy.ftp_policy.arn
}

### lambda layer for python dependencies
resource "aws_lambda_layer_version" "ftp_layer" {
  layer_name               = "ftpclientlayer"
  compatible_runtimes      = ["python3.13"]
  s3_bucket                = var.s3_bucket_layer_ftp
  s3_key                   = var.s3_object_ftp_clientlibs
  compatible_architectures = ["x86_64"]
  description              = "Lambda Layer for ccms ebs ftp lambda contains pycurl and other dependencies"
}
#### lambda function for ftp inbound
resource "aws_lambda_function" "ftp_lambda" {
  function_name = var.lambda_name
  role          = aws_iam_role.ftp_lambda_role.arn
  handler       = "ftp-client.lambda_handler"
  runtime       = "python3.13"
  timeout       = 900
  memory_size   = var.lambda_memory # Sets memory defaults to 4gb
  layers        = [aws_lambda_layer_version.ftp_layer.arn]

  s3_bucket = var.s3_bucket_ftp
  s3_key    = var.s3_object_ftp_client

  ephemeral_storage {
    size = var.lambda_storage # Sets ephemeral storage defaults to 1GB (/tmp space)
  }

  vpc_config {
    subnet_ids         = var.subnet_ids
    security_group_ids = [aws_security_group.ftp_sg.id]
  }

  environment {
    variables = {
      PORT                  = var.ftp_port
      PROTOCOL              = var.ftp_protocol
      FILETYPES             = var.ftp_file_types
      TRANSFERTYPE          = var.ftp_transfer_type
      LOCALPATH             = var.ftp_local_path
      REMOTEPATH            = var.ftp_remote_path
      REQUIRE_SSL           = var.ftp_require_ssl
      CA_CERT               = var.ftp_ca_cert
      CERT                  = var.ftp_cert
      KEY                   = var.ftp_key
      KEY_TYPE              = var.ftp_key_type
      S3BUCKET              = var.ftp_bucket
      FILEREMOVE            = var.ftp_file_remove
      SKIP_KEY_VERIFICATION = var.skip_key_verification
      SECRET_NAME           = var.secret_name
    }
  }
}
# ### cw rule for schedule
resource "aws_cloudwatch_event_rule" "ftp_schedule" {
  count               = contains(var.enabled_cron_in_environments, var.env) ? 1 : 0
  name                = "${var.lambda_name}-schedule"
  schedule_expression = var.ftp_cron
}
### cw event lambda target
resource "aws_cloudwatch_event_target" "ftp_target" {
  count     = contains(var.enabled_cron_in_environments, var.env) ? 1 : 0
  rule      = aws_cloudwatch_event_rule.ftp_schedule[count.index].name
  target_id = "ftp-lambda"
  arn       = aws_lambda_function.ftp_lambda.arn
}

### allow cw to event in lambda
resource "aws_lambda_permission" "ftp_permission" {
  count         = contains(var.enabled_cron_in_environments, var.env) ? 1 : 0
  statement_id  = "AllowExecutionFromCloudWatch"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ftp_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.ftp_schedule[count.index].arn
}

locals {
  # ftp_tp_secret_value = jsondecode(data.aws_secretsmanager_secret_version.ftp_tp_secret_value.secret_string)
  secret_ids = [
    "LAA-ftp-allpay-inbound-ccms",
    "LAA-ftp-rossendales-ccms-inbound",
    "LAA-ftp-eckoh-inbound-ccms",
    "LAA-ftp-1stlocate-ccms-inbound",
    "LAA-ftp-xerox-outbound"
  ]
}

# Fetch each secret's current version
data "aws_secretsmanager_secret_version" "secrets" {
  for_each = toset(local.secret_ids)

  secret_id = "${each.value}-${var.env}"
}