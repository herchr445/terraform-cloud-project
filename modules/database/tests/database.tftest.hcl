# Tests du module database. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/database init -backend=false
#   terraform -chdir=modules/database test
#
# command = apply est sans risque : le provider est simule.

mock_provider "aws" {
  # Valeurs calculees par AWS, fournies au mock pour que les sorties soient evaluables.
  mock_resource "aws_db_instance" {
    defaults = {
      address = "cloud5-dev-db.abcdefghijkl.us-east-1.rds.amazonaws.com"
      port    = 3306
      master_user_secret = [{
        secret_arn    = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds!db-0123-AbCdEf"
        secret_status = "active"
        kms_key_id    = "arn:aws:kms:us-east-1:111111111111:key/0123"
      }]
    }
  }
}

variables {
  name_prefix       = "cloud5-dev"
  db_subnet_ids     = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb"]
  security_group_id = "sg-0123456789abcdef0"
  db_instance_class = "db.t3.micro"
  db_username       = "appadmin"
}

run "securite_de_la_base" {
  command = apply

  assert {
    condition     = aws_db_instance.this.publicly_accessible == false
    error_message = "La base ne doit jamais etre accessible publiquement."
  }

  assert {
    condition     = aws_db_instance.this.storage_encrypted == true
    error_message = "Le stockage RDS doit etre chiffre."
  }

  assert {
    condition     = aws_db_instance.this.manage_master_user_password == true && aws_db_instance.this.password == null
    error_message = "Le mot de passe doit etre gere par Secrets Manager, jamais fourni dans le code."
  }

  assert {
    condition     = toset(aws_db_instance.this.vpc_security_group_ids) == toset([var.security_group_id])
    error_message = "La base doit porter uniquement le SG db fourni."
  }

  assert {
    condition = (
      aws_db_instance.this.db_subnet_group_name == aws_db_subnet_group.this.name &&
      toset(aws_db_subnet_group.this.subnet_ids) == toset(var.db_subnet_ids)
    )
    error_message = "La base doit etre dans le subnet group construit sur les sous-reseaux db."
  }
}

run "configuration_moteur" {
  command = apply

  assert {
    condition = (
      aws_db_instance.this.engine == "mysql" &&
      aws_db_instance.this.engine_version == "8.0" &&
      aws_db_instance.this.storage_type == "gp3" &&
      aws_db_instance.this.allocated_storage == 20
    )
    error_message = "Attendu : MySQL 8.0, gp3, 20 Go."
  }

  assert {
    condition = (
      aws_db_instance.this.multi_az == false &&
      aws_db_instance.this.backup_retention_period == 1 &&
      aws_db_instance.this.apply_immediately == true &&
      aws_db_instance.this.db_name == "appdb" &&
      aws_db_instance.this.identifier == "cloud5-dev-db"
    )
    error_message = "Multi-AZ, retention, apply_immediately, nom de base ou identifiant incorrect."
  }
}

run "destroy_possible_par_defaut" {
  command = apply

  assert {
    condition = (
      aws_db_instance.this.skip_final_snapshot == true &&
      aws_db_instance.this.final_snapshot_identifier == null &&
      aws_db_instance.this.deletion_protection == false
    )
    error_message = "Le destroy doit aboutir sans snapshot final ni protection par defaut."
  }
}

run "snapshot_final_nomme_si_demande" {
  command = plan

  variables {
    skip_final_snapshot = false
  }

  assert {
    condition     = aws_db_instance.this.final_snapshot_identifier == "cloud5-dev-db-final"
    error_message = "Sans skip_final_snapshot, un identifiant de snapshot final est obligatoire."
  }
}

run "sorties_sans_secret" {
  command = apply

  assert {
    condition     = output.db_secret_arn == "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds!db-0123-AbCdEf"
    error_message = "db_secret_arn doit exposer l'ARN du secret gere par RDS."
  }

  assert {
    condition     = output.db_endpoint == "cloud5-dev-db.abcdefghijkl.us-east-1.rds.amazonaws.com" && output.db_port == 3306
    error_message = "db_endpoint doit etre le nom d'hote et db_port le port."
  }
}

run "multi_az_prod" {
  command = plan

  variables {
    multi_az = true
  }

  assert {
    condition     = aws_db_instance.this.multi_az == true
    error_message = "multi_az = true doit activer le deploiement Multi-AZ."
  }
}

run "un_seul_sous_reseau_rejete" {
  command = plan

  variables {
    db_subnet_ids = ["subnet-0aaaaaaaaaaaaaaaa"]
  }

  expect_failures = [var.db_subnet_ids]
}

run "utilisateur_reserve_rejete" {
  command = plan

  variables {
    db_username = "rdsadmin"
  }

  expect_failures = [var.db_username]
}
