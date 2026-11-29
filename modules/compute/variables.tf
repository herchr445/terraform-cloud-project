variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name_prefix))
    error_message = "name_prefix ne doit contenir que des minuscules, chiffres et tirets."
  }
}

variable "instance_type" {
  description = "Type d'instance EC2 des serveurs applicatifs (limite par le Learner Lab)."
  type        = string

  validation {
    condition     = contains(["t2.micro", "t3.micro", "t3.small"], var.instance_type)
    error_message = "instance_type doit valoir t2.micro, t3.micro ou t3.small."
  }
}

variable "min_size" {
  description = "Nombre minimal d'instances de l'Auto Scaling Group (au moins 2 pour la haute disponibilite sur 2 AZ)."
  type        = number

  validation {
    condition     = var.min_size >= 2 && floor(var.min_size) == var.min_size
    error_message = "min_size doit etre un entier superieur ou egal a 2."
  }
}

variable "max_size" {
  description = "Nombre maximal d'instances de l'Auto Scaling Group."
  type        = number

  validation {
    condition     = var.max_size >= var.min_size && floor(var.max_size) == var.max_size
    error_message = "max_size doit etre un entier superieur ou egal a min_size."
  }
}

variable "desired_capacity" {
  description = "Capacite souhaitee initiale. null (defaut) : l'ASG se cale sur min_size puis la politique de scaling ajuste, sans que Terraform ne la reimpose a chaque apply."
  type        = number
  default     = null

  validation {
    condition     = var.desired_capacity == null ? true : (var.desired_capacity >= var.min_size && var.desired_capacity <= var.max_size)
    error_message = "desired_capacity doit etre null ou compris entre min_size et max_size."
  }
}

variable "app_subnet_ids" {
  description = "Sous-reseaux prives applicatifs de l'ASG, un par AZ (sortie app_subnet_ids du module network)."
  type        = list(string)

  validation {
    condition     = length(var.app_subnet_ids) >= 2
    error_message = "app_subnet_ids doit contenir au moins 2 sous-reseaux (deux zones de disponibilite)."
  }
}

variable "security_group_id" {
  description = "Security Group des instances applicatives (sortie app_security_group_id du module security)."
  type        = string

  validation {
    condition     = can(regex("^sg-[0-9a-f]+$", var.security_group_id))
    error_message = "security_group_id doit etre un identifiant de Security Group (sg-xxxxxxxx)."
  }
}

variable "target_group_arn" {
  description = "ARN du target group de l'ALB auquel l'ASG rattache ses instances (sortie target_group_arn du module load-balancer)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:elasticloadbalancing:", var.target_group_arn))
    error_message = "target_group_arn doit etre un ARN de target group Elastic Load Balancing."
  }
}

variable "instance_profile_name" {
  description = "Nom du profil d'instance IAM existant (sortie instance_profile_name du module security, LabInstanceProfile)."
  type        = string

  validation {
    condition     = length(trimspace(var.instance_profile_name)) > 0
    error_message = "instance_profile_name ne doit pas etre vide."
  }
}

variable "environment" {
  description = "Nom de l'environnement, affiche sur la page web des instances."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment doit valoir dev, test ou prod."
  }
}

variable "encrypt_root_volume" {
  description = "Chiffre le volume EBS racine. false par defaut : le Learner Lab renvoie Client.InternalError au lancement d'une instance dont le volume racine est chiffre (voir README)."
  type        = bool
  default     = false
}
