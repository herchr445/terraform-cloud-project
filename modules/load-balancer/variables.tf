variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    # 24 caracteres max : le nom du target group "<prefix>-tg-xxxx" doit tenir dans les 32 caracteres AWS.
    condition     = can(regex("^[a-z0-9-]{1,24}$", var.name_prefix))
    error_message = "name_prefix doit contenir 1 a 24 caracteres parmi minuscules, chiffres et tirets."
  }
}

variable "vpc_id" {
  description = "Identifiant du VPC du target group (sortie vpc_id du module network)."
  type        = string

  validation {
    condition     = can(regex("^vpc-[0-9a-f]+$", var.vpc_id))
    error_message = "vpc_id doit etre un identifiant de VPC (vpc-xxxxxxxx)."
  }
}

variable "public_subnet_ids" {
  description = "Sous-reseaux publics de l'ALB, un par AZ (sortie public_subnet_ids du module network)."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "public_subnet_ids doit contenir au moins 2 sous-reseaux : le cahier des charges exige deux zones de disponibilite."
  }
}

variable "security_group_id" {
  description = "Security Group de l'ALB (sortie alb_security_group_id du module security)."
  type        = string

  validation {
    condition     = can(regex("^sg-[0-9a-f]+$", var.security_group_id))
    error_message = "security_group_id doit etre un identifiant de Security Group (sg-xxxxxxxx)."
  }
}

variable "health_check_path" {
  description = "Chemin HTTP interroge par le health check du target group."
  type        = string
  default     = "/"

  validation {
    condition     = startswith(var.health_check_path, "/")
    error_message = "health_check_path doit commencer par /."
  }
}

variable "deregistration_delay_seconds" {
  description = "Delai de drainage (secondes) avant de detacher une cible retiree du target group. 30 s suffisent pour une page nginx statique sans session ; le defaut AWS est 300 s."
  type        = number
  default     = 30

  validation {
    condition     = var.deregistration_delay_seconds >= 0 && var.deregistration_delay_seconds <= 3600 && floor(var.deregistration_delay_seconds) == var.deregistration_delay_seconds
    error_message = "deregistration_delay_seconds doit etre un entier entre 0 et 3600."
  }
}

variable "deletion_protection" {
  description = "Active la protection contre la suppression de l'ALB."
  type        = bool
  # Laisser false : la protection bloquerait le terraform destroy exige par les tests
  # du cahier des charges (cycle complet apply -> verification -> destroy).
  default = false
}
