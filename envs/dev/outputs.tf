output "vpc_id" {
  description = "VPC de l'environnement"
  value       = module.vpc.vpc_id
}

output "alb_dns_name" {
  description = "Adresse a tester : curl http://<alb_dns_name>/"
  value       = module.web.alb_dns_name
}

output "test_erreur" {
  value = var.variable_inexistante
}
