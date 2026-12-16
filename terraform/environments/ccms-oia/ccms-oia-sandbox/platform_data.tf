# Current account data
data "aws_region" "current" {}

data "aws_caller_identity" "current" {
  count = local.is-development ? 1 : 0
}

# VPC and subnet data
data "aws_vpc" "shared" {
  count = local.is-development ? 1 : 0
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}"
  }
}

data "aws_subnets" "shared-data" {
  count = local.is-development ? 1 : 0
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.shared[0].id]
  }
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-data*"
  }
}

data "aws_subnets" "shared-private" {
  count = local.is-development ? 1 : 0
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.shared[0].id]
  }
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-private*"
  }
}

data "aws_subnets" "shared-public" {
  count = local.is-development ? 1 : 0
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.shared[0].id]
  }
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-public*"
  }
}

data "aws_subnet" "data_subnets_a" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-data-${data.aws_region.current.region}a"
  }
}

data "aws_subnet" "data_subnets_b" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-data-${data.aws_region.current.region}b"
  }
}

data "aws_subnet" "data_subnets_c" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-data-${data.aws_region.current.region}c"
  }
}

data "aws_subnet" "private_subnets_a" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-private-${data.aws_region.current.region}a"
  }
}

data "aws_subnet" "private_subnets_b" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-private-${data.aws_region.current.region}b"
  }
}

data "aws_subnet" "private_subnets_c" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    "Name" = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-private-${data.aws_region.current.region}c"
  }
}

data "aws_subnet" "public_subnets_a" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-public-${data.aws_region.current.region}a"
  }
}

data "aws_subnet" "public_subnets_b" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-public-${data.aws_region.current.region}b"
  }
}

data "aws_subnet" "public_subnets_c" {
  count  = local.is-development ? 1 : 0
  vpc_id = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-${var.networking[0].set}-public-${data.aws_region.current.region}c"
  }
}


# VPC Endpoint subnet lookup (used to identify shared VPCE subnets)
data "aws_subnets" "shared_vpce" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc

  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.shared[0].id]
  }
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-protected*"
  }
}

data "aws_subnet" "vpce_subnets_a" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc
  vpc_id   = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-protected-${data.aws_region.current.name}a"
  }
}

data "aws_subnet" "vpce_subnets_b" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc
  vpc_id   = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-protected-${data.aws_region.current.name}b"
  }
}

data "aws_subnet" "vpce_subnets_c" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc
  vpc_id   = data.aws_vpc.shared[0].id
  tags = {
    Name = "${var.networking[0].business-unit}-${local.environment}-protected-${data.aws_region.current.name}c"
  }
}

data "aws_prefix_list" "s3" {
  count = local.is-development ? 1 : 0
  name  = "com.amazonaws.${data.aws_region.current.name}.s3"
}

# Route53 DNS data
data "aws_route53_zone" "external" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc

  name         = "${var.networking[0].business-unit}-${local.environment}.modernisation-platform.service.justice.gov.uk."
  private_zone = false
}

data "aws_route53_zone" "inner" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc

  name         = "${var.networking[0].business-unit}-${local.environment}.modernisation-platform.internal."
  private_zone = true
}

data "aws_route53_zone" "network-services" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-network-services

  name         = "modernisation-platform.service.justice.gov.uk."
  private_zone = false
}

# Shared KMS keys (per business unit)
data "aws_kms_key" "general_shared" {
  count  = local.is-development ? 1 : 0
  key_id = "arn:aws:kms:eu-west-2:${local.environment_management.account_ids["core-shared-services-production"]}:alias/general-${var.networking[0].business-unit}"
}

data "aws_kms_key" "ebs_shared" {
  count  = local.is-development ? 1 : 0
  key_id = "arn:aws:kms:eu-west-2:${local.environment_management.account_ids["core-shared-services-production"]}:alias/ebs-${var.networking[0].business-unit}"
}

data "aws_kms_key" "rds_shared" {
  count  = local.is-development ? 1 : 0
  key_id = "arn:aws:kms:eu-west-2:${local.environment_management.account_ids["core-shared-services-production"]}:alias/rds-${var.networking[0].business-unit}"
}

# State for core-network-services resource information
data "terraform_remote_state" "core_network_services" {
  count   = local.is-development ? 1 : 0
  backend = "s3"
  config = {
    acl     = "bucket-owner-full-control"
    bucket  = "modernisation-platform-terraform-state"
    key     = "environments/accounts/core-network-services/core-network-services-production/terraform.tfstate"
    region  = "eu-west-2"
    encrypt = "true"
  }
}

data "aws_organizations_organization" "root_account" {
  count = local.is-development ? 1 : 0
}

# Retrieve information about the modernisation platform account
data "aws_caller_identity" "modernisation_platform" {
  count    = local.is-development ? 1 : 0
  provider = aws.modernisation-platform
}

# caller account information to instantiate aws.oidc provider
data "aws_caller_identity" "original_session" {
  provider = aws.original-session
}

data "aws_iam_session_context" "whoami" {
  count    = local.is-development ? 1 : 0
  provider = aws.original-session
  arn      = data.aws_caller_identity.original_session.arn
}

# Get the environments file from the main repository
data "http" "environments_file" {
  url = "https://raw.githubusercontent.com/ministryofjustice/modernisation-platform/main/environments/${local.application_name}.json"
}
