# Environnement prod

> **Cet environnement n'est pas deploye, volontairement.**
> Son absence sur AWS n'est pas un travail inacheve : c'est une decision liee aux limites
> de l'environnement pedagogique.

## Pourquoi prod n'est pas deploye

Le projet tourne sur un compte AWS Academy Learner Lab dont le credit est limite. prod est
dimensionne comme une vraie production (instances `t3.small`, jusqu'a 4 instances, base
RDS Multi-AZ) : le deployer consommerait le credit necessaire aux environnements dev et
test, sur lesquels portent les tests obligatoires (deploiement, test de panne, destroy).

prod n'est donc jamais applique. Il est neanmoins complet et verifie : `terraform init`
et `terraform validate` passent, avec le meme code que dev et test.

## A quoi sert prod

1. **Demontrer la gestion multi-environnements.** `main.tf`, `variables.tf` et
   `outputs.tf` sont strictement identiques dans `dev`, `test` et `prod`, et les modules
   sont communs. Seuls changent la cle d'etat (`backend.tf`) et les valeurs de variables
   (`terraform.tfvars.example`) : c'est la preuve que le dimensionnement differe par
   environnement sans dupliquer de code.
2. **Demontrer la validation manuelle du pipeline.** Le pipeline CI/CD exige une
   approbation manuelle avant toute action sur prod.

## Ce qui differe de dev et test

| Parametre                 | dev        | test       | prod        | Raison en prod |
|---------------------------|------------|------------|-------------|----------------|
| Cle d'etat                | `dev/...`  | `test/...` | `prod/...`  | Etats separes. |
| `instance_type`           | `t3.micro` | `t3.micro` | `t3.small`  | Plus de capacite par instance. |
| `min_size` / `max_size`   | 2 / 2      | 2 / 3      | 2 / 4       | Marge d'autoscaling. |
| `alb_deletion_protection` | `false`    | `false`    | `true`      | Empeche la suppression accidentelle de l'ALB. |
| `db_multi_az`             | `false`    | `false`    | `true`      | Base de secours synchrone dans une seconde AZ. **Double le cout de la base.** |
| `db_skip_final_snapshot`  | `true`     | `true`     | `false`     | Snapshot final `cloud5-prod-db-final` conserve a la suppression. |
| `assets_force_destroy`    | `true`     | `true`     | `false`     | Un `destroy` ne peut pas vider le bucket applicatif. |

Consequence assumee : en prod, `terraform destroy` est volontairement bloque par la
protection de l'ALB et par le bucket non vide. C'est le comportement attendu d'une
production.
