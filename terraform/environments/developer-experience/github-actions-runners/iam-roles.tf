module "lambda_sync_iam_role" {
  count = local.is-development ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-iam.git//modules/iam-role?ref=ba3fd6ded6911e0454092147fe3704171cc05e00" # v6.8.1

  name            = "${local.component_name}-lambda-sync"
  use_name_prefix = false

  enable_github_oidc = true

  oidc_wildcard_subjects = ["ministryofjustice@2203574/developer-experience-github-actions-runners@1483704890:*"]

  create_inline_policy = true
  inline_policy_permissions = {
    KMSAccess = {
      effect = "Allow"
      actions = [
        "kms:Decrypt",
        "kms:Encrypt",
        "kms:GenerateDataKey"
      ]
      resources = [module.kms_key[0].key_arn]
    }
    S3BucketAccess = {
      effect = "Allow"
      actions = [
        "s3:ListBucket",
        "s3:GetBucketLocation",
        "s3:ListBucketVersions"
      ]
      resources = [module.s3_bucket[0].s3_bucket_arn]
    }
    S3ObjectAccess = {
      effect = "Allow"
      actions = [
        "s3:DeleteObject",
        "s3:GetObject",
        "s3:PutObject"
      ]
      resources = ["${module.s3_bucket[0].s3_bucket_arn}/*"]
    }
  }
}

module "ami_builder_instance_iam_role" {
  count = local.is-development ? 1 : 0

  source                  = "git::https://github.com/terraform-aws-modules/terraform-aws-iam.git//modules/iam-role?ref=ba3fd6ded6911e0454092147fe3704171cc05e00" # v6.8.1
  name                    = "${local.component_name}-ami-builder-instance"
  use_name_prefix         = false
  create_instance_profile = true

  trust_policy_permissions = {
    TrustRoleAndServiceToAssume = {
      effect  = "Allow"
      actions = ["sts:AssumeRole"]
      principals = [{
        type        = "Service"
        identifiers = ["ec2.amazonaws.com"]
      }]
    }
  }

  policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}

module "ami_builder_iam_role" {
  count = local.is-development ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-iam.git//modules/iam-role?ref=ba3fd6ded6911e0454092147fe3704171cc05e00" # v6.8.1

  name            = "${local.component_name}-ami-builder"
  use_name_prefix = false

  enable_github_oidc = true

  oidc_wildcard_subjects = ["ministryofjustice@2203574/developer-experience-github-actions-runners@1483704890:*"]

  create_inline_policy = true
  inline_policy_permissions = {
    Ec2Permissions = {
      effect = "Allow"
      actions = [
        "ec2:AttachVolume",
        "ec2:AuthorizeSecurityGroupIngress",
        "ec2:CopyImage",
        "ec2:CreateImage",
        "ec2:CreateKeyPair",
        "ec2:CreateSecurityGroup",
        "ec2:CreateSnapshot",
        "ec2:CreateTags",
        "ec2:CreateVolume",
        "ec2:DeleteKeyPair",
        "ec2:DeleteSecurityGroup",
        "ec2:DeleteSnapshot",
        "ec2:DeleteVolume",
        "ec2:DeregisterImage",
        "ec2:DescribeImageAttribute",
        "ec2:DescribeImages",
        "ec2:DescribeInstances",
        "ec2:DescribeInstanceStatus",
        "ec2:DescribeRegions",
        "ec2:DescribeSecurityGroups",
        "ec2:DescribeSnapshots",
        "ec2:DescribeSubnets",
        "ec2:DescribeTags",
        "ec2:DescribeVolumes",
        "ec2:DetachVolume",
        "ec2:GetPasswordData",
        "ec2:ModifyImageAttribute",
        "ec2:ModifyInstanceAttribute",
        "ec2:ModifySnapshotAttribute",
        "ec2:RegisterImage",
        "ec2:RunInstances",
        "ec2:StopInstances",
        "ec2:TerminateInstances",
      ]
      resources = ["*"]
    }
    IamInstanceProfilePermissions = {
      effect    = "Allow"
      actions   = ["iam:GetInstanceProfile"]
      resources = [module.ami_builder_instance_iam_role[0].instance_profile_arn]
    }
    IamPassRolePermissions = {
      effect    = "Allow"
      actions   = ["iam:PassRole"]
      resources = [module.ami_builder_instance_iam_role[0].arn]
      condition = [{
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = ["ec2.amazonaws.com"]
      }]
    }
    SsmStartSessionPermissions = {
      effect    = "Allow"
      actions   = ["ssm:StartSession"]
      resources = ["arn:aws:ec2:eu-west-2:${data.aws_caller_identity.current.account_id}:instance/*"]
      condition = [{
        test     = "StringEquals"
        variable = "ssm:resourceTag/ManagedBy"
        values   = ["Packer"]
      }]
    }
    SsmStartPortForwardingDocumentPermissions = {
      effect  = "Allow"
      actions = ["ssm:StartSession"]
      resources = [
        "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:document/AWS-StartPortForwardingSession"
      ]
    }
    SsmManageOwnSessionsPermissions = {
      effect = "Allow"
      actions = [
        "ssm:TerminateSession",
        "ssmmessages:OpenDataChannel",
      ]
      resources = ["arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:session/*"]
      condition = [{
        test     = "StringEquals"
        variable = "ssm:resourceTag/aws:ssmmessages:session-id"
        values   = ["&{aws:userid}"]
      }]
    }
    KmsPermissions = {
      effect = "Allow"
      actions = [
        "kms:Decrypt",
        "kms:DescribeKey",
        "kms:GenerateDataKeyWithoutPlaintext",
        "kms:ReEncrypt*",
      ]
      resources = [module.kms_key[0].key_arn]
    }
    CreateEbsKeyGrant = {
      effect    = "Allow"
      actions   = ["kms:CreateGrant"]
      resources = [module.kms_key[0].key_arn]
      condition = [{
        test     = "Bool"
        variable = "kms:GrantIsForAWSResource"
        values   = ["true"]
      }]
    }
  }
}
