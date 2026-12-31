locals {
  cloudtrail_retention_days = local.is-production ? 400 : 30

  s3_bucket_keys = [
    "incoming",
    "processing",
    "clean",
    "quarantine",
    "investigation",
  ]

  s3_delivery_name_environment = {
    development   = "dev"
    test          = "test"
    preproduction = "preprod"
    production    = "prod"
  }[local.environment]

  s3_object_access_principals = {
    processing = [
      module.lambda_stage.lambda_role_arn,
      module.iam_role_guardduty_s3.arn,
      module.lambda_file_scan_result_recorded_adapter.lambda_role_arn,
      module.lambda_route.lambda_role_arn,
    ]
    quarantine    = [module.lambda_route.lambda_role_arn]
    investigation = [module.lambda_route.lambda_role_arn]
    clean = concat(
      [
        module.lambda_route.lambda_role_arn,
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/ihft-${local.s3_delivery_name_environment}-push-to-s3-*",
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/ihft-${local.s3_delivery_name_environment}-hosted-mover-*",
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.application_name}-pull-from-presigned-url",
      ],
      [
        for entry in values(module.file_dispatch_configuration.entries) :
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.environment}-push-to-sftp-${entry.name_suffix}"
        if try(entry.action.name, null) == "push-to-sftp"
      ],
    )
  }

  s3_eventbridge_enabled = {
    incoming      = true
    processing    = true
    clean         = true
    quarantine    = true
    investigation = true
  }

  s3_bucket_lifecycle_defaults = {
    development = {
      default = [
        {
          id     = "expire-objects-after-1-day"
          status = "Enabled"
          filter = {}
          expiration = {
            days = 1
          }
          abort_incomplete_multipart_upload_days = 1
          noncurrent_version_expiration = {
            noncurrent_days = 1
          }
        },
      ]
    }
    test = {
      default = [
        {
          id     = "expire-objects-after-1-day"
          status = "Enabled"
          filter = {}
          expiration = {
            days = 1
          }
          abort_incomplete_multipart_upload_days = 1
          noncurrent_version_expiration = {
            noncurrent_days = 1
          }
        },
      ]
    }

    preproduction = {
      default = []
    }

    production = {
      default = [
        {
          id     = "expire-objects-after-1-day"
          status = "Enabled"
          filter = {}
          expiration = {
            days = 1
          }
          abort_incomplete_multipart_upload_days = 1
          noncurrent_version_expiration = {
            days = 1
          }
        },
      ]
    }
  }

  s3_bucket_lifecycle_per_prefix = {
    development = {
      default = local.s3_bucket_lifecycle_defaults.development.default
      buckets = {}
    }

    test = {
      default = local.s3_bucket_lifecycle_defaults.test.default
      buckets = {}
    }

    preproduction = {
      default = local.s3_bucket_lifecycle_defaults.preproduction.default
      buckets = {}
    }

    production = {
      default = local.s3_bucket_lifecycle_defaults.production.default
      buckets = {
        quarantine = [
          {
            id     = "expire-objects-after-7-days"
            status = "Enabled"
            filter = {}
            expiration = {
              days = 7
            }
            noncurrent_version_expiration = {
              days = 7
            }
          },
          {
            id                                     = "abort-incomplete-multipart-uploads-after-1-day"
            status                                 = "Enabled"
            filter                                 = {}
            abort_incomplete_multipart_upload_days = 1
          },
        ]
        investigation = [
          {
            id     = "expire-objects-after-7-days"
            status = "Enabled"
            filter = {
            }
            expiration = {
              days = 7
            }
            noncurrent_version_expiration = {
              days = 7
            }
          },
          {
            id                                     = "abort-incomplete-multipart-uploads-after-1-day"
            status                                 = "Enabled"
            filter                                 = {}
            abort_incomplete_multipart_upload_days = 1
          },
        ]
      }
    }
  }

  s3_lifecycle_rules = {
    for key in local.s3_bucket_keys : key =>
    try(
      local.s3_bucket_lifecycle_per_prefix[local.environment].buckets[key],
      local.s3_bucket_lifecycle_per_prefix[local.environment].default,
    )
  }

  s3_bucket_configuration = {
    for key in local.s3_bucket_keys : key => {
      bucket          = "${local.application_name}-${local.environment}-${key}"
      eventbridge     = local.s3_eventbridge_enabled[key]
      lifecycle_rules = local.s3_lifecycle_rules[key]
    }
  }
}
