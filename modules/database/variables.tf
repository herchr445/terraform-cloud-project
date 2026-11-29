variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.name_prefix))
    error_message = "name_prefix doit commencer par une lettre et ne contenir que des minuscules, chiffres et tirets (contrainte des identifiants RDS)."
  }
}

variable "db_subnet_ids" {
  description = "Sous-reseaux prives de base de donnees, un par AZ (sortie db_subnet_ids du module network)."
  type        = list(string)

  validation {
    condition     = length(var.db_subnet_ids) >= 2
    error_message = "db_subnet_ids doit contenir au moins 2 sous-reseaux : un DB subnet group RDS exige deux zones de disponibilite."
  }
}

variable "security_group_id" {
  description = "Security Group de la base (sortie db_security_group_id du module security)."
  type        = string

  validation {
    condition     = can(regex("^sg-[0-9a-f]+$", var.security_group_id))
    error_message = "security_group_id doit etre un identifiant de Security Group (sg-xxxxxxxx)."
  }
}

variable "db_instance_class" {
  description = "Classe d'instance RDS (limitee par le Learner Lab)."
  type        = string

  validation {
    condition     = contains(["db.t3.micro"], var.db_instance_class)
    error_message = "db_instance_class doit valoir db.t3.micro dans le Learner Lab."
  }
}

variable "db_username" {
  description = "Nom de l'utilisateur maitre. Son mot de passe est genere et stocke par AWS Secrets Manager (manage_master_user_password) : aucune variable de mot de passe."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,15}$", var.db_username)) && lower(var.db_username) != "rdsadmin"
    error_message = "db_username doit commencer par une lettre, contenir au plus 16 caracteres alphanumeriques ou underscores, et ne pas etre rdsadmin (compte reserve par RDS)."
  }
}

variable "db_name" {
  description = "Nom de la base creee au demarrage de l'instance."
  type        = string
  default     = "appdb"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,63}$", var.db_name))
    error_message = "db_name doit commencer par une lettre et contenir au plus 64 caracteres alphanumeriques ou underscores."
  }
}

variable "allocated_storage" {
  description = "Stockage alloue en Go (gp3 : 20 Go minimum)."
  type        = number
  default     = 20

  validation {
    condition     = var.allocated_storage >= 20 && var.allocated_storage <= 100 && floor(var.allocated_storage) == var.allocated_storage
    error_message = "allocated_storage doit etre un entier entre 20 (minimum gp3) et 100 Go."
  }
}

variable "multi_az" {
  description = "Deploie une instance de secours synchrone dans une seconde AZ."
  type        = bool
  # Laisser false en dev (cout double) ; passer a true en prod pour la haute disponibilite.
  default = false
}

variable "skip_final_snapshot" {
  description = "Supprime l'instance sans snapshot final."
  type        = bool
  # true : permet le terraform destroy exige par les tests obligatoires, sans laisser de
  # snapshot orphelin a nettoyer. A false, un snapshot <name_prefix>-db-final est cree.
  default = true
}
