variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name_prefix))
    error_message = "name_prefix ne doit contenir que des minuscules, chiffres et tirets."
  }
}

variable "vpc_cidr" {
  description = "Bloc CIDR IPv4 du VPC."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr doit etre un bloc CIDR IPv4 valide (ex : 10.20.0.0/16)."
  }
}

variable "azs" {
  description = "Les deux zones de disponibilite utilisees, dans l'ordre (la premiere porte le suffixe a, la seconde b)."
  type        = list(string)

  validation {
    condition     = length(var.azs) == 2
    error_message = "azs doit contenir exactement 2 zones de disponibilite."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR des deux sous-reseaux publics (ALB, NAT Gateway), un par AZ."
  type        = list(string)
  default     = ["10.20.1.0/24", "10.20.2.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == 2 && alltrue([for c in var.public_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "public_subnet_cidrs doit contenir exactement 2 blocs CIDR IPv4 valides."
  }
}

variable "private_app_subnet_cidrs" {
  description = "CIDR des deux sous-reseaux prives applicatifs (instances EC2), un par AZ."
  type        = list(string)
  default     = ["10.20.11.0/24", "10.20.12.0/24"]

  validation {
    condition     = length(var.private_app_subnet_cidrs) == 2 && alltrue([for c in var.private_app_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "private_app_subnet_cidrs doit contenir exactement 2 blocs CIDR IPv4 valides."
  }
}

variable "private_db_subnet_cidrs" {
  description = "CIDR des deux sous-reseaux prives de base de donnees (RDS), un par AZ."
  type        = list(string)
  default     = ["10.20.21.0/24", "10.20.22.0/24"]

  validation {
    condition     = length(var.private_db_subnet_cidrs) == 2 && alltrue([for c in var.private_db_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "private_db_subnet_cidrs doit contenir exactement 2 blocs CIDR IPv4 valides."
  }
}

variable "enable_nat_gateway" {
  description = "Cree une NAT Gateway unique (et son EIP) pour l'acces sortant des sous-reseaux applicatifs. Cout indicatif : environ 1,1 USD par jour hors trafic. A false, les instances applicatives n'ont aucun acces Internet sortant."
  type        = bool
  default     = true
}
