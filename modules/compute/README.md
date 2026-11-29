# Module compute

Cree la couche applicative : des instances Amazon Linux 2023 servant une page nginx,
gerees par un Auto Scaling Group reparti sur les sous-reseaux prives applicatifs et
rattache au target group de l'ALB.

- `data "aws_ami"` : derniere Amazon Linux 2023 x86_64 publiee par Amazon
  (`al2023-ami-2023.*-x86_64`).
- `aws_launch_template` : AMI, type d'instance, SG app, profil `LabInstanceProfile`,
  volume racine gp3 de 8 Go, IMDSv2 obligatoire, user_data d'installation de nginx.
- `aws_autoscaling_group` : instances dans les sous-reseaux app, health check `ELB`,
  instance refresh progressif (`Rolling`, 50 % d'instances saines minimum).
- `aws_autoscaling_policy` : suivi de cible sur le CPU moyen de l'ASG (60 %).

## Page web des instances

Le user_data ([user_data.sh.tftpl](user_data.sh.tftpl)) installe nginx avec `dnf`
(Amazon Linux 2023 n'utilise plus `yum`) et ecrit une page « Terraform Cloud Project »
affichant l'environnement, le hostname, l'instance-id et la zone de disponibilite.
L'instance-id est lu via IMDSv2 : jeton obtenu par `PUT` sur
`http://169.254.169.254/latest/api/token`, puis presente a chaque lecture.

Chaque instance colore la page d'une teinte derivee de son instance-id : en rafraichissant
`http://<alb_dns_name>/`, on observe la repartition des requetes entre les instances.

## Entrees

| Nom                     | Type           | Defaut         | Description |
|-------------------------|----------------|----------------|-------------|
| `name_prefix`           | `string`       | aucun (requis) | Prefixe `<projet>-<environnement>`. |
| `instance_type`         | `string`       | aucun (requis) | `t2.micro`, `t3.micro` ou `t3.small`. |
| `min_size`              | `number`       | aucun (requis) | Minimum d'instances, entier >= 2. |
| `max_size`              | `number`       | aucun (requis) | Maximum d'instances, >= `min_size`. |
| `desired_capacity`      | `number`       | `null`         | `null` : l'ASG se cale sur `min_size` et la politique de scaling ajuste. Sinon entre `min_size` et `max_size`. |
| `app_subnet_ids`        | `list(string)` | aucun (requis) | Sous-reseaux prives applicatifs, au moins 2. |
| `security_group_id`     | `string`       | aucun (requis) | SG des instances (sortie `app_security_group_id` du module security). |
| `target_group_arn`      | `string`       | aucun (requis) | ARN du target group (sortie `target_group_arn` du module load-balancer). |
| `instance_profile_name` | `string`       | aucun (requis) | Profil d'instance (sortie `instance_profile_name` du module security). |
| `environment`           | `string`       | aucun (requis) | `dev`, `test` ou `prod`, affiche sur la page web. |
| `encrypt_root_volume`   | `bool`         | `false`        | Chiffrement du volume racine. Voir la section dediee. |

## Sorties

| Nom                  | Description |
|----------------------|-------------|
| `asg_name`           | Nom de l'Auto Scaling Group. |
| `launch_template_id` | Id du launch template. |
| `ami_id`             | AMI Amazon Linux 2023 retenue. |

## Exemple d'appel

```hcl
module "compute" {
  source = "../../modules/compute"

  name_prefix           = "${var.project_name}-${var.environment}"
  environment           = var.environment
  instance_type         = var.instance_type
  min_size              = var.min_size
  max_size              = var.max_size
  app_subnet_ids        = module.network.app_subnet_ids
  security_group_id     = module.security.app_security_group_id
  instance_profile_name = module.security.instance_profile_name
  target_group_arn      = module.load_balancer.target_group_arn
}
```

## Pourquoi encrypt_root_volume vaut false par defaut

Dans le Learner Lab AWS Academy, le lancement d'une instance dont le volume EBS racine est
chiffre echoue avec `Client.InternalError` : l'instance passe de `pending` a `terminated`
sans demarrer. Cette restriction est propre a l'environnement pedagogique et a ses
restrictions de compte, pas a Terraform ni a la configuration du module. Le chiffrement du
volume racine est donc desactive par defaut, faute de quoi aucune instance ne demarrerait.

Ce choix est limite et compense :

- le volume racine ne contient que le systeme et une page statique, aucune donnee metier ;
- le chiffrement au repos reste actif la ou sont les donnees : base RDS, bucket S3, etat
  Terraform (backend S3 avec `encrypt = true`) ;
- la variable permet de reactiver le chiffrement (`encrypt_root_volume = true`) dans un
  compte AWS standard, ou il fonctionne sans autre modification.

## Choix techniques

- **IMDSv2 obligatoire** (`http_tokens = "required"`, `hop_limit = 1`) : les metadonnees,
  dont les identifiants temporaires du profil d'instance, ne sont lisibles qu'avec un jeton
  de session. Cela neutralise les attaques SSRF qui exploitent IMDSv1.
- **Version du launch template** : l'ASG reference `latest_version` et non la chaine
  `"$Latest"`. La chaine ne changeant jamais, Terraform ne detecterait aucune modification
  de l'ASG et l'instance refresh ne se declencherait pas ; avec le numero de version, toute
  modification du launch template remplace progressivement les instances.
- **Tag Name** : les instances s'appellent `<prefix>-app` (launch template), l'ASG
  `<prefix>-asg`, non propage. Si l'ASG propageait son Name, il ecraserait celui du launch
  template.
- **Tags obligatoires** : le `default_tags` du provider ne s'applique ni aux
  `tag_specifications` d'un launch template ni aux tags d'un ASG. Le module les relit via
  `data "aws_default_tags"` et les reporte sur les instances, leurs volumes et l'ASG.
- **Noms par prefixe** : le launch template et l'ASG sont en `create_before_destroy`, qui
  impose deux noms distincts pendant un remplacement. Ils utilisent `name_prefix`
  (`<prefix>-lt-`, `<prefix>-asg-`) : AWS ajoute un suffixe unique, le prefixe et le tag
  Name restent conformes a la convention de nommage.
- **`desired_capacity = null`** : Terraform ne reimpose pas la capacite a chaque `apply`,
  ce qui laisserait sinon la politique de scaling et Terraform se contredire.
- **Grace period de 180 s** : laisse au user_data le temps de mettre a jour le systeme et
  d'installer nginx avant que les health checks de l'ALB ne comptent. C'est un plafond, pas
  une attente : une instance saine plus tot est mise en service des que l'ALB la declare
  saine. Confirmee au premier `apply` de dev (2026-11-29) : les deux instances t3.micro sont
  passees healthy dans le target group environ 80 s apres leur lancement, sans
  remplacement. La marge de 180 s absorbe un `dnf update` plus long ; aucune raison de la
  reduire.

## AMI toujours a jour : instance refresh voulu

Le data source `aws_ami` retient la derniere Amazon Linux 2023 publiee (`most_recent`), et
l'ASG reference le numero de version du launch template. Si Amazon publie une nouvelle AMI
entre deux `apply`, le second cree une nouvelle version du launch template et declenche un
instance refresh `Rolling` : les instances sont remplacees progressivement, 50 % au moins
restant saines, **sans coupure de service**. C'est voulu :

- les instances embarquent toujours les derniers correctifs de securite de l'AMI ;
- figer l'AMI (`ignore_changes = [image_id]`) la laisserait vieillir indefiniment, ce qui
  serait le vrai risque en production ;
- dans ce projet, l'infrastructure est creee puis detruite a chaque session de lab : un
  `apply` espace de plusieurs semaines aboutit de toute facon a une creation complete.

## Tests

Les tests de [tests/compute.tftest.hcl](tests/compute.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis.

```sh
terraform -chdir=modules/compute init -backend=false
terraform -chdir=modules/compute test
```
