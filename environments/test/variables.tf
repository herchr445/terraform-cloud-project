variable "aws_region" {
  description = "Region AWS de deploiement."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "aws_region doit valoir us-east-1 ou us-west-2."
  }
}

variable "project_name" {
  description = "Nom court du projet, utilise comme prefixe de nommage <projet>-<environnement>-<ressource>."
  type        = string
  default     = "cloud5"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,12}$", var.project_name))
    error_message = "project_name doit contenir 3 a 12 caracteres parmi minuscules, chiffres et tirets."
  }
}

variable "environment" {
  description = "Nom de l'environnement deploye."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment doit valoir dev, test ou prod."
  }
}

variable "owner" {
  description = "Responsable de l'infrastructure, reporte dans le tag Owner."
  type        = string

  validation {
    condition     = length(trimspace(var.owner)) > 0
    error_message = "owner ne doit pas etre vide."
  }
}

variable "vpc_cidr" {
  description = "Bloc CIDR IPv4 du VPC."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr doit etre un bloc CIDR IPv4 valide (ex : 10.20.0.0/16)."
  }
}

variable "instance_type" {
  description = "Type d'instance EC2 des serveurs applicatifs (limite par le Learner Lab)."
  type        = string
  default     = "t3.micro"

  validation {
    condition     = contains(["t2.micro", "t3.micro", "t3.small"], var.instance_type)
    error_message = "instance_type doit valoir t2.micro, t3.micro ou t3.small."
  }
}

variable "min_size" {
  description = "Nombre minimal d'instances dans l'Auto Scaling Group (haute disponibilite sur 2 AZ)."
  type        = number
  default     = 2

  validation {
    condition     = var.min_size >= 2
    error_message = "min_size doit etre superieur ou egal a 2."
  }
}

variable "max_size" {
  description = "Nombre maximal d'instances dans l'Auto Scaling Group."
  type        = number
  default     = 4

  validation {
    condition     = var.max_size >= var.min_size
    error_message = "max_size doit etre superieur ou egal a min_size."
  }
}

variable "db_instance_class" {
  description = "Classe d'instance RDS (limitee par le Learner Lab)."
  type        = string
  default     = "db.t3.micro"

  validation {
    condition     = contains(["db.t3.micro"], var.db_instance_class)
    error_message = "db_instance_class doit valoir db.t3.micro dans le Learner Lab."
  }
}

variable "db_username" {
  description = "Nom de l'utilisateur maitre RDS. Le mot de passe est gere par AWS Secrets Manager (manage_master_user_password)."
  type        = string
  default     = "appadmin"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,15}$", var.db_username))
    error_message = "db_username doit commencer par une lettre et contenir au plus 16 caracteres alphanumeriques ou underscores."
  }
}

variable "enable_nat_gateway" {
  description = "Cree une NAT Gateway pour l'acces sortant des sous-reseaux prives."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Dimensionnement par environnement. Les defauts conviennent a dev et test (destruction
# rapide, cout minimal) ; prod les surcharge dans son terraform.tfvars.example.
# ---------------------------------------------------------------------------

variable "alb_deletion_protection" {
  description = "Protege l'ALB contre la suppression (true en prod ; bloque terraform destroy)."
  type        = bool
  default     = false
}

variable "db_multi_az" {
  description = "Deploie la base RDS en Multi-AZ (instance de secours synchrone, cout de la base double)."
  type        = bool
  default     = false
}

variable "db_skip_final_snapshot" {
  description = "Supprime la base sans snapshot final (true en dev/test pour le destroy des tests, false en prod)."
  type        = bool
  default     = true
}

variable "enable_assets_bucket" {
  description = "Instancie le module storage (bucket applicatif). Sans valeur par defaut : chaque environnement fait un choix explicite. false sur le Learner Lab, dont une SCP bloque la lecture du bucket par le provider (s3:GetBucketObjectLockConfiguration)."
  type        = bool
}

variable "assets_force_destroy" {
  description = "Autorise terraform destroy a vider et supprimer le bucket applicatif (false en prod pour proteger les donnees)."
  type        = bool
  default     = true
}
