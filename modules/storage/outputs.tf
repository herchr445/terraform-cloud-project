output "bucket_id" {
  description = "Nom du bucket applicatif (<name_prefix>-assets-<account_id>)."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN du bucket applicatif."
  value       = aws_s3_bucket.this.arn
}

output "bucket_domain_name" {
  description = "Nom de domaine du bucket (acces authentifie uniquement : l'acces public est bloque)."
  value       = aws_s3_bucket.this.bucket_domain_name
}
