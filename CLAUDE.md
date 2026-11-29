# CLAUDE.md - Projet Terraform 5 : Infrastructure Cloud avec CI/CD

Parcours Cloud et Reseaux (EPI). Ce fichier sert de contexte permanent pour toute
intervention sur ce depot.

## Contexte AWS

- Compte AWS Academy Learner Lab 958052550307, region us-east-1 uniquement.
- Identifiants temporaires (access key + secret + session token) expirant a chaque session.
- INTERDIT : creer des roles ou policies IAM. Utiliser les ressources existantes LabRole
  (arn:aws:iam::958052550307:role/LabRole) et le profil d'instance LabInstanceProfile.
- Types d'instance autorises : t2.micro, t3.micro, t3.small. Classes RDS : db.t3.micro.
- Le chiffrement du volume EBS racine doit rester DESACTIVE : il provoque Client.InternalError
  au lancement des instances dans cet environnement.

## Outils

- Terraform 1.14.6, provider hashicorp/aws ~> 5.0, required_version >= 1.11.0.
- Backend S3 distant : bucket cloud5-shared-tfstate-958052550307, cle <env>/terraform.tfstate,
  encrypt = true, use_lockfile = true (pas de DynamoDB).
- Poste Windows, PowerShell 5.1.

## Conventions imposees par le cahier des charges

- Nommage : <projet>-<environnement>-<ressource>, projet = "cloud5".
- Tags obligatoires sur toute ressource : Project, Environment, Owner, ManagedBy.
  Ils sont poses via default_tags du provider, pas ressource par ressource.
- Variables en snake_case, typees, avec description et validation sur les valeurs critiques.
- Chaque module contient main.tf, variables.tf, outputs.tf, versions.tf et README.md.
- Utiliser for_each ou count quand cela ameliore la maintenabilite.
- Aucun secret en clair, nulle part. Aucun .tfvars reel commite.
- Un commit = une modification coherente, message en francais sans accents,
  prefixe conventionnel (feat, fix, docs, chore, test).

## Regles de travail

- Apres toute modification : terraform fmt -recursive, puis terraform validate dans
  l'environnement concerne.
- Ne jamais lancer terraform apply ou destroy sans demande explicite.
- Ne jamais afficher ni ecrire d'identifiants AWS.
- Repondre en francais.
