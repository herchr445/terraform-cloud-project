output "alb_security_group_id" {
  description = "Identifiant du Security Group de l'ALB."
  value       = aws_security_group.alb.id
}

output "app_security_group_id" {
  description = "Identifiant du Security Group des instances applicatives."
  value       = aws_security_group.app.id
}

output "db_security_group_id" {
  description = "Identifiant du Security Group de la base de donnees."
  value       = aws_security_group.db.id
}

output "instance_profile_name" {
  description = "Nom du profil d'instance IAM existant a attacher aux instances (LabInstanceProfile)."
  value       = data.aws_iam_instance_profile.lab.name
}
