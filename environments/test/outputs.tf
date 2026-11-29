output "alb_url" {
  description = "URL de la demonstration : page nginx servie par les instances via l'ALB."
  value       = "http://${module.load_balancer.alb_dns_name}"
}

output "vpc_id" {
  description = "Identifiant du VPC de l'environnement."
  value       = module.network.vpc_id
}

output "asg_name" {
  description = "Nom de l'Auto Scaling Group des instances applicatives."
  value       = module.compute.asg_name
}

output "db_endpoint" {
  description = "Nom d'hote de la base RDS, joignable uniquement depuis le SG applicatif. Afficher avec : terraform output -raw db_endpoint."
  value       = module.database.db_endpoint
  sensitive   = true
}

output "assets_bucket" {
  description = "Nom du bucket S3 applicatif (distinct du bucket d'etat Terraform), null si enable_assets_bucket = false."
  value       = var.enable_assets_bucket ? module.storage[0].bucket_id : null
}
