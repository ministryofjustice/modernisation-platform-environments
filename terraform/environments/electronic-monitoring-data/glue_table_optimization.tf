locals {
  tables_to_optimize_flat = {
    "acquisitive_crime-caseload" = {
      database_name  = "acquisitive_crime${local.db_suffix}"
      table_name     = "caseload"
    }
    "acquisitive_crime-daily_caseload_count" = {
      database_name  = "acquisitive_crime${local.db_suffix}"
      table_name     = "daily_caseload_count"
    }
    "acquisitive_crime-device_activations" = {
      database_name  = "acquisitive_crime${local.db_suffix}"
      table_name     = "device_activations"
    }
    "acquisitive_crime-position" = {
      database_name  = "acquisitive_crime${local.db_suffix}"
      table_name     = "position"
    }
    "allied_mdss-_dlt_loads" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "_dlt_loads"
    }
    "allied_mdss-_dlt_pipeline_state" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "_dlt_pipeline_state"
    }
    "allied_mdss-_dlt_version" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "_dlt_version"
    }
    "allied_mdss-curfew__rule" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "curfew__rule"
    }
    "allied_mdss-curfew__zone" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "curfew__zone"
    }
    "allied_mdss-curfew" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "curfew"
    }
    "allied_mdss-device_activation" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "device_activation"
    }
    "allied_mdss-device" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "device"
    }
    "allied_mdss-event" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "event"
    }
    "allied_mdss-person" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "person"
    }
    "allied_mdss-position" = {
      database_name  = "allied_mdss${local.db_suffix}"
      table_name     = "position"
    }
    "analysis-breaches" = {
      database_name  = "analysis${local.db_suffix}"
      table_name     = "breaches"
    }
    "analysis-caseload" = {
      database_name  = "analysis${local.db_suffix}"
      table_name     = "caseload"
    }
    "analysis-daily_caseload" = {
      database_name  = "analysis${local.db_suffix}"
      table_name     = "daily_caseload"
    }
    "analysis-installs" = {
      database_name  = "analysis${local.db_suffix}"
      table_name     = "installs"
    }
    "analysis-not_monitored" = {
      database_name  = "analysis${local.db_suffix}"
      table_name     = "not_monitored"
    }
    "check-fms_missing_referenced_rows_summary" = {
      database_name  = "check${local.db_suffix}"
      table_name     = "fms_missing_referenced_rows_summary"
    }
    "check-unique_device_wearer_id" = {
      database_name  = "check${local.db_suffix}"
      table_name     = "unique_device_wearer_id"
    }
    "data_insights-caseload" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "caseload"
    }
    "data_insights-curfew_atv" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "curfew_atv"
    }
    "data_insights-daily_caseload_count" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "daily_caseload_count"
    }
    "data_insights-device_activations" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "device_activations"
    }
    "data_insights-device_wearer_violations" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "device_wearer_violations"
    }
    "data_insights-events" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "events"
    }
    "data_insights-exclusions_and_inclusions" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "exclusions_and_inclusions"
    }
    "data_insights-position" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "position"
    }
    "data_insights-probation_caseload__dbt_tmp" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "probation_caseload__dbt_tmp"
    }
    "data_insights-probation_caseload" = {
      database_name  = "data_insights${local.db_suffix}"
      table_name     = "probation_caseload"
    }
    "datamart-atv_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "atv_fct"
    }
    "datamart-breaches_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "breaches_fct"
    }
    "datamart-date_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "date_dim"
    }
    "datamart-device_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "device_dim"
    }
    "datamart-device_wearer_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "device_wearer_dim"
    }
    "datamart-fmo_visit_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "fmo_visit_fct"
    }
    "datamart-last_check_in_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "last_check_in_fct"
    }
    "datamart-order_details_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "order_details_dim"
    }
    "datamart-order_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "order_dim"
    }
    "datamart-order_events_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "order_events_fct"
    }
    "datamart-subjects_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "subjects_dim"
    }
    "datamart-time_dim" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "time_dim"
    }
    "datamart-violation_event_fct" = {
      database_name  = "datamart${local.db_suffix}"
      table_name     = "violation_event_fct"
    }
    "derived-atv" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "atv"
    }
    "derived-breaches" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "breaches"
    }
    "derived-caseload" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "caseload"
    }
    "derived-cpr_person_sample__dbt_tmp" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "cpr_person_sample__dbt_tmp"
    }
    "derived-cpr_person_sample" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "cpr_person_sample"
    }
    "derived-daily_caseload_count" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "daily_caseload_count"
    }
    "derived-daily_caseload" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "daily_caseload"
    }
    "derived-installs" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "installs"
    }
    "derived-not_monitored" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "not_monitored"
    }
    "derived-visits" = {
      database_name  = "derived${local.db_suffix}"
      table_name     = "visits"
    }
    "gdpr_analysis-am_subjects_gdpr_expired" = {
      database_name  = "gdpr_analysis${local.db_suffix}"
      table_name     = "am_subjects_gdpr_expired"
    }
    "gdpr_analysis-core_subjects_gdpr_expired" = {
      database_name  = "gdpr_analysis${local.db_suffix}"
      table_name     = "core_subjects_gdpr_expired"
    }
    "intermediate_fms-asset_returns_tracker" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "asset_returns_tracker"
    }
    "intermediate_fms-cemo_case_id_lookup" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "cemo_case_id_lookup"
    }
    "intermediate_fms-cemo_order_curfews_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "cemo_order_curfews_current"
    }
    "intermediate_fms-dd_asset_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_asset_current"
    }
    "intermediate_fms-dd_breach_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_breach_current"
    }
    "intermediate_fms-dd_device_wearer_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_device_wearer_current"
    }
    "intermediate_fms-dd_fmo_visit_details_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_fmo_visit_details_current"
    }
    "intermediate_fms-dd_order_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_order_current"
    }
    "intermediate_fms-dd_violation_event_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_violation_event_current"
    }
    "intermediate_fms-dd_work_order_fmo_visit_details_current" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "dd_work_order_fmo_visit_details_current"
    }
    "intermediate_fms-indications_of_noncompliance" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "indications_of_noncompliance"
    }
    "intermediate_fms-indications_of_violations" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "indications_of_violations"
    }
    "intermediate_fms-int_asset_allocation_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_asset_allocation_spine_incr"
    }
    "intermediate_fms-int_consumer_device_wearer_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_consumer_device_wearer_spine_incr"
    }
    "intermediate_fms-int_consumer_parent_guardian_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_consumer_parent_guardian_spine_incr"
    }
    "intermediate_fms-int_device_allocation_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_allocation_incr"
    }
    "intermediate_fms-int_device_allocation_mdss_spine_incr__dbt_tmp" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_allocation_mdss_spine_incr__dbt_tmp"
    }
    "intermediate_fms-int_device_allocation_mdss_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_allocation_mdss_spine_incr"
    }
    "intermediate_fms-int_device_allocation_spine_incr__dbt_tmp" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_allocation_spine_incr__dbt_tmp"
    }
    "intermediate_fms-int_device_allocation_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_allocation_spine_incr"
    }
    "intermediate_fms-int_device_ci_allocation_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_ci_allocation_spine_incr"
    }
    "intermediate_fms-int_device_wearer_alternative_locations" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_wearer_alternative_locations"
    }
    "intermediate_fms-int_device_wearer_incr__row_tests" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_wearer_incr__row_tests"
    }
    "intermediate_fms-int_device_wearer_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_wearer_incr"
    }
    "intermediate_fms-int_device_wearer_profile_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_wearer_profile_spine_incr"
    }
    "intermediate_fms-int_device_wearer_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_device_wearer_spine_incr"
    }
    "intermediate_fms-int_dq_validity_adult_or_child_date_of_birth_order_details__row_tests" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_dq_validity_adult_or_child_date_of_birth_order_details__row_tests"
    }
    "intermediate_fms-int_orders_device_wearer_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_device_wearer_spine_incr"
    }
    "intermediate_fms-int_orders_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_incr"
    }
    "intermediate_fms-int_orders_mdss_person_spine_incr__dbt_tmp" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_mdss_person_spine_incr__dbt_tmp"
    }
    "intermediate_fms-int_orders_mdss_person_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_mdss_person_spine_incr"
    }
    "intermediate_fms-int_orders_spine_incr__dbt_tmp" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_spine_incr__dbt_tmp"
    }
    "intermediate_fms-int_orders_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_orders_spine_incr"
    }
    "intermediate_fms-int_primary_cmn_location" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_primary_cmn_location"
    }
    "intermediate_fms-int_unified_assets" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "int_unified_assets"
    }
    "intermediate_fms-orders_device_wearer_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders_device_wearer_spine_incr"
    }
    "intermediate_fms-orders_device_wearer_spine" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders_device_wearer_spine"
    }
    "intermediate_fms-orders_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders_incr"
    }
    "intermediate_fms-orders_spine_incr" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders_spine_incr"
    }
    "intermediate_fms-orders_spine" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders_spine"
    }
    "intermediate_fms-orders" = {
      database_name  = "intermediate_fms${local.db_suffix}"
      table_name     = "orders"
    }
    "intermediate_mdss-int_curfews" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_curfews"
    }
    "intermediate_mdss-int_device_activations_spine_incr" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_device_activations_spine_incr"
    }
    "intermediate_mdss-int_device_activations" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_device_activations"
    }
    "intermediate_mdss-int_person_latest_event_report" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_latest_event_report"
    }
    "intermediate_mdss-int_person_latest_position_report" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_latest_position_report"
    }
    "intermediate_mdss-int_person_reports_in_event" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_reports_in_event"
    }
    "intermediate_mdss-int_person_reports_in_position" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_reports_in_position"
    }
    "intermediate_mdss-int_person_status_from_event" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_status_from_event"
    }
    "intermediate_mdss-int_person_status_from_position" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_status_from_position"
    }
    "intermediate_mdss-int_person_status_history_from_event" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_status_history_from_event"
    }
    "intermediate_mdss-int_person_status_history_from_position" = {
      database_name  = "intermediate_mdss${local.db_suffix}"
      table_name     = "int_person_status_history_from_position"
    }
    "metrics-total_individuals_with_an_em_order_by_cohort" = {
      database_name  = "metrics${local.db_suffix}"
      table_name     = "total_individuals_with_an_em_order_by_cohort"
    }
    "metrics-total_individuals_with_an_em_order_by_tag_type" = {
      database_name  = "metrics${local.db_suffix}"
      table_name     = "total_individuals_with_an_em_order_by_tag_type"
    }
    "metrics-total_individuals_with_an_em_order" = {
      database_name  = "metrics${local.db_suffix}"
      table_name     = "total_individuals_with_an_em_order"
    }
    "person_record-cpr__cids" = {
      database_name  = "person_record${local.db_suffix}"
      table_name     = "cpr__cids"
    }
    "person_record-cpr__crns" = {
      database_name  = "person_record${local.db_suffix}"
      table_name     = "cpr__crns"
    }
    "person_record-cpr__defendant_ids" = {
      database_name  = "person_record${local.db_suffix}"
      table_name     = "cpr__defendant_ids"
    }
    "person_record-cpr__prison_numbers" = {
      database_name  = "person_record${local.db_suffix}"
      table_name     = "cpr__prison_numbers"
    }
    "person_record-cpr" = {
      database_name  = "person_record${local.db_suffix}"
      table_name     = "cpr"
    }
    "serco_fms_deduped-alm_asset" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "alm_asset"
    }
    "serco_fms_deduped-alm_hardware" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "alm_hardware"
    }
    "serco_fms_deduped-alm_stockroom" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "alm_stockroom"
    }
    "serco_fms_deduped-alm_transfer_order" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "alm_transfer_order"
    }
    "serco_fms_deduped-asmt_assessment_instance_question" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "asmt_assessment_instance_question"
    }
    "serco_fms_deduped-asmt_assessment_instance" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "asmt_assessment_instance"
    }
    "serco_fms_deduped-asmt_metric_result" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "asmt_metric_result"
    }
    "serco_fms_deduped-asmt_metric" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "asmt_metric"
    }
    "serco_fms_deduped-cmdb_hardware_product_model" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "cmdb_hardware_product_model"
    }
    "serco_fms_deduped-cmn_location" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "cmn_location"
    }
    "serco_fms_deduped-cmn_schedule_span" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "cmn_schedule_span"
    }
    "serco_fms_deduped-cmn_schedule" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "cmn_schedule"
    }
    "serco_fms_deduped-csm_consumer" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "csm_consumer"
    }
    "serco_fms_deduped-customer_account" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "customer_account"
    }
    "serco_fms_deduped-customer_contact" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "customer_contact"
    }
    "serco_fms_deduped-interaction" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "interaction"
    }
    "serco_fms_deduped-sm_asset_usage" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "sm_asset_usage"
    }
    "serco_fms_deduped-sm_part_requirement" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "sm_part_requirement"
    }
    "serco_fms_deduped-sn_customerservice_task" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "sn_customerservice_task"
    }
    "serco_fms_deduped-sys_choice" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "sys_choice"
    }
    "serco_fms_deduped-sys_dictionary" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "sys_dictionary"
    }
    "serco_fms_deduped-wm_crew_member" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_crew_member"
    }
    "serco_fms_deduped-wm_crew_skill" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_crew_skill"
    }
    "serco_fms_deduped-wm_crew" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_crew"
    }
    "serco_fms_deduped-wm_order" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_order"
    }
    "serco_fms_deduped-wm_questionnaire" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_questionnaire"
    }
    "serco_fms_deduped-wm_task" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_task"
    }
    "serco_fms_deduped-wm_work_type" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "wm_work_type"
    }
    "serco_fms_deduped-x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_device_maintenance" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_device_maintenance"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_indication_fault" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_indication_fault"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_indication_noncompliance" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_indication_noncompliance"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_investigation_special" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_investigation_special"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_investigation_violation" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_investigation_violation"
    }
    "serco_fms_deduped-x_serg2_ems_csm_al_notification_alert" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_notification_alert"
    }
    "serco_fms_deduped-x_serg2_ems_csm_auto" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_auto"
    }
    "serco_fms_deduped-x_serg2_ems_csm_case" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_case"
    }
    "serco_fms_deduped-x_serg2_ems_csm_complaints" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_complaints"
    }
    "serco_fms_deduped-x_serg2_ems_csm_compliments" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_compliments"
    }
    "serco_fms_deduped-x_serg2_ems_csm_enforcement_action" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_enforcement_action"
    }
    "serco_fms_deduped-x_serg2_ems_csm_not_monitored" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_not_monitored"
    }
    "serco_fms_deduped-x_serg2_ems_csm_profile_device_wearer" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_profile_device_wearer"
    }
    "serco_fms_deduped-x_serg2_ems_csm_profile_sensitive" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_profile_sensitive"
    }
    "serco_fms_deduped-x_serg2_ems_csm_sr_info" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr_info"
    }
    "serco_fms_deduped-x_serg2_ems_csm_sr_mo_existing" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr_mo_existing"
    }
    "serco_fms_deduped-x_serg2_ems_csm_sr" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr"
    }
    "serco_fms_deduped-x_serg2_ems_csm_trials" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_trials"
    }
    "serco_fms_deduped-x_serg2_ems_mom_commited_offence" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_commited_offence"
    }
    "serco_fms_deduped-x_serg2_ems_mom_mo" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_mo"
    }
    "serco_fms_deduped-x_serg2_ems_mom_mr" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_mr"
    }
    "serco_fms_deduped-x_serg2_ems_mom_violation_mitigation" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_violation_mitigation"
    }
    "serco_fms_deduped-x_serg2_ems_mom_violation" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_violation"
    }
    "serco_fms_deduped-x_serg2_mdss_em_event_type" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_mdss_em_event_type"
    }
    "serco_fms_deduped-x_serg2_mdss_em_mdss_alert" = {
      database_name  = "serco_fms_deduped${local.db_suffix}"
      table_name     = "x_serg2_mdss_em_mdss_alert"
    }
    "serco_fms-_dlt_loads" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "_dlt_loads"
    }
    "serco_fms-_dlt_pipeline_state" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "_dlt_pipeline_state"
    }
    "serco_fms-_dlt_version" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "_dlt_version"
    }
    "serco_fms-alm_asset" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "alm_asset"
    }
    "serco_fms-alm_hardware" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "alm_hardware"
    }
    "serco_fms-alm_stockroom" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "alm_stockroom"
    }
    "serco_fms-alm_transfer_order" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "alm_transfer_order"
    }
    "serco_fms-asmt_assessment_instance_question" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "asmt_assessment_instance_question"
    }
    "serco_fms-asmt_assessment_instance" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "asmt_assessment_instance"
    }
    "serco_fms-asmt_metric_result" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "asmt_metric_result"
    }
    "serco_fms-asmt_metric" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "asmt_metric"
    }
    "serco_fms-cmdb_hardware_product_model" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "cmdb_hardware_product_model"
    }
    "serco_fms-cmn_location" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "cmn_location"
    }
    "serco_fms-cmn_schedule_span" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "cmn_schedule_span"
    }
    "serco_fms-cmn_schedule" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "cmn_schedule"
    }
    "serco_fms-cmn_skill_level" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "cmn_skill_level"
    }
    "serco_fms-csm_consumer" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "csm_consumer"
    }
    "serco_fms-customer_account" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "customer_account"
    }
    "serco_fms-customer_contact" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "customer_contact"
    }
    "serco_fms-fms_validation_failure_audit" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "fms_validation_failure_audit"
    }
    "serco_fms-fms_validation_reload_audit" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "fms_validation_reload_audit"
    }
    "serco_fms-interaction" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "interaction"
    }
    "serco_fms-m2m_kb_task" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "m2m_kb_task"
    }
    "serco_fms-problem" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "problem"
    }
    "serco_fms-sm_asset_usage" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sm_asset_usage"
    }
    "serco_fms-sm_part_requirement" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sm_part_requirement"
    }
    "serco_fms-sn_customerservice_task" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sn_customerservice_task"
    }
    "serco_fms-sys_choice" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sys_choice"
    }
    "serco_fms-sys_db_object" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sys_db_object"
    }
    "serco_fms-sys_dictionary" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "sys_dictionary"
    }
    "serco_fms-wm_crew_member" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_crew_member"
    }
    "serco_fms-wm_crew_skill" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_crew_skill"
    }
    "serco_fms-wm_crew" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_crew"
    }
    "serco_fms-wm_order" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_order"
    }
    "serco_fms-wm_questionnaire" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_questionnaire"
    }
    "serco_fms-wm_task" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_task"
    }
    "serco_fms-wm_work_type" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "wm_work_type"
    }
    "serco_fms-x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device"
    }
    "serco_fms-x_serg2_ems_csm_al_device_maintenance" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_device_maintenance"
    }
    "serco_fms-x_serg2_ems_csm_al_indication_fault" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_indication_fault"
    }
    "serco_fms-x_serg2_ems_csm_al_indication_noncompliance" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_indication_noncompliance"
    }
    "serco_fms-x_serg2_ems_csm_al_investigation_special" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_investigation_special"
    }
    "serco_fms-x_serg2_ems_csm_al_investigation_violation" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_investigation_violation"
    }
    "serco_fms-x_serg2_ems_csm_al_notification_alert" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_al_notification_alert"
    }
    "serco_fms-x_serg2_ems_csm_auto" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_auto"
    }
    "serco_fms-x_serg2_ems_csm_case" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_case"
    }
    "serco_fms-x_serg2_ems_csm_complaints" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_complaints"
    }
    "serco_fms-x_serg2_ems_csm_compliments" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_compliments"
    }
    "serco_fms-x_serg2_ems_csm_enforcement_action" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_enforcement_action"
    }
    "serco_fms-x_serg2_ems_csm_not_monitored" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_not_monitored"
    }
    "serco_fms-x_serg2_ems_csm_profile_device_wearer" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_profile_device_wearer"
    }
    "serco_fms-x_serg2_ems_csm_profile_sensitive" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_profile_sensitive"
    }
    "serco_fms-x_serg2_ems_csm_sr_info" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr_info"
    }
    "serco_fms-x_serg2_ems_csm_sr_mo_existing" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr_mo_existing"
    }
    "serco_fms-x_serg2_ems_csm_sr" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_sr"
    }
    "serco_fms-x_serg2_ems_csm_trials" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_csm_trials"
    }
    "serco_fms-x_serg2_ems_mom_commited_offence" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_commited_offence"
    }
    "serco_fms-x_serg2_ems_mom_mo" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_mo"
    }
    "serco_fms-x_serg2_ems_mom_mr" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_mr"
    }
    "serco_fms-x_serg2_ems_mom_violation_mitigation" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_violation_mitigation"
    }
    "serco_fms-x_serg2_ems_mom_violation" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_ems_mom_violation"
    }
    "serco_fms-x_serg2_mdss_em_event_type" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_mdss_em_event_type"
    }
    "serco_fms-x_serg2_mdss_em_mdss_alert" = {
      database_name  = "serco_fms${local.db_suffix}"
      table_name     = "x_serg2_mdss_em_mdss_alert"
    }
    "staged_fms-account_order_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "account_order_wap"
    }
    "staged_fms-application_access_request_ear_service_request_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "application_access_request_ear_service_request_wap"
    }
    "staged_fms-application_access_request_service_request_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "application_access_request_service_request_wap"
    }
    "staged_fms-asset_asset_location_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "asset_asset_location_wap"
    }
    "staged_fms-asset_usage_asset_usages_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "asset_usage_asset_usages_wap"
    }
    "staged_fms-base_unit_device_mdssx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "base_unit_device_mdssx_wap"
    }
    "staged_fms-commited_offence_order_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "commited_offence_order_wap"
    }
    "staged_fms-consumable_asset_location_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "consumable_asset_location_wap"
    }
    "staged_fms-contact_order_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "contact_order_wap"
    }
    "staged_fms-crew_crew_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "crew_crew_wap"
    }
    "staged_fms-crew_member_crew_member_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "crew_member_crew_member_wap"
    }
    "staged_fms-device_wearer_profile_device_wearer_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "device_wearer_profile_device_wearer_wap"
    }
    "staged_fms-hardware_asset_location_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "hardware_asset_location_wap"
    }
    "staged_fms-hardware_model_model_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "hardware_model_model_wap"
    }
    "staged_fms-incident_incident_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "incident_incident_wap"
    }
    "staged_fms-information_request_ear_service_request_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "information_request_ear_service_request_wap"
    }
    "staged_fms-information_request_service_request_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "information_request_service_request_wap"
    }
    "staged_fms-interaction_contact_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "interaction_contact_wap"
    }
    "staged_fms-location_asset_location_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "location_asset_location_wap"
    }
    "staged_fms-location_device_wearer_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "location_device_wearer_wap"
    }
    "staged_fms-location_work_order_fmo_visit_detailsx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "location_work_order_fmo_visit_detailsx_wap"
    }
    "staged_fms-location_work_order_task_fmo_visit_schedulingx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "location_work_order_task_fmo_visit_schedulingx_wap"
    }
    "staged_fms-mobile_phones_device_mdssx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "mobile_phones_device_mdssx_wap"
    }
    "staged_fms-non_fitted_biometric_device_device_mdssx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "non_fitted_biometric_device_device_mdssx_wap"
    }
    "staged_fms-part_requirement_part_requirement_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "part_requirement_part_requirement_wap"
    }
    "staged_fms-person_device_wearer_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "person_device_wearer_wap"
    }
    "staged_fms-schedule_entry_schedule_entry_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "schedule_entry_schedule_entry_wap"
    }
    "staged_fms-sensitive_information_profile_device_wearer_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "sensitive_information_profile_device_wearer_wap"
    }
    "staged_fms-stockroom_stockroom_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "stockroom_stockroom_wap"
    }
    "staged_fms-transfer_order_transfer_order_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "transfer_order_transfer_order_wap"
    }
    "staged_fms-work_order_task_part_requirement_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "work_order_task_part_requirement_wap"
    }
    "staged_fms-work_order_task_work_order_fmo_visit_detailsx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "work_order_task_work_order_fmo_visit_detailsx_wap"
    }
    "staged_fms-work_order_task_work_order_task_fmo_visit_schedulingx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "work_order_task_work_order_task_fmo_visit_schedulingx_wap"
    }
    "staged_fms-work_order_work_order_fmo_visit_detailsx_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "work_order_work_order_fmo_visit_detailsx_wap"
    }
    "staged_fms-work_type_work_type_wap" = {
      database_name  = "staged_fms${local.db_suffix}"
      table_name     = "work_type_work_type_wap"
    }
    "staged_mdss-curfew__rule_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "curfew__rule_deduped"
    }
    "staged_mdss-curfew__zone_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "curfew__zone_deduped"
    }
    "staged_mdss-curfew_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "curfew_deduped"
    }
    "staged_mdss-curfew_scd2" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "curfew_scd2"
    }
    "staged_mdss-device_activation_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "device_activation_deduped"
    }
    "staged_mdss-device_activation_scd2" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "device_activation_scd2"
    }
    "staged_mdss-device_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "device_deduped"
    }
    "staged_mdss-device_scd2" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "device_scd2"
    }
    "staged_mdss-event" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "event"
    }
    "staged_mdss-person_deduped" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "person_deduped"
    }
    "staged_mdss-person_scd2" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "person_scd2"
    }
    "staged_mdss-position" = {
      database_name  = "staged_mdss${local.db_suffix}"
      table_name     = "position"
    }
    "staging_fms-missing_referenced_rows_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "missing_referenced_rows_fms"
    }
    "staging_fms-stg_alm_asset_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_alm_asset_fms"
    }
    "staging_fms-stg_alm_hardware_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_alm_hardware_fms"
    }
    "staging_fms-stg_alm_stockroom_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_alm_stockroom_fms"
    }
    "staging_fms-stg_alm_transfer_order_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_alm_transfer_order_fms"
    }
    "staging_fms-stg_asmt_assessment_instance_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_asmt_assessment_instance_fms"
    }
    "staging_fms-stg_asmt_assessment_instance_question_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_asmt_assessment_instance_question_fms"
    }
    "staging_fms-stg_asmt_metric_result_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_asmt_metric_result_fms"
    }
    "staging_fms-stg_ast_contract_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_ast_contract_fms"
    }
    "staging_fms-stg_business_calendar_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_business_calendar_fms"
    }
    "staging_fms-stg_business_calendar_span_name_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_business_calendar_span_name_fms"
    }
    "staging_fms-stg_business_unit_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_business_unit_fms"
    }
    "staging_fms-stg_change_request_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_change_request_fms"
    }
    "staging_fms-stg_cmdb_ci_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_ci_fms"
    }
    "staging_fms-stg_cmdb_ci_service_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_ci_service_fms"
    }
    "staging_fms-stg_cmdb_depreciation_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_depreciation_fms"
    }
    "staging_fms-stg_cmdb_hardware_product_model_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_hardware_product_model_fms"
    }
    "staging_fms-stg_cmdb_m2m_model_component_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_m2m_model_component_fms"
    }
    "staging_fms-stg_cmdb_model_category_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_model_category_fms"
    }
    "staging_fms-stg_cmdb_model_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmdb_model_fms"
    }
    "staging_fms-stg_cmn_building_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_building_fms"
    }
    "staging_fms-stg_cmn_cost_center_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_cost_center_fms"
    }
    "staging_fms-stg_cmn_department_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_department_fms"
    }
    "staging_fms-stg_cmn_location_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_location_fms__row_tests"
    }
    "staging_fms-stg_cmn_location_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_location_fms"
    }
    "staging_fms-stg_cmn_schedule_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_schedule_fms"
    }
    "staging_fms-stg_cmn_schedule_span_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_schedule_span_fms"
    }
    "staging_fms-stg_cmn_skill_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_cmn_skill_fms"
    }
    "staging_fms-stg_core_company_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_core_company_fms"
    }
    "staging_fms-stg_csm_consumer_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_csm_consumer_fms__row_tests"
    }
    "staging_fms-stg_csm_consumer_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_csm_consumer_fms"
    }
    "staging_fms-stg_csm_household_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_csm_household_fms"
    }
    "staging_fms-stg_customer_account_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_customer_account_fms__row_tests"
    }
    "staging_fms-stg_customer_account_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_customer_account_fms"
    }
    "staging_fms-stg_customer_contact_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_customer_contact_fms"
    }
    "staging_fms-stg_device_wearer_profile" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_device_wearer_profile"
    }
    "staging_fms-stg_hardware_asset_location" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_hardware_asset_location"
    }
    "staging_fms-stg_ldap_server_config_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_ldap_server_config_fms"
    }
    "staging_fms-stg_life_cycle_stage_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_life_cycle_stage_fms"
    }
    "staging_fms-stg_life_cycle_stage_status_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_life_cycle_stage_status_fms"
    }
    "staging_fms-stg_part_requirement" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_part_requirement"
    }
    "staging_fms-stg_problem_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_problem_fms"
    }
    "staging_fms-stg_sc_cat_item_delivery_plan_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sc_cat_item_delivery_plan_fms"
    }
    "staging_fms-stg_sc_cat_item_delivery_task_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sc_cat_item_delivery_task_fms"
    }
    "staging_fms-stg_sc_req_item_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sc_req_item_fms"
    }
    "staging_fms-stg_service_entitlement_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_service_entitlement_fms"
    }
    "staging_fms-stg_service_offering_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_service_offering_fms"
    }
    "staging_fms-stg_sm_asset_usage_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sm_asset_usage_fms"
    }
    "staging_fms-stg_sm_category_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sm_category_fms"
    }
    "staging_fms-stg_sm_part_requirement_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sm_part_requirement_fms"
    }
    "staging_fms-stg_sm_task_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sm_task_fms"
    }
    "staging_fms-stg_sn_app_cs_social_social_profile_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_app_cs_social_social_profile_fms"
    }
    "staging_fms-stg_sn_case_type_selection_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_case_type_selection_fms"
    }
    "staging_fms-stg_sn_csm_consumer_profile_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_csm_consumer_profile_fms"
    }
    "staging_fms-stg_sn_customerservice_case_report_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_customerservice_case_report_fms"
    }
    "staging_fms-stg_sn_customerservice_escalation_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_customerservice_escalation_fms"
    }
    "staging_fms-stg_sn_customerservice_task_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_customerservice_task_fms"
    }
    "staging_fms-stg_sn_install_base_item_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_install_base_item_fms"
    }
    "staging_fms-stg_sn_install_base_sold_product_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_install_base_sold_product_fms"
    }
    "staging_fms-stg_sn_task_grouping_rule_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_task_grouping_rule_fms"
    }
    "staging_fms-stg_sn_tp_territory_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sn_tp_territory_fms"
    }
    "staging_fms-stg_sys_choice_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_choice_fms"
    }
    "staging_fms-stg_sys_package_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_package_fms"
    }
    "staging_fms-stg_sys_perspective_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_perspective_fms"
    }
    "staging_fms-stg_sys_scope_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_scope_fms"
    }
    "staging_fms-stg_sys_ui_theme_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_ui_theme_fms"
    }
    "staging_fms-stg_sys_user_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_user_fms"
    }
    "staging_fms-stg_sys_user_group_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_sys_user_group_fms"
    }
    "staging_fms-stg_task_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_task_fms"
    }
    "staging_fms-stg_vendor_type_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_vendor_type_fms"
    }
    "staging_fms-stg_wf_activity_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wf_activity_fms"
    }
    "staging_fms-stg_wm_crew_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wm_crew_fms"
    }
    "staging_fms-stg_wm_crew_member_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wm_crew_member_fms"
    }
    "staging_fms-stg_wm_order_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wm_order_fms"
    }
    "staging_fms-stg_wm_task_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wm_task_fms"
    }
    "staging_fms-stg_wm_work_type_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_wm_work_type_fms"
    }
    "staging_fms-stg_work_order_fmo_visit_detailsx" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_work_order_fmo_visit_detailsx"
    }
    "staging_fms-stg_work_order_task_fmo_visit_schedulingx" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_work_order_task_fmo_visit_schedulingx"
    }
    "staging_fms-stg_work_type" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_work_type"
    }
    "staging_fms-stg_x_seem_cemo_device_wearer_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_seem_cemo_device_wearer_fms"
    }
    "staging_fms-stg_x_serg2_ems_am_u_cmdb_ci_mobile_phone_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_am_u_cmdb_ci_mobile_phone_fms"
    }
    "staging_fms-stg_x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_am_u_cmdb_ci_non_fitted_biometric_device_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_al_indication_noncompliance_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_al_indication_noncompliance_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_auto_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_auto_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_case_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_case_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_complaints_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_complaints_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_compliments_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_compliments_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_enforcement_action_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_enforcement_action_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_local_authority_code_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_local_authority_code_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_not_monitored_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_not_monitored_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_profile_device_wearer_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_profile_device_wearer_fms__row_tests"
    }
    "staging_fms-stg_x_serg2_ems_csm_profile_device_wearer_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_profile_device_wearer_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_profile_sensitive_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_profile_sensitive_fms__row_tests"
    }
    "staging_fms-stg_x_serg2_ems_csm_profile_sensitive_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_profile_sensitive_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_sr_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_sr_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_sr_info_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_sr_info_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_sr_mo_existing_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_sr_mo_existing_fms"
    }
    "staging_fms-stg_x_serg2_ems_csm_trials_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_csm_trials_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_commited_offence_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_commited_offence_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_mo_fms__row_tests" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_mo_fms__row_tests"
    }
    "staging_fms-stg_x_serg2_ems_mom_mo_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_mo_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_mr_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_mr_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_offence_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_offence_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_time_violation_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_time_violation_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_violation_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_violation_fms"
    }
    "staging_fms-stg_x_serg2_ems_mom_violation_mitigation_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_ems_mom_violation_mitigation_fms"
    }
    "staging_fms-stg_x_serg2_mdss_em_event_type_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_mdss_em_event_type_fms"
    }
    "staging_fms-stg_x_serg2_mdss_em_mdss_alert_fms" = {
      database_name  = "staging_fms${local.db_suffix}"
      table_name     = "stg_x_serg2_mdss_em_mdss_alert_fms"
    }
    "staging_mdss-stg_curfew_rule_type_flag_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_curfew_rule_type_flag_mdss"
    }
    "staging_mdss-stg_curfew_rule_type_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_curfew_rule_type_mdss"
    }
    "staging_mdss-stg_device_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_device_mdss"
    }
    "staging_mdss-stg_device_status_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_device_status_mdss"
    }
    "staging_mdss-stg_event_status_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_event_status_mdss"
    }
    "staging_mdss-stg_hdop_status_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_hdop_status_mdss"
    }
    "staging_mdss-stg_person_mdss__row_tests" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_person_mdss__row_tests"
    }
    "staging_mdss-stg_person_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_person_mdss"
    }
    "staging_mdss-stg_person_status_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_person_status_mdss"
    }
    "staging_mdss-stg_person_type_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_person_type_mdss"
    }
    "staging_mdss-stg_position_lbs_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_position_lbs_mdss"
    }
    "staging_mdss-stg_sim_card_status_mdss" = {
      database_name  = "staging_mdss${local.db_suffix}"
      table_name     = "stg_sim_card_status_mdss"
    }

    "validation-at_least_one_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "at_least_one_device_wearer_id"
    }
    "validation-at_least_one_valid_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "at_least_one_valid_id"
    }
    "validation-completeness_adult_or_child" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_adult_or_child"
    }
    "validation-completeness_child_or_adult" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_child_or_adult"
    }
    "validation-completeness_date_of_birth" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_date_of_birth"
    }
    "validation-completeness_delius_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_delius_id"
    }
    "validation-completeness_device_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_device_type"
    }
    "validation-completeness_new_order_received_date_time" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_new_order_received_date_time"
    }
    "validation-completeness_notifying_organisation_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_notifying_organisation_type"
    }
    "validation-completeness_order_start_date_time" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_order_start_date_time"
    }
    "validation-completeness_order_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_order_type"
    }
    "validation-completeness_primary_address_postcode" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_primary_address_postcode"
    }
    "validation-completeness_responsible_organisation_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_responsible_organisation_type"
    }
    "validation-completeness_unique_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "completeness_unique_device_wearer_id"
    }
    "validation-consistency_unique_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "consistency_unique_device_wearer_id"
    }
    "validation-daily_caseload_delius_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "daily_caseload_delius_id"
    }
    "validation-delius_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "delius_id"
    }
    "validation-fms_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "fms_device_wearer_id"
    }
    "validation-mdss_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "mdss_device_wearer_id"
    }
    "validation-nomis_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "nomis_id"
    }
    "validation-order_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "order_type"
    }
    "validation-primary_address_postcode" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "primary_address_postcode"
    }
    "validation-uniqueness_delius_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "uniqueness_delius_id"
    }
    "validation-uniqueness_unique_device_wearer_id_simpler" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "uniqueness_unique_device_wearer_id_simpler"
    }
    "validation-uniqueness_unique_device_wearer_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "uniqueness_unique_device_wearer_id"
    }
    "validation-valid_date_of_birth" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "valid_date_of_birth"
    }
    "validation-validity_adult_or_child" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_adult_or_child"
    }
    "validation-validity_child_or_adult" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_child_or_adult"
    }
    "validation-validity_date_of_birth" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_date_of_birth"
    }
    "validation-validity_delius_id" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_delius_id"
    }
    "validation-validity_device_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_device_type"
    }
    "validation-validity_new_order_received_date_time" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_new_order_received_date_time"
    }
    "validation-validity_notifying_organisation_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_notifying_organisation_type"
    }
    "validation-validity_order_start_date_time" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_order_start_date_time"
    }
    "validation-validity_order_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_order_type"
    }
    "validation-validity_primary_address_postcode" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_primary_address_postcode"
    }
    "validation-validity_responsible_organisation_type" = {
      database_name  = "validation${local.db_suffix}"
      table_name     = "validity_responsible_organisation_type"
    }
  }
}

