locals {
  env_label = "feasibility"

  ebs_base      = "ccms-ebs"
  ebs_variant   = "fin"
  dns_env_label = "upg"

  private_subnets = [
    data.aws_subnet.private_subnets_a.id,
    data.aws_subnet.private_subnets_b.id,
    data.aws_subnet.private_subnets_c.id,
  ]

  # Number of EBS apps instances; ebsapps_ami_ids needs one AMI per instance
  ebsapps_count = local.application_data.accounts[local.environment].ebsapps_count

  # Mount points with disk usage alarms. Each must exist on the instance, or its alarm stays in
  # INSUFFICIENT_DATA. The EFS-backed /u01 and /stage are left out: the CloudWatch agent ignores
  # NFS mounts, and the EFS module alarms on them instead.
  ebsapps_disk_paths = ["/", "/temp", "/home"]
  ebsdb_disk_paths = [
    "/", "/temp", "/home", "/backup",
    "/CCMS/EBS/arch", "/CCMS/EBS/diag", "/CCMS/EBS/redoA", "/CCMS/EBS/redoB", "/CCMS/EBS/techst",
  ]
}
