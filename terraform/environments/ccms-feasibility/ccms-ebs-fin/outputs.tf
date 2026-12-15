output "ebsdb_instance_id" {
  description = "Instance ID of the EBS DB instance — used for terraform import commands"
  value       = module.oracle_ebs_db.instance_id
}

output "ebsapps_instance_ids" {
  description = "Instance IDs of the EBS Apps instances — used for terraform import commands"
  value       = module.oracle_ebs_apps[*].instance_id
}

output "ebsapps_efs_ids" {
  description = "EFS filesystem IDs for the shared /u01 and /stage filesystems (mounted by ebsdb and the ebsapps instances) — used when mounting on the instances"
  value = {
    u01   = module.efs_u01.file_system_id
    stage = module.efs_stage.file_system_id
  }
}
