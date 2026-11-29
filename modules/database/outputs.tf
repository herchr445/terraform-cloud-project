# Aucune sortie n'expose de mot de passe : il n'existe que dans Secrets Manager.

output "db_endpoint" {
  description = "Nom d'hote de la base (sans le port, voir db_port). Joignable uniquement depuis le Security Group applicatif : aucune IP publique, sous-reseaux prives sans route sortante."
  value       = aws_db_instance.this.address
}

output "db_port" {
  description = "Port d'ecoute de la base (3306 pour MySQL)."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Nom de la base applicative."
  value       = aws_db_instance.this.db_name
}

output "db_secret_arn" {
  description = "ARN du secret Secrets Manager contenant les identifiants maitres (genere par AWS). L'ARN n'est pas un secret : la lecture du contenu exige une autorisation IAM."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}
