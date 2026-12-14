locals {
  environment_configurations = {
    test = {
      /* Route53 */
      route53_zone = "test.data-platform.service.justice.gov.uk"

      /* Airflow UI access (ALB ingress) - name => CIDR */
      airflow_allowed_ingress_cidrs = {
        "prisma_corporate" = "128.77.75.64/26"
        "office_102PF"     = "213.121.161.112/28"
        "office_10SC"      = "51.149.2.0/24"
      }


      /* MWAA */
      airflow_version                 = "3.3.1"
      airflow_environment_class       = "mw1.large"
      airflow_webserver_instance_name = "Test"
      airflow_max_workers             = 10
      airflow_min_workers             = 2
      airflow_schedulers              = 2
      airflow_celery_worker_autoscale = "7,1"
      airflow_dagbag_import_timeout   = 60

      # >>> TEMPORARY (Airflow 3 DAG bundle test): START
      /* Extra Airflow config options, merged into the MWAA environment.
         Keeps the existing "dags-folder" local bundle and adds an S3 bundle. */
      airflow_extra_configuration_options = {
        "dag_processor.dag_bundle_config_list" = jsonencode([
          {
            name      = "dags-folder"
            classpath = "airflow.dag_processing.bundles.local.LocalDagBundle"
            kwargs = {
              path = "/usr/local/airflow/dags"
            }
          },
          {
            name      = "bundle-test"
            classpath = "airflow.providers.amazon.aws.bundles.s3.S3DagBundle"
            kwargs = {
              aws_conn_id      = "aws_default"
              bucket_name      = "mojdp-test-mwaa"
              prefix           = "bundle-test/"
              refresh_interval = 60
            }
          }
        ])
      }
      # <<< TEMPORARY (Airflow 3 DAG bundle test): END
    }
  }
}
