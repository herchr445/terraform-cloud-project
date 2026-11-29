variable "name_prefix" {
  description = "Prefixe de nommage des ressources, au format <projet>-<environnement> (ex : cloud5-dev)."
  type        = string

  validation {
    # 43 caracteres max : "<prefix>-assets-<12 chiffres>" doit tenir dans les 63 caracteres
    # d'un nom de bucket S3. Minuscules, chiffres et tirets, debut et fin alphanumeriques.
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,41}[a-z0-9]$", var.name_prefix))
    error_message = "name_prefix doit contenir 2 a 43 caracteres (minuscules, chiffres, tirets), commencer et finir par une lettre ou un chiffre."
  }
}

variable "environment" {
  description = "Nom de l'environnement. Doit correspondre au suffixe de name_prefix, pour qu'un bucket ne soit jamais nomme d'apres un autre environnement."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment doit valoir dev, test ou prod."
  }

  validation {
    condition     = endswith(var.name_prefix, "-${var.environment}")
    error_message = "name_prefix doit se terminer par -<environment> (ex : cloud5-dev pour dev)."
  }
}

variable "force_destroy" {
  description = "Autorise terraform destroy a supprimer le bucket meme s'il contient des objets (toutes versions comprises)."
  type        = bool
  # true : necessaire pour que terraform destroy vide le bucket pendant la demonstration.
  # A passer a false en production, pour qu'un destroy ne puisse pas effacer les donnees.
  default = true
}

variable "noncurrent_version_expiration_days" {
  description = "Nombre de jours apres lesquels une version non courante d'objet est supprimee."
  type        = number
  default     = 30

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1 && floor(var.noncurrent_version_expiration_days) == var.noncurrent_version_expiration_days
    error_message = "noncurrent_version_expiration_days doit etre un entier superieur ou egal a 1."
  }
}

variable "enable_lifecycle" {
  description = "Active les regles de cycle de vie (expiration des versions non courantes, abandon des uploads multipart incomplets)."
  type        = bool
  default     = true
}
