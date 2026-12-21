# Bastion to run tests for cdc connection to data-claims read-replica. Delete this file after testing is complete
resource "aws_security_group" "ec2_test_instance" {
  # No ingress needed. SSM used for connecting to instance
  vpc_id = data.aws_vpc.shared.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

module "ec2_test_instance" {
  source = "github.com/ministryofjustice/modernisation-platform-terraform-ec2-instance"

  count = local.is-test ? 1 : 0

  providers = {
    aws.core-vpc = aws.core-vpc # core-vpc-(environment) holds the networking for all accounts
  }

  name = "test-dms"

  ami_name  = "al2023-ami-2023.12.20261215.0-kernel-6.12-x86_64"
  ami_owner = "137112412989"
  instance = {
    instance_type          = "t3.small"
    vpc_security_group_ids = [aws_security_group.ec2_test_instance.id]
  }

  iam_resource_names_prefix = "ec2-test-dms"

  business_unit     = "laa"
  environment       = "test"
  region            = "eu-west-2"
  availability_zone = "eu-west-2b"
  subnet_id         = "subnet-082f917f7abd1cd68"
}