data "aws_iam_policy_document" "glue_table_optimiser_assume_role_policy" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "glue_table_optimiser" {
  name               = "glue-table-optimizer-role"
  assume_role_policy = data.aws_iam_policy_document.glue_table_optimiser_assume_role_policy.json
}

data "aws_iam_policy_document" "glue_table_optimiser_policy" {
  statement {
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess"
    ]
    resources = ["*"]
  }
  statement {
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
    ]
    resources = ["*"]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:UpdateTable",
      "glue:GetTable",
      "glue:CreateTableOptimizer",
      "glue:GetTableOptimizer",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:catalog"
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]
    resources = [
      "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws-glue/iceberg-compaction/logs:*",
      "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws-glue/iceberg-retention/logs:*",
      "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws-glue/iceberg-orphan-file-deletion/logs:*"
    ]
  }
}

resource "aws_iam_policy" "glue_table_optimiser_policy" {
  name   = "glue-table-optimiser-policy"
  policy = data.aws_iam_policy_document.glue_table_optimiser_policy.json
}

resource "aws_iam_role_policy_attachment" "glue_table_optimiser_policy_attachment" {
  role       = aws_iam_role.glue_table_optimiser.name
  policy_arn = aws_iam_policy.glue_table_optimiser_policy.arn
}

resource "aws_lakeformation_permissions" "glue_table_optimizer_permissions" {
  principal   = aws_iam_role.glue_table_optimiser.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

resource "aws_lakeformation_permissions" "glue_table_optimizer_table_permissions" {
  for_each    = setunion(local.live_feed_dbs_to_grant, local.dbt_dbs_to_grant)
  principal   = aws_iam_role.glue_table_optimiser.arn
  permissions = ["ALTER", "DESCRIBE", "INSERT", "DELETE"]

  table {
    database_name = each.key
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "glue_table_optimizer_database_permissions" {
  for_each    = setunion(local.live_feed_dbs_to_grant, local.dbt_dbs_to_grant)
  principal   = aws_iam_role.glue_table_optimiser.arn
  permissions = ["DESCRIBE"]

  database {
    name = each.key
  }
}
