# Les maps for_each sont parcourues par ordre lexical des cles (x-a puis x-b),
# ce qui garantit un ordre stable des listes : AZ 1 puis AZ 2.

output "vpc_id" {
  description = "Identifiant du VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "Bloc CIDR du VPC."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "Identifiants des sous-reseaux publics (public-a, public-b)."
  value       = [for s in aws_subnet.public : s.id]
}

output "app_subnet_ids" {
  description = "Identifiants des sous-reseaux prives applicatifs (app-a, app-b)."
  value       = [for s in aws_subnet.app : s.id]
}

output "db_subnet_ids" {
  description = "Identifiants des sous-reseaux prives de base de donnees (db-a, db-b)."
  value       = [for s in aws_subnet.db : s.id]
}

output "nat_gateway_enabled" {
  description = "Indique si la NAT Gateway a ete creee."
  value       = length(aws_nat_gateway.this) > 0
}
