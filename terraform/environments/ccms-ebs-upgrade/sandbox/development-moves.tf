moved {
  from = aws_acm_certificate.external
  to   = aws_acm_certificate.external[0]
}

moved {
  from = aws_security_group.sg_ebsapps_lb
  to   = aws_security_group.sg_ebsapps_lb[0]
}

moved {
  from = aws_vpc_security_group_ingress_rule.sandbox_lb_ingress_workspace
  to   = aws_vpc_security_group_ingress_rule.sandbox_lb_ingress_workspace[0]
}

moved {
  from = aws_vpc_security_group_egress_rule.sandbox_lb_egress
  to   = aws_vpc_security_group_egress_rule.sandbox_lb_egress[0]
}

moved {
  from = aws_lb.ebsapps_lb
  to   = aws_lb.ebsapps_lb[0]
}

moved {
  from = aws_lb_listener.ebsapps_listener
  to   = aws_lb_listener.ebsapps_listener[0]
}

moved {
  from = aws_lb_target_group.ebsapp_tg
  to   = aws_lb_target_group.ebsapp_tg[0]
}

moved {
  from = aws_instance.ec2_oracle_ebs
  to   = aws_instance.ec2_oracle_ebs[0]
}

moved {
  from = aws_ebs_volume.export_home
  to   = aws_ebs_volume.export_home[0]
}

moved {
  from = aws_volume_attachment.export_home_att
  to   = aws_volume_attachment.export_home_att[0]
}

moved {
  from = aws_ebs_volume.u01
  to   = aws_ebs_volume.u01[0]
}

moved {
  from = aws_volume_attachment.u01_att
  to   = aws_volume_attachment.u01_att[0]
}

moved {
  from = aws_ebs_volume.arch
  to   = aws_ebs_volume.arch[0]
}

moved {
  from = aws_volume_attachment.arch_att
  to   = aws_volume_attachment.arch_att[0]
}

moved {
  from = aws_ebs_volume.redoA
  to   = aws_ebs_volume.redoA[0]
}

moved {
  from = aws_volume_attachment.redoA_att
  to   = aws_volume_attachment.redoA_att[0]
}

moved {
  from = aws_ebs_volume.techst
  to   = aws_ebs_volume.techst[0]
}

moved {
  from = aws_volume_attachment.techst_att
  to   = aws_volume_attachment.techst_att[0]
}

moved {
  from = aws_ebs_volume.backup
  to   = aws_ebs_volume.backup[0]
}

moved {
  from = aws_volume_attachment.backup_att
  to   = aws_volume_attachment.backup_att[0]
}

moved {
  from = aws_ebs_volume.redoB
  to   = aws_ebs_volume.redoB[0]
}

moved {
  from = aws_volume_attachment.redoB_att
  to   = aws_volume_attachment.redoB_att[0]
}

moved {
  from = aws_ebs_volume.diag
  to   = aws_ebs_volume.diag[0]
}

moved {
  from = aws_volume_attachment.diag_att
  to   = aws_volume_attachment.diag_att[0]
}

moved {
  from = aws_ebs_volume.dbf01
  to   = aws_ebs_volume.dbf01[0]
}

moved {
  from = aws_volume_attachment.dbf01_att
  to   = aws_volume_attachment.dbf01_att[0]
}

moved {
  from = aws_ebs_volume.dbf02
  to   = aws_ebs_volume.dbf02[0]
}

moved {
  from = aws_volume_attachment.dbf02_att
  to   = aws_volume_attachment.dbf02_att[0]
}

moved {
  from = aws_ebs_volume.dbf03
  to   = aws_ebs_volume.dbf03[0]
}

moved {
  from = aws_volume_attachment.dbf03_att
  to   = aws_volume_attachment.dbf03_att[0]
}

moved {
  from = aws_ebs_volume.dbf04
  to   = aws_ebs_volume.dbf04[0]
}

moved {
  from = aws_volume_attachment.dbf04_att
  to   = aws_volume_attachment.dbf04_att[0]
}

