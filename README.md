# Projet Terraform 5 : infrastructure cloud avec CI/CD

Infrastructure web trois tiers, en haute disponibilite sur AWS, entierement decrite en
Terraform, deployable dans trois environnements (dev, test, prod) et pilotee par un pipeline
GitHub Actions avec validation manuelle. Projet du parcours Cloud et Reseaux (EPI), realise
sur un compte AWS Academy Learner Lab.

Sommaire :

1. [Description et architecture](#1-description-et-architecture)
2. [Prerequis](#2-prerequis)
3. [Authentification](#3-authentification)
4. [Deployer un environnement](#4-deployer-un-environnement)
5. [Modules](#5-modules)
6. [Variables et outputs](#6-variables-et-outputs)
7. [CI/CD](#7-cicd)
8. [Couts et limites connues](#8-couts-et-limites-connues)
9. [Depannage](#9-depannage)

## 1. Description et architecture

Un Application Load Balancer public repartit le trafic HTTP entre des instances nginx
(Amazon Linux 2023), gerees par un Auto Scaling Group sur deux zones de disponibilite. Ces
instances sont placees dans des sous-reseaux prives. Une base MySQL (RDS) est isolee dans un
troisieme niveau de sous-reseaux, sans aucune route sortante. Un bucket S3 chiffre stocke les
ressources de l'application.

```
Internet --> ALB (public, 2 AZ) --> EC2 nginx (prive app, ASG min 2) --> RDS MySQL (prive db)
                                          |
                                          +--> NAT Gateway --> Internet (mises a jour, SSM)
```

| Niveau | Sous-reseaux (AZ a / AZ b) | Contenu | Acces entrant |
|--------|----------------------------|---------|---------------|
| Public | 10.20.1.0/24, 10.20.2.0/24 | ALB, NAT Gateway | Internet, ports 80 et 443 |
| Prive app | 10.20.11.0/24, 10.20.12.0/24 | instances de l'ASG | port 80 depuis le SG de l'ALB |
| Prive db | 10.20.21.0/24, 10.20.22.0/24 | RDS MySQL 8.0 | port 3306 depuis le SG app |

Schema complet (Mermaid), flux et Security Groups : [docs/architecture.md](docs/architecture.md).
Mesures de securite et preuves : [docs/securite.md](docs/securite.md).

Organisation du depot :

```
environments/{dev,test,prod}/   assemblage des modules (main.tf identique dans les trois),
                                backend, variables, outputs, terraform.tfvars.example
modules/                        network, security, load-balancer, compute, database, storage
                                (chacun : main, variables, outputs, versions, README, tests/)
scripts/                        bootstrap des buckets, controles statiques du pipeline
.github/workflows/terraform.yml pipeline CI/CD
docs/                           architecture, securite, CI/CD, couts, tests, captures
```

Conventions :

- nommage `<projet>-<environnement>-<ressource>`, avec `cloud5` comme projet (par exemple
  `cloud5-dev-alb`) ;
- tags obligatoires `Project`, `Environment`, `Owner` et `ManagedBy`, poses une seule fois
  via `default_tags` du provider ;
- un etat Terraform distant par environnement.

**Ecart apparent au nommage : le target group.** Il s'appelle `cloud5-<env>-tg-xxxx`, avec un
suffixe de 4 caracteres. Il doit etre remplace sans coupure (`create_before_destroy`) quand
un de ses attributs immuables change, et AWS interdit que deux target groups portent le meme
nom en meme temps. Le suffixe rend donc le nouveau nom unique. Son tag `Name` reste
`cloud5-<env>-tg`, conforme a la convention. Detail :
[modules/load-balancer/README.md](modules/load-balancer/README.md#ecart-apparent-a-la-convention-de-nommage--suffixe-du-target-group).
Le launch template et l'ASG utilisent `name_prefix` pour la meme raison.

## 2. Prerequis

### Logiciels

| Outil | Version | Verification |
|-------|---------|--------------|
| Terraform | **1.14.6** (le code exige `>= 1.11.0` pour le verrouillage S3 natif) | `terraform version` |
| Provider AWS | `hashicorp/aws ~> 5.0` (5.100.0, fige par `.terraform.lock.hcl`) | installe par `terraform init` |
| AWS CLI | **v2** | `aws --version` |
| Git | toute version recente | `git --version` |
| PowerShell | 5.1 ou 7, pour les scripts `.ps1` (poste Windows) | `$PSVersionTable` |
| Bash | pour `scripts/*.sh` (Git Bash sous Windows, natif dans le pipeline) | `bash --version` |

### Cloud

- Un **compte AWS Academy Learner Lab** (credit de 50 USD), region **us-east-1** uniquement.
- Le profil d'instance existant **`LabInstanceProfile`** (role `LabRole`), fourni par le lab :
  la creation de roles IAM y est interdite.
- Types autorises par le lab : instances `t2.micro`, `t3.micro`, `t3.small` ; RDS
  `db.t3.micro`. Les validations des variables l'imposent.
- Pour la CI/CD : un depot GitHub avec Actions active (voir [section 7](#7-cicd)).

## 3. Authentification

Aucun identifiant n'est ecrit dans le depot, ni en clair ni chiffre. Terraform et l'AWS CLI
lisent les identifiants dans le fichier local `~/.aws/credentials`, hors du depot.

1. Dans le Learner Lab : **Start Lab**, attendre que le voyant passe au vert.
2. Ouvrir **AWS Details**, puis **AWS CLI : Show**. Le bloc affiche contient trois valeurs :
   `aws_access_key_id`, `aws_secret_access_key` et `aws_session_token`.
3. Coller ce bloc dans `~/.aws/credentials` (`%UserProfile%\.aws\credentials` sous Windows),
   sous le profil `[default]`.
4. Verifier :

   ```powershell
   aws sts get-caller-identity --query Account --output text
   ```

**Ces identifiants sont temporaires et expirent a la fin de chaque session de lab.** Il faut
recommencer ces etapes a chaque session, et mettre a jour les trois secrets GitHub du
pipeline ([docs/ci-cd.md](docs/ci-cd.md#rafraichissement-des-identifiants-a-chaque-session-de-lab)).
Un identifiant expire se manifeste par `ExpiredToken` ([section 9](#9-depannage)).

Ne jamais coller ces valeurs dans un fichier du depot, un commit, une issue ou un commentaire.

Scripts utiles ([scripts/](scripts/)), qui utilisent ces identifiants sans les afficher :

| Script | Role | Quand |
|--------|------|-------|
| [bootstrap-backend.ps1](scripts/bootstrap-backend.ps1) | cree le bucket d'etat Terraform (versioning, AES256, acces public bloque) | une fois par compte, avant tout `init` |
| [bootstrap-assets-bucket.ps1](scripts/bootstrap-assets-bucket.ps1) | applique au bucket applicatif les protections du module storage, hors Terraform | Learner Lab uniquement (voir [section 8](#8-couts-et-limites-connues)) |
| [check-no-iam.sh](scripts/check-no-iam.sh) | echoue si un module declare une ressource `aws_iam_*` | pipeline, ou a la main |
| [check-env-parity.sh](scripts/check-env-parity.sh) | echoue si `main.tf`, `variables.tf` ou `outputs.tf` divergent entre dev, test et prod | pipeline, ou a la main |

## 4. Deployer un environnement

### Une fois par compte : le backend

Le nom du bucket d'etat contient l'id du compte (`cloud5-shared-tfstate-958052550307`).
**Sur un autre compte**, remplacer cet id dans les trois `environments/*/backend.tf` et
passer le nouveau nom au script :

```powershell
.\scripts\bootstrap-backend.ps1                      # compte du projet
.\scripts\bootstrap-backend.ps1 -Bucket cloud5-shared-tfstate-<id-compte>   # autre compte
```

Le bucket d'etat est cree hors Terraform, car Terraform ne peut pas creer le bucket qui
stocke son propre etat. Il n'est jamais detruit.

### Une fois par environnement : le fichier de valeurs

```powershell
Copy-Item environments/dev/terraform.tfvars.example environments/dev/terraform.tfvars
```

`terraform.tfvars` est ignore par git et charge automatiquement par Terraform, sans
`-var-file`. Adapter au moins `owner`. `terraform.tfvars.example` est un livrable exige par
le cahier des charges : il ne doit pas etre renomme. Il ne contient aucune valeur sensible,
et le pipeline l'utilise directement (`-var-file=terraform.tfvars.example`).

### Cycle de vie (exemple : dev)

Les commandes se lancent depuis la racine du depot. Remplacer `dev` par `test` ou `prod`.

```powershell
# 1. Initialisation : backend S3 (cle dev/terraform.tfstate), providers figes par le lock file
terraform -chdir=environments/dev init

# 2. Qualite du code
terraform fmt -check -recursive
terraform -chdir=environments/dev validate

# 3. Plan, enregistre pour appliquer exactement ce qui a ete relu
terraform -chdir=environments/dev plan -out=tfplan

# 4. Deploiement (environ 8 minutes, dont 7 a 8 pour RDS)
terraform -chdir=environments/dev apply tfplan

# 5. Verification
terraform -chdir=environments/dev output                  # alb_url, asg_name, vpc_id...
terraform -chdir=environments/dev output -raw db_endpoint # output sensible
# Ouvrir alb_url : les cibles passent healthy environ 80 s apres le lancement des instances.

# 6. Destruction (complete en dev et test : pas de protection, pas de snapshot final)
terraform -chdir=environments/dev destroy
```

Ne jamais commiter `tfplan` : il peut contenir des valeurs sensibles, et il est ignore par
git. Le regenerer avant chaque `apply`.

Particularites par environnement :

| | dev | test | prod |
|---|---|---|---|
| Deploiement prevu | local ou pipeline | pipeline, apres approbation | **jamais sur le Learner Lab** (credit) : plan seulement |
| `destroy` | direct | direct | bloque par la protection de l'ALB et cree un snapshot final de RDS (voulu) |

Tests unitaires des modules, sans identifiant AWS ni ressource creee (`mock_provider`) :

```powershell
terraform -chdir=modules/network init -backend=false
terraform -chdir=modules/network test
```

Les neuf tests obligatoires du cahier des charges, leurs resultats et leurs captures sont
dans [docs/tests.md](docs/tests.md).

## 5. Modules

| Module | Ressources principales | Documentation |
|--------|------------------------|---------------|
| **network** | VPC, 6 sous-reseaux (public, app, db sur 2 AZ), Internet Gateway, NAT Gateway optionnelle, tables de routage (db sans route sortante) | [README](modules/network/README.md) |
| **security** | Security Groups alb, app et db en cascade, regles separees ; lecture de `LabInstanceProfile` | [README](modules/security/README.md) |
| **load-balancer** | ALB public, target group (health check `/`, 15 s, seuils 2/2), listener HTTP 80 | [README](modules/load-balancer/README.md) |
| **compute** | launch template (AL2023 la plus recente, IMDSv2, `user_data` nginx), Auto Scaling Group (health check ELB, instance refresh), suivi de cible CPU 60 % | [README](modules/compute/README.md) |
| **database** | DB subnet group, RDS MySQL 8.0 chiffree, non publique, mot de passe gere par Secrets Manager | [README](modules/database/README.md) |
| **storage** | bucket S3 versionne, AES256, TLS obligatoire, acces public bloque, ACL desactivees, cycle de vie | [README](modules/storage/README.md) |

Chaque module contient `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, un
`README.md` (entrees, sorties, exemple d'appel, choix techniques) et des tests dans
`tests/`. Ces tests sont lances par le pipeline.

## 6. Variables et outputs

### Variables des environnements

Toutes sont typees, decrites et validees sur les valeurs critiques
([environments/dev/variables.tf](environments/dev/variables.tf)).

| Variable | Type | Defaut | dev / test / prod | Role |
|----------|------|--------|-------------------|------|
| `aws_region` | string | `us-east-1` | - | region (seule autorisee par le lab) |
| `project_name` | string | `cloud5` | - | prefixe des noms |
| `environment` | string | aucun | dev / test / prod | nom de l'environnement (valide) |
| `owner` | string | aucun | - | tag `Owner` |
| `vpc_cidr` | string | `10.20.0.0/16` | identique | plage du VPC |
| `instance_type` | string | `t3.micro` | t3.micro / t3.micro / t3.small | type des instances (types du lab uniquement) |
| `min_size` / `max_size` | number | 2 / 4 | 2-2 / 2-3 / 2-4 | bornes de l'ASG |
| `db_instance_class` | string | `db.t3.micro` | identique | classe RDS |
| `db_username` | string | `appadmin` | identique | utilisateur maitre (le mot de passe est dans Secrets Manager) |
| `enable_nat_gateway` | bool | `true` | true partout | sortie Internet des instances |
| `alb_deletion_protection` | bool | `false` | false / false / true | protection de l'ALB |
| `db_multi_az` | bool | `false` | false / false / true | base de secours dans une seconde AZ |
| `db_skip_final_snapshot` | bool | `true` | true / true / false | snapshot final a la destruction |
| `enable_assets_bucket` | bool | aucun (choix explicite) | false / false / true | instancie le module storage |
| `assets_force_destroy` | bool | `true` | true / true / false | destruction d'un bucket non vide |

### Outputs

| Output | Contenu |
|--------|---------|
| `alb_url` | URL publique de l'application (`http://<dns-alb>`) |
| `vpc_id` | identifiant du VPC |
| `asg_name` | nom de l'Auto Scaling Group |
| `db_endpoint` | nom d'hote RDS, **sensible** (`terraform output -raw db_endpoint`) |
| `assets_bucket` | nom du bucket applicatif, `null` si `enable_assets_bucket = false` |

## 7. CI/CD

Pipeline GitHub Actions [.github/workflows/terraform.yml](.github/workflows/terraform.yml) :

| Evenement | Ce qui s'execute |
|-----------|------------------|
| pull request vers `main` | tests des 6 modules, puis pour dev, test et prod : `fmt`, controles statiques, `validate`, `plan`, avec le plan commente sur la PR |
| push sur `main` | idem, sans commentaire |
| declenchement manuel (`workflow_dispatch`) | idem, puis `apply` sur l'environnement choisi, apres approbation pour test et prod |

Mise en place, a faire une fois :

1. Creer les trois **secrets** du depot (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
   `AWS_SESSION_TOKEN`) et les rafraichir a chaque session de lab.
2. Creer les **environments GitHub** `dev`, `test` et `prod`, avec des *required reviewers*
   pour test et prod, **avant tout declenchement manuel**. Sinon, GitHub les cree sans
   protection et l'apply part sans approbation.

Procedure complete, choix techniques (pas d'OIDC sur le Learner Lab) et limites :
**[docs/ci-cd.md](docs/ci-cd.md)**.

## 8. Couts et limites connues

### Couts

| Environnement | USD / heure | USD / jour | USD / mois |
|---------------|------------:|-----------:|-----------:|
| dev ou test | environ 0,126 | environ 3,02 | environ 92 |
| prod | environ 0,167 | environ 4,00 | environ 122 |

La NAT Gateway pese 40 % du cout. Une demonstration complete (deployer, tester, detruire,
1 h 19) a coute environ 0,17 USD, soit 0,3 % du credit de 50 USD. **Detruire
l'infrastructure apres chaque session** : un environnement oublie epuise le credit en
16 jours. Tableau par ressource, origine des tarifs et leviers d'economie :
**[docs/couts.md](docs/couts.md)**. Ces montants sont des estimations, a confirmer avec
le AWS Pricing Calculator.

### Limites connues

- **Bucket applicatif non instancie sur le Learner Lab.** Une SCP du lab interdit
  `s3:GetBucketObjectLockConfiguration`, que le provider AWS appelle a chaque lecture d'un
  `aws_s3_bucket`, ce qui fait echouer tout plan des que le bucket existe. Le module
  storage est livre et teste, mais desactive (`enable_assets_bucket = false`). Le bucket
  existant est protege par `scripts/bootstrap-assets-bucket.ps1`, sur le meme modele que le
  bucket d'etat. Pour l'utiliser sur un nouveau compte Learner Lab, creer le bucket
  (`aws s3api create-bucket --bucket cloud5-dev-assets-<id-compte>`) puis lancer le script
  avec `-Bucket`. Detail : [docs/securite.md](docs/securite.md#bucket-applicatif--contrainte-s3-du-learner-lab).
- **Volume EBS racine non chiffre** : le chiffrement provoque `Client.InternalError` sur le
  Learner Lab. Les donnees sont chiffrees ailleurs (RDS, S3, etat).
- **HTTP seulement** : le port 443 est ouvert, mais aucun listener HTTPS n'est deploye, faute
  de nom de domaine pour un certificat ACM.
- **`LabRole` impose** : il est plus large que le moindre privilege ; aucun role dedie ne
  peut etre cree.
- **Secrets du pipeline a rafraichir a chaque session**, faute d'OIDC.
- **L'apply du pipeline recalcule le plan** au lieu de reprendre l'artefact `tfplan` relu
  ([docs/ci-cd.md](docs/ci-cd.md#limites-connues)).
- **NAT Gateway unique** : la perte de l'AZ a coupe l'acces sortant des instances de l'AZ b,
  mais pas le service web.
- **Meme plage `10.20.0.0/16` dans les trois environnements** : sans re-adressage, aucune
  interconnexion entre eux n'est possible ([docs/architecture.md](docs/architecture.md#limites-de-larchitecture)).
- **prod n'est jamais deploye** sur le Learner Lab
  ([environments/prod/README.md](environments/prod/README.md)).
- **La politique de scaling CPU est deployee mais n'a pas ete eprouvee** : le test
  d'auto scaling a modifie la capacite a la main ([docs/tests.md](docs/tests.md#7-auto-scaling)).

## 9. Depannage

### `ExpiredToken` / `The security token included in the request is expired`

- **Cause** : la session de lab est terminee, et ses identifiants avec.
- **Correction** : redemarrer le lab, puis recopier le bloc *AWS Details* dans
  `~/.aws/credentials` ([section 3](#3-authentification)) et verifier avec
  `aws sts get-caller-identity`. Pour le pipeline, mettre a jour les trois secrets GitHub et
  relancer le run.
- Si l'expiration est survenue **pendant** un `apply`, l'etat peut etre reste verrouille
  (voir plus bas). Relancer ensuite un `plan` : Terraform reprend ce qui manque.

### Instances terminees aussitot avec `Client.InternalError`

- **Symptome** : l'ASG lance des instances qui passent aussitot en `terminated`. L'historique
  d'activite de l'ASG affiche `Client.InternalError: Client error on launch`, et l'ASG
  recommence en boucle.
- **Cause** : le volume EBS racine est chiffre, ce que le Learner Lab ne supporte pas.
- **Correction** :
  - verifier que `encrypt_root_volume` vaut `false` (defaut du module compute, a ne pas
    surcharger) ;
  - verifier que le chiffrement EBS par defaut du compte est desactive :
    `aws ec2 get-ebs-encryption-by-default` doit renvoyer `false`.

### Refus de creation de role IAM

- **Symptome** : `AccessDenied ... iam:CreateRole ... with an explicit deny in a service
  control policy` a l'`apply`.
- **Cause** : les SCP du Learner Lab interdisent toute creation de role, de policy ou de
  profil d'instance.
- **Correction** : supprimer la ressource `aws_iam_*` et utiliser le profil existant
  (`data "aws_iam_instance_profile" "lab"` sur `LabInstanceProfile`, deja fait dans le
  module security). Pour detecter le probleme avant l'apply : `bash scripts/check-no-iam.sh`,
  egalement execute par le pipeline.

### Cibles du target group `unhealthy`

- **Juste apres le lancement, c'est normal** : nginx s'installe pendant le `user_data`, et
  les cibles passent `healthy` en environ 80 s (la *grace period* de l'ASG est de 180 s).
  Une instance de remplacement apparait aussi `unhealthy` pendant son demarrage.
- **Si l'etat persiste au-dela de 3 minutes**, verifier dans cet ordre :
  1. **NAT** : `enable_nat_gateway = true`. Sans sortie Internet, `dnf` ne peut pas
     installer nginx.
  2. **Security Groups** : le SG app doit autoriser le port 80 depuis le SG alb.
  3. **Health check** : chemin `/`, code `200` attendu, port 80
     (`aws elbv2 describe-target-health --target-group-arn <arn>` donne la raison).
  4. **Sur l'instance**, par SSM Session Manager (*EC2 > Connect > Session Manager*) :
     `sudo cat /var/log/cloud-init-output.log` (deroulement du `user_data`),
     `systemctl status nginx`, `curl -s localhost`.
- Une instance arretee ou defaillante est remplacee automatiquement par l'ASG : rien a
  faire.

### Verrou d'etat bloque (`Error acquiring the state lock`)

- **Cause** : un `plan` ou un `apply` interrompu (Ctrl+C, identifiants expires, poste
  eteint) n'a pas libere le verrou. Le verrou est l'objet
  `<env>/terraform.tfstate.tflock` du bucket d'etat (`use_lockfile = true`).
- **Avant tout deverrouillage**, verifier qu'aucune autre execution n'est en cours : un
  autre terminal, ou un run du pipeline dans l'onglet *Actions*. Forcer le verrou pendant
  un apply en cours corromprait l'etat.
- **Correction** : reprendre l'`ID` affiche dans le message d'erreur (*Lock Info*), puis :

  ```powershell
  terraform -chdir=environments/dev force-unlock <ID>
  ```

### Autres erreurs rencontrees pendant le projet

| Erreur | Cause | Correction |
|--------|-------|------------|
| `GetObjectLockConfiguration ... AccessDenied ... service control policy` sur `aws_s3_bucket` | SCP du Learner Lab | `enable_assets_bucket = false` (voir [section 8](#8-couts-et-limites-connues)) ; si un bucket est deja dans l'etat : `terraform state rm module.storage` |
| `InvalidParameterValue: Invalid security group description` | apostrophe ou accent dans une description de SG | n'utiliser que `a-zA-Z0-9. _-:/()#,@[]+=&;{}!$*` ; le test `descriptions_charset` le verifie |

## Proprete du depot

Le depot ne contient ni etat, ni repertoire `.terraform`, ni fichier de valeurs reel, ni
plan, ni cle. A verifier avant chaque livraison. La commande suivante **ne doit rien
renvoyer** :

```powershell
git ls-files | Select-String -Pattern "tfstate|\.terraform/|\.tfvars$|tfplan"
```

Elle vise ce que le cahier des charges interdit : le repertoire `.terraform/`, les fichiers
d'etat, les fichiers de valeurs reels et les plans.

La variante large `"tfstate|\.terraform|\.tfvars$"`, sans la barre oblique, remonte en
plus les trois `environments/*/.terraform.lock.hcl`, dont le nom commence par
`.terraform`. Ces fichiers sont **versionnes a dessein**, comme le recommande HashiCorp :
ils figent la version et les empreintes du provider AWS. Ainsi, le pipeline et le poste
local installent exactement le meme provider. Ils ne contiennent aucun secret.

Controle des cles, qui ne doit rien renvoyer non plus :

```powershell
git grep -nE "(AKIA|ASIA)[A-Z0-9]{16}|PRIVATE KEY"
```
