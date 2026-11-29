variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name_prefix))
    error_message = "name_prefix ne doit contenir que des minuscules, chiffres et tirets."
  }
}

variable "vpc_id" {
  description = "Identifiant du VPC dans lequel creer les Security Groups (sortie vpc_id du module network)."
  type        = string

  validation {
    condition     = can(regex("^vpc-[0-9a-f]+$", var.vpc_id))
    error_message = "vpc_id doit etre un identifiant de VPC (vpc-xxxxxxxx)."
  }
}

variable "allowed_http_cidrs" {
  description = "Blocs CIDR IPv4 autorises a joindre l'ALB en HTTP (80) et HTTPS (443)."
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    # cidrnetmask n'accepte que l'IPv4, coherent avec l'attribut cidr_ipv4 des regles.
    condition     = length(var.allowed_http_cidrs) > 0 && alltrue([for c in var.allowed_http_cidrs : can(cidrnetmask(c))])
    error_message = "allowed_http_cidrs doit contenir au moins un bloc CIDR IPv4 valide."
  }
}

variable "db_port" {
  description = "Port TCP d'ecoute de la base de donnees (3306 pour MySQL/MariaDB)."
  type        = number
  default     = 3306

  validation {
    condition     = var.db_port >= 1 && var.db_port <= 65535 && floor(var.db_port) == var.db_port
    error_message = "db_port doit etre un entier entre 1 et 65535."
  }
}
