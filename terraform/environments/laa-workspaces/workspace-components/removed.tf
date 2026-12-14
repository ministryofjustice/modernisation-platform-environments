# STB-5247: the GuardDuty malware protection plan on the image-files bucket cannot be
# deleted by anyone in this account. GuardDuty's DeleteMalwareProtectionPlan pre-check
# requires the passed role (platform-owned GuardDutyS3MalwareProtectionRole) to be
# allowed events:DescribeRule / events:ListTargetsByRule, but the platform policy puts
# those actions under an events:ManagedBy condition they do not support, so they are
# implicitly denied. Drop the plan from state so the rest of the destroy can proceed;
# the orphaned plan is removed with the account.
removed {
  from = aws_guardduty_malware_protection_plan.malware_protection_plan

  lifecycle {
    destroy = false
  }
}
