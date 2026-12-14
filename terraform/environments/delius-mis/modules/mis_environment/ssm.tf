######################################
# S3 Bucket for ssm session manager
######################################
module "s3_bucket_ssm_sessions" {

  source = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0


  bucket_prefix      = "${var.account_info.application_name}-${var.env_name}-ssm-sessions"
  versioning_enabled = false

  providers = {
    aws.bucket-replication = aws
  }

  tags = local.tags
}

resource "aws_ssm_patch_baseline" "bip1" {
  approved_patches = lookup(var.ssm_patching, "bip1_baseline_approved_patches", null)
  description      = "Apply security and bugfixes to Redhat Enterprise Linux BIP ${var.env_name} instances"
  name             = "RedHatPatchGroupBip${var.env_name}1Baseline"
  operating_system = "REDHAT_ENTERPRISE_LINUX"

  approval_rule {
    approve_until_date = var.ssm_patching.bip1_baseline_approve_until_date
    compliance_level   = "CRITICAL"

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["Security", "Bugfix"]
    }

    patch_filter {
      key    = "PRODUCT"
      values = ["*"]
    }

    patch_filter {
      key    = "SEVERITY"
      values = ["*"]
    }
  }

  tags = local.tags
}

resource "aws_ssm_patch_group" "bip1" {
  baseline_id = aws_ssm_patch_baseline.bip1.id
  patch_group = "${var.env_name}bip1"
}

resource "aws_ssm_patch_baseline" "bods1" {
  approved_patches = lookup(var.ssm_patching, "bods1_baseline_approved_patches", null)
  description      = "Apply security and bugfixes to Windows BODS ${var.env_name} instances"
  name             = "WindowsPatchGroupBods${var.env_name}1Baseline"
  operating_system = "WINDOWS"

  approval_rule {
    approve_until_date = var.ssm_patching.bods1_baseline_approve_until_date
    compliance_level   = "CRITICAL"

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["SecurityUpdates", "CriticalUpdates", "UpdateRollups", "ServicePacks", "Updates"]
    }

    patch_filter {
      key    = "PRODUCT"
      values = ["*"]
    }

    patch_filter {
      key    = "MSRC_SEVERITY"
      values = ["*"]
    }
  }

  tags = local.tags
}

resource "aws_ssm_patch_group" "bods1" {
  baseline_id = aws_ssm_patch_baseline.bods1.id
  patch_group = "${var.env_name}bods1"
}