moved {
  from = aws_security_group.ec2_sg_sandbox
  to   = aws_security_group.ec2_sg_sandbox[0]
}

moved {
  from = aws_vpc_security_group_ingress_rule.sandbox_ingress
  to   = aws_vpc_security_group_ingress_rule.sandbox_ingress[0]
}

moved {
  from = aws_vpc_security_group_egress_rule.sandbox_egress
  to   = aws_vpc_security_group_egress_rule.sandbox_egress[0]
}

moved {
  from = aws_vpc_security_group_egress_rule.sandbox_egress_443
  to   = aws_vpc_security_group_egress_rule.sandbox_egress_443[0]
}

moved {
  from = aws_iam_policy.ec2_ssm_policy
  to   = aws_iam_policy.ec2_ssm_policy[0]
}

moved {
  from = aws_iam_role.role_stsassume_oracle_base
  to   = aws_iam_role.role_stsassume_oracle_base[0]
}

moved {
  from = aws_iam_role_policy_attachment.ssm_logging_oracle_base
  to   = aws_iam_role_policy_attachment.ssm_logging_oracle_base[0]
}

moved {
  from = aws_iam_role_policy_attachment.ssm_policy_oracle_base
  to   = aws_iam_role_policy_attachment.ssm_policy_oracle_base[0]
}

moved {
  from = aws_iam_role_policy_attachment.secrets_manager_policy_oracle_base
  to   = aws_iam_role_policy_attachment.secrets_manager_policy_oracle_base[0]
}

moved {
  from = aws_iam_instance_profile.iam_instace_profile_ccms_base
  to   = aws_iam_instance_profile.iam_instace_profile_ccms_base[0]
}

moved {
  from = aws_iam_policy.cw_logging_policy
  to   = aws_iam_policy.cw_logging_policy[0]
}

moved {
  from = aws_iam_role_policy_attachment.cw_logging_policy
  to   = aws_iam_role_policy_attachment.cw_logging_policy[0]
}

moved {
  from = aws_iam_policy.rman_to_s3
  to   = aws_iam_policy.rman_to_s3[0]
}

moved {
  from = aws_iam_role_policy_attachment.rman_to_s3_policy
  to   = aws_iam_role_policy_attachment.rman_to_s3_policy[0]
}

moved {
  from = aws_iam_policy.ec2_operations_policy
  to   = aws_iam_policy.ec2_operations_policy[0]
}

moved {
  from = aws_iam_role_policy_attachment.ec2_operations_policy_att
  to   = aws_iam_role_policy_attachment.ec2_operations_policy_att[0]
}

moved {
  from = aws_iam_policy.ccms_ebs_shared_s3
  to   = aws_iam_policy.ccms_ebs_shared_s3[0]
}

moved {
  from = aws_iam_role_policy_attachment.ccms_ebs_shared_s3
  to   = aws_iam_role_policy_attachment.ccms_ebs_shared_s3[0]
}

moved {
  from = aws_route53_record.ebsdb
  to   = aws_route53_record.ebsdb[0]
}

moved {
  from = aws_route53_record.external
  to   = aws_route53_record.external[0]
}

moved {
  from = aws_s3_bucket.ccms_ebs_shared
  to   = aws_s3_bucket.ccms_ebs_shared[0]
}

moved {
  from = aws_s3_bucket_public_access_block.ccms_ebs_shared
  to   = aws_s3_bucket_public_access_block.ccms_ebs_shared[0]
}

moved {
  from = aws_s3_bucket_versioning.ccms_ebs_shared
  to   = aws_s3_bucket_versioning.ccms_ebs_shared[0]
}

moved {
  from = aws_s3_bucket_policy.shared_bucket_secure_transport
  to   = aws_s3_bucket_policy.shared_bucket_secure_transport[0]
}

moved {
  from = module.s3-bucket
  to   = module.s3-bucket[0]
}

moved {
  from = module.s3-bucket-logging
  to   = module.s3-bucket-logging[0]
}

moved {
  from = module.s3-bucket-dbbackup
  to   = module.s3-bucket-dbbackup[0]
}

