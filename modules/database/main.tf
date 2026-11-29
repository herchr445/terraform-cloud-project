# ---------------------------------------------------------------------------
# DB subnet group : uniquement les sous-reseaux prives db (aucune route sortante)
# ---------------------------------------------------------------------------

resource "aws_db_subnet_group" "this" {
  name        = "${var.name_prefix}-db-subnet-group"
  description = "Sous-reseaux prives de la base ${var.name_prefix}"
  subnet_ids  = var.db_subnet_ids

  tags = {
    Name = "${var.name_prefix}-db-subnet-group"
  }
}

# ---------------------------------------------------------------------------
# Instance RDS MySQL
# ---------------------------------------------------------------------------

resource "aws_db_instance" "this" {
  identifier = "${var.name_prefix}-db"

  engine         = "mysql"
  engine_version = "8.0" # version majeure : AWS retient la mineure par defaut
  instance_class = var.db_instance_class

  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  # Chiffrement au repos (cle geree aws/rds). Il fonctionne sur RDS dans le Learner Lab,
  # contrairement au volume EBS racine des instances (Client.InternalError).
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  # Mot de passe genere et stocke par AWS dans Secrets Manager : aucun mot de passe dans
  # le code, dans les variables, dans Git ni dans l'etat Terraform. Les applications le
  # lisent dans le secret (sortie db_secret_arn).
  manage_master_user_password = true

  # Base JAMAIS exposee : pas d'IP publique, sous-reseaux sans route sortante, SG
  # n'acceptant que le SG applicatif.
  publicly_accessible    = false
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]

  multi_az                = var.multi_az
  backup_retention_period = 1
  copy_tags_to_snapshot   = true
  deletion_protection     = false

  skip_final_snapshot = var.skip_final_snapshot
  # Obligatoire quand skip_final_snapshot = false, sinon le destroy echoue.
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.name_prefix}-db-final"

  apply_immediately = true

  tags = {
    Name = "${var.name_prefix}-db"
  }
}
