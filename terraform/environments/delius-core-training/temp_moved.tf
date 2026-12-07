moved {
  from = module.environment_training.module.ldap_ecs.module.ecs_service
  to   = module.environment_training.module.ldap_ecs.module.ecs_service[0]
}

moved {
  from = module.environment_training.module.pwm.module.ecs_service
  to   = module.environment_training.module.pwm.module.ecs_service[0]
}