# Shared /u01 and /stage filesystems, mounted by the ebsapps instances and ebsdb.

module "efs_u01" {
  # https://github.com/ministryofjustice/laa-ccms-terraform-modules/commit/10d2292
  source = "github.com/ministryofjustice/laa-ccms-terraform-modules//modules/efs?ref=10d2292"

  name               = "${local.component_name}-${local.env_label}-ebsapps-u01"
  subnet_ids         = local.private_subnets
  security_group_ids = [aws_security_group.ebsapps_efs.id]
  kms_key_id         = data.aws_kms_key.general_shared.arn
  tags               = local.tags

  alarms = {
    topic_arn = data.aws_sns_topic.alerts.arn
  }
}

module "efs_stage" {
  # https://github.com/ministryofjustice/laa-ccms-terraform-modules/commit/10d2292
  source = "github.com/ministryofjustice/laa-ccms-terraform-modules//modules/efs?ref=10d2292"

  name               = "${local.component_name}-${local.env_label}-ebsapps-stage"
  subnet_ids         = local.private_subnets
  security_group_ids = [aws_security_group.ebsapps_efs.id]
  kms_key_id         = data.aws_kms_key.general_shared.arn
  tags               = local.tags

  alarms = {
    topic_arn = data.aws_sns_topic.alerts.arn
  }
}
