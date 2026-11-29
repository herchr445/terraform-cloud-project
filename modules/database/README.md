# Module database

Cree la base de donnees de l'application : une instance RDS MySQL 8.0 privee, chiffree,
dont le mot de passe maitre est genere et stocke par AWS Secrets Manager.

- `aws_db_subnet_group` : regroupe les sous-reseaux prives db (au moins 2 AZ).
- `aws_db_instance` : MySQL 8.0, stockage gp3 chiffre, non accessible publiquement,
  protegee par le SG db du module security.

## Entrees

| Nom                   | Type           | Defaut         | Description |
|-----------------------|----------------|----------------|-------------|
| `name_prefix`         | `string`       | aucun (requis) | Prefixe `<projet>-<environnement>`, commence par une lettre. |
| `db_subnet_ids`       | `list(string)` | aucun (requis) | Sous-reseaux prives db, **au moins 2**. |
| `security_group_id`   | `string`       | aucun (requis) | SG de la base (sortie `db_security_group_id` du module security). |
| `db_instance_class`   | `string`       | aucun (requis) | `db.t3.micro` (Learner Lab). |
| `db_username`         | `string`       | aucun (requis) | Utilisateur maitre, 16 caracteres max, different de `rdsadmin` (reserve par RDS). |
| `db_name`             | `string`       | `"appdb"`      | Nom de la base creee au demarrage. |
| `allocated_storage`   | `number`       | `20`           | Stockage en Go, entre 20 (minimum gp3) et 100. |
| `multi_az`            | `bool`         | `false`        | Instance de secours dans une seconde AZ. `false` en dev (cout), `true` en prod. |
| `skip_final_snapshot` | `bool`         | `true`         | Pas de snapshot final, pour permettre le `terraform destroy` des tests obligatoires. |

Il n'existe **aucune** variable de mot de passe.

## Sorties

| Nom             | Description |
|-----------------|-------------|
| `db_endpoint`   | Nom d'hote de la base (sans port). Joignable uniquement depuis le SG applicatif. |
| `db_port`       | Port d'ecoute (3306). |
| `db_name`       | Nom de la base. |
| `db_secret_arn` | ARN du secret Secrets Manager contenant les identifiants maitres. |

Aucune sortie n'expose de mot de passe.

## Exemple d'appel

```hcl
module "database" {
  source = "../../modules/database"

  name_prefix       = "${var.project_name}-${var.environment}"
  db_subnet_ids     = module.network.db_subnet_ids
  security_group_id = module.security.db_security_group_id
  db_instance_class = var.db_instance_class
  db_username       = var.db_username
  multi_az          = var.environment == "prod"
}
```

## Securite

**Aucune exposition publique (`publicly_accessible = false`).** L'instance ne recoit pas
d'adresse IP publique et son nom DNS ne resout que vers une IP privee. C'est la premiere de
trois barrieres independantes.

**Subnet group prive.** Le DB subnet group ne contient que les sous-reseaux `db-a` et
`db-b`, dont la table de routage n'a **aucune route sortante** (module network) : ni
Internet Gateway ni NAT. Meme mal configuree, la base n'aurait aucun chemin vers Internet.

**Filtrage par Security Group.** Le SG db n'accepte que le port 3306, et uniquement depuis
le SG applicatif (module security). Aucune source CIDR n'est autorisee.

**Chiffrement au repos (`storage_encrypted = true`).** Les donnees, les sauvegardes
automatiques, les snapshots et les journaux sont chiffres par KMS (cle geree `aws/rds`).
Le chiffrement fonctionne sur RDS dans le Learner Lab, contrairement au volume EBS racine
des instances (voir le module compute).

**Mot de passe gere par Secrets Manager (`manage_master_user_password = true`).** AWS
genere le mot de passe maitre et le stocke dans un secret Secrets Manager chiffre. Il
n'apparait nulle part dans le depot : ni dans le code, ni dans une variable, ni dans un
fichier `.tfvars`, ni dans l'etat Terraform. C'est la reponse a l'exigence « aucun mot de
passe ne doit apparaitre dans Git ». Le module n'expose que l'ARN du secret, qui n'est pas
lui-meme sensible : lire son contenu exige une autorisation IAM explicite.

*Plan de repli* (non implemente, Secrets Manager etant accessible dans le Learner Lab) : si
RDS ne pouvait pas creer son secret, on genererait le mot de passe avec `random_password`
et on le stockerait dans un `aws_secretsmanager_secret` ; il resterait hors de Git mais
figurerait dans l'etat Terraform (chiffre dans S3), solution conforme mais moins propre.

## Choix d'exploitation

- **`skip_final_snapshot = true`** par defaut : le `terraform destroy` exige par les tests
  obligatoires aboutit sans laisser de snapshot a nettoyer. A `false`, un snapshot
  `<name_prefix>-db-final` est cree (le module renseigne alors `final_snapshot_identifier`,
  sans lequel le destroy echouerait).
- **`backup_retention_period = 1`** : sauvegardes automatiques conservees un jour, le
  minimum qui active la restauration a un instant donne.
- **`apply_immediately = true`** : les modifications sont appliquees tout de suite et non a
  la prochaine fenetre de maintenance, pour que le resultat d'un `apply` soit observable
  pendant la session de lab.
- **`deletion_protection = false`** : explicite, pour la meme raison que
  `skip_final_snapshot`.

## Tests

Les tests de [tests/database.tftest.hcl](tests/database.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis.

```sh
terraform -chdir=modules/database init -backend=false
terraform -chdir=modules/database test
```
