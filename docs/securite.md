# Securite

Pour chaque exigence de securite du cahier des charges, ce document donne les mesures mises
en oeuvre, l'endroit du code ou elles sont definies, et la preuve correspondante : capture
(`Cxx`, dans [docs/captures/](captures/)), test automatise (`terraform test` avec
`mock_provider`, lance par le pipeline) ou controle statique.

Les ecarts imposes par l'environnement AWS Academy Learner Lab sont signales comme tels. Ce
sont des contraintes d'environnement documentees, pas des oublis. Ils sont regroupes dans la
derniere section.

## Synthese

| # | Exigence | Mesures principales | Preuves |
|---|----------|---------------------|---------|
| 1 | Exposition HTTP/HTTPS limitee a l'ALB | seul l'ALB est public ; instances et base en sous-reseaux prives | C12, C14, C19, C20a |
| 2 | Cascade de Security Groups | alb -> app -> db, sources designees par SG | C20a, C20b, tests du module security |
| 3 | Isolation de la base | sous-reseaux db sans route sortante, base non publique, SG db sans sortie | C12, C17b, C18, C20b, C27 |
| 4 | Absence de secret dans Git | secrets GitHub, Secrets Manager, `.gitignore`, aucun `.tfvars` reel | C10, C17a, controle de proprete du depot |
| 5 | Acces administratif | ni SSH ni paire de cles ; SSM Session Manager | C20a |
| 6 | Blocage de l'acces public S3 | 4 protections, ACL desactivees, sur les deux buckets | C21, sortie de `bootstrap-assets-bucket.ps1` |
| 7 | Chiffrement | au repos (RDS, S3, etat) et en transit (S3 TLS-only) ; **exception : volume EBS racine** | C01b, C17b, test HTTP refuse |
| 8 | Moindre privilege IAM | aucune ressource IAM creee ; **contrainte LabRole** | `check-no-iam.sh` dans le pipeline (C07) |

## 1. Exposition HTTP/HTTPS limitee a l'ALB

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Seul l'ALB est expose a Internet** (`internet-facing`, sous-reseaux publics). Les instances n'ont pas d'adresse publique et vivent dans les sous-reseaux app prives. | [load-balancer](../modules/load-balancer/main.tf), [network](../modules/network/main.tf) | C14 (ALB *Internet-facing*), C12 (sous-reseaux), C19 (page servie par l'ALB) |
| **SG alb** : entree TCP 80 et 443 depuis `allowed_http_cidrs` (`0.0.0.0/0` par defaut), une regle par couple port x CIDR. | [security](../modules/security/main.tf) | tests `alb_ouvert_sur_80_et_443`, `alb_restreint_a_plusieurs_cidr` |
| **Port 443 ouvert sans listener HTTPS** (ecart assume). Le cahier des charges demande HTTP et HTTPS depuis Internet. Un listener HTTPS exige un certificat ACM, donc un nom de domaine, dont le Learner Lab ne dispose pas. Le port est ouvert, mais aucun listener n'y ecoute : aucune connexion HTTPS ne peut aboutir. En production, on ajouterait un certificat ACM, un listener 443 et une redirection 80 -> 443. | [security README](../modules/security/README.md#port-443-ouvert-sans-listener-https--choix-assume) | ecart documente |
| **`drop_invalid_header_fields = true`** : l'ALB rejette les requetes dont les en-tetes HTTP sont mal formes, au lieu de les transmettre aux instances (protection contre le *request smuggling* et l'injection d'en-tetes). | [load-balancer](../modules/load-balancer/main.tf) | tests du module load-balancer |

## 2. Cascade de Security Groups

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **SG app** : une seule regle entrante, TCP 80, dont la source est le **SG alb** (et non une plage d'adresses). Aucune source CIDR, donc ni `0.0.0.0/0` ni Internet. | [security](../modules/security/main.tf) | C20a ; tests `cascade_alb_app_db`, `app_et_db_fermes_a_internet` |
| **SG db** : une seule regle entrante, TCP 3306 (`db_port`), dont la source est le **SG app**. | [security](../modules/security/main.tf) | C20b ; test `cascade_alb_app_db` |
| **Aucun SSH entrant** : aucune regle sur le port 22, dans aucun SG. | [security](../modules/security/main.tf) | C20a (une seule regle entrante, HTTP) |
| **Regles separees** (`aws_vpc_security_group_ingress_rule` et `egress_rule`) : la regle sortante « tout autoriser » qu'AWS ajoute par defaut est supprimee, et seules les regles declarees existent. | [security](../modules/security/main.tf) | C20b (*Outbound rules count : 0*) |

Chaque niveau n'accepte que le niveau precedent : Internet -> alb -> app -> db. Une instance
compromise ou une adresse IP connue ne suffit pas a atteindre la base. Il faut appartenir au
SG app.

## 3. Isolation de la base

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Sous-reseaux db dedies**, distincts des sous-reseaux app, sur les deux AZ (subnet group). | [network](../modules/network/main.tf), [database](../modules/database/main.tf) | C18, C12 |
| **Table de routage db sans aucune route sortante** : seule la route locale du VPC existe, il n'y a de route ni vers l'IGW ni vers la NAT. La base ne peut ni etre jointe depuis Internet ni en initier une connexion. | [network README](../modules/network/README.md#note--isolation-de-la-table-de-routage-db) | C12 (`cloud5-dev-rt-db`, reliee aux seuls sous-reseaux db, sans lien vers l'IGW ou la NAT) ; tests du module network |
| **SG db sans aucune regle sortante** : meme une base compromise ne peut rien emettre. Les reponses aux connexions entrantes autorisees passent quand meme, car les SG sont *stateful*. | [security](../modules/security/main.tf) | C20b (*0 Permission entries* en sortie) |
| **Base non publique** : `publicly_accessible = false`. | [database](../modules/database/main.tf) | C17b (`PubliclyAccessible: false`), C17a (*Internet access gateway : Disabled*) |
| **Test depuis Internet** : connexion TCP 3306 refusee ; l'endpoint se resout en adresse privee. | [docs/tests.md](tests.md#8-securite-db) | C27 (`TcpTestSucceeded : False`, adresse 10.20.22.19) |

## 4. Absence de secret dans Git

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Mot de passe RDS gere par AWS Secrets Manager** (`manage_master_user_password = true`) : genere par AWS, il n'existe ni dans le code, ni dans les variables, ni dans l'etat Terraform. Aucune variable de mot de passe n'existe. | [database](../modules/database/main.tf) | C17a (*Master credentials ARN* dans Secrets Manager) ; tests du module database |
| **Identifiants AWS du pipeline dans les secrets GitHub**, chiffres et masques dans les journaux ; le workflow ne fait que lire `secrets.*`. | [.github/workflows/terraform.yml](../.github/workflows/terraform.yml) | C10 |
| **Aucun fichier de valeurs reel versionne** : `*.tfvars` est ignore, seul `terraform.tfvars.example`, sans valeur sensible, est commite. | [.gitignore](../.gitignore) | controle `git ls-files` (README, section « Proprete du depot ») |
| **Ni etat ni repertoire `.terraform` versionnes** : l'etat vit dans S3 (il peut contenir des donnees sensibles). | [.gitignore](../.gitignore), [backend.tf](../environments/dev/backend.tf) | meme controle ; C02 (etat dans le bucket S3) |
| **Output sensible** : `db_endpoint` est marque `sensitive`. | [outputs.tf](../environments/dev/outputs.tf) | sortie `terraform output` (`<sensitive>`) |
| **Identifiants temporaires** : les cles du Learner Lab expirent a chaque fin de session, ce qui borne l'impact d'une fuite. | [docs/ci-cd.md](ci-cd.md#gestion-des-secrets) | - |

## 5. Acces administratif

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Ni SSH, ni paire de cles, ni bastion** : le launch template ne declare aucune `key_name`, et aucun SG n'ouvre le port 22. Aucune cle privee n'est a distribuer ou a proteger. | [compute](../modules/compute/main.tf), [security](../modules/security/main.tf) | C20a |
| **Acces par SSM Session Manager** : l'agent SSM, preinstalle sur Amazon Linux 2023, ouvre une connexion **sortante** vers le service SSM. Aucun port entrant n'est necessaire. Les droits viennent du profil `LabInstanceProfile`. | [security README](../modules/security/README.md#identite-des-instances--labinstanceprofile) | **non encore verifie** : aucune session ouverte pendant la demonstration du 2026-11-29. Capture C31 prevue au deploiement de repetition ([procedure](tests.md#acces-administratif-par-ssm-session-manager-capture-c31)) ; en cas d'echec, la cause sera documentee ici |
| **IMDSv2 obligatoire** (`http_tokens = "required"`, `http_put_response_hop_limit = 1`) : le service de metadonnees exige un jeton de session. Une faille SSRF de l'application ne permet plus de lire les identifiants temporaires du role de l'instance, comme c'etait possible avec IMDSv1. La limite de 1 saut empeche aussi un conteneur d'obtenir ce jeton. | [compute](../modules/compute/main.tf) | tests du module compute ; le `user_data` lui-meme utilise un jeton IMDSv2 |
| **AMI toujours a jour** : `data "aws_ami"` avec `most_recent = true` sur Amazon Linux 2023, sans `ignore_changes`. Chaque `apply` qui suit une nouvelle AMI met a jour le launch template et declenche un *instance refresh* progressif (Rolling, 50 % minimum sains) : les correctifs de securite arrivent sans coupure. | [compute README](../modules/compute/README.md#ami-toujours-a-jour--instance-refresh-voulu) | - |

**Dependance de SSM a la NAT (arbitrage assume).** L'agent SSM joint des points de
terminaison publics, et il passe donc par la NAT Gateway. Sans NAT, l'alternative serait trois
VPC endpoints interface (`ssm`, `ssmmessages`, `ec2messages`). Ils ont ete ecartes pour leur
cout, environ 44 USD/mois sur deux AZ contre 36,50 USD/mois pour la NAT
([docs/couts.md](couts.md)). La NAT reste de toute facon necessaire : le `user_data` installe
nginx depuis les depots au demarrage.

## 6. Blocage de l'acces public S3

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Bucket applicatif : les 4 protections du blocage d'acces public** (ACL et policies publiques, nouvelles et existantes). | module [storage](../modules/storage/main.tf) ; sur le Learner Lab, [bootstrap-assets-bucket.ps1](../scripts/bootstrap-assets-bucket.ps1) | C21 (*Block all public access : On*) ; tests du module storage |
| **ACL desactivees** (`BucketOwnerEnforced`) : seules les policies controlent l'acces. C'est deja le defaut des buckets recents ; l'ecrire rend le reglage visible et verifiable. | idem | sortie du script (`ownership = BucketOwnerEnforced`) ; tests du module storage |
| **Bucket d'etat Terraform** : versioning, AES256, les 4 protections. | [bootstrap-backend.ps1](../scripts/bootstrap-backend.ps1) | C01a (versioning), C01b (chiffrement) |

## 7. Chiffrement

### Au repos

| Donnee | Mesure | Preuve |
|--------|--------|--------|
| Base RDS | `storage_encrypted = true` (cle geree par AWS) ; les sauvegardes automatiques heritent du chiffrement | C17b (`StorageEncrypted: true`) |
| Mot de passe RDS | Secrets Manager, chiffre par KMS | C17a |
| Bucket applicatif | SSE-S3 (`AES256`) par defaut | sortie du script (`chiffrement = AES256`) ; tests du module storage |
| Etat Terraform | SSE-S3 sur le bucket et `encrypt = true` dans le backend | C01b |
| **Volume EBS racine des instances** | **non chiffre : exception, voir ci-dessous** | - |

### En transit

| Flux | Mesure | Preuve |
|------|--------|--------|
| Acces au bucket applicatif | policy `DenyInsecureTransport` : `Deny` sur `s3:*` pour tout principal si `aws:SecureTransport = false`. Toute requete sans TLS est refusee. Le Deny ne rend pas le bucket public et reste compatible avec le blocage d'acces public. | test reel le 2026-11-29 : HTTPS accepte ; HTTP refuse (`AccessDenied`, *explicit deny in a resource-based policy*) |
| Appels a l'API AWS (Terraform, CLI, pipeline) | HTTPS, par construction des SDK | - |
| Navigateur -> ALB | **HTTP seulement** : pas de certificat, voir la section 1 (port 443) | ecart documente |

Le chiffrement au repos (AES256) et le chiffrement en transit (TLS obligatoire) repondent
ensemble a l'exigence de chiffrement des donnees sensibles stockees dans S3.

### Exception : volume EBS racine non chiffre

Le volume racine des instances (gp3, 8 Go) n'est **pas** chiffre :
`encrypt_root_volume = false` par defaut dans le module compute.

- **Pourquoi** : dans le Learner Lab, une instance lancee avec un volume racine chiffre est
  terminee aussitot avec `Client.InternalError`, et l'ASG relance indefiniment des instances
  qui echouent. C'est une limitation de l'environnement pedagogique.
- **Pourquoi c'est acceptable ici** : ce volume ne contient que le systeme et nginx, recrees
  a l'identique a chaque lancement. Aucune donnee applicative n'y est ecrite. Les donnees
  sensibles sont ailleurs et chiffrees : la base (RDS), les fichiers (S3) et l'etat
  Terraform.
- **En production** : passer `encrypt_root_volume = true`, ou activer le chiffrement EBS
  par defaut du compte. Le parametre existe deja, aucune modification de code n'est
  necessaire.

Detail : [modules/compute/README.md](../modules/compute/README.md#pourquoi-encrypt_root_volume-vaut-false-par-defaut).

## 8. Moindre privilege IAM

| Mesure | Mise en oeuvre | Preuve |
|--------|----------------|--------|
| **Aucune ressource IAM creee** : ni role, ni policy, ni profil d'instance. Le module security lit le profil existant `LabInstanceProfile` (data source). | [security](../modules/security/main.tf) | test `identite_lab_instance_profile` |
| **Controle statique dans le pipeline** : [scripts/check-no-iam.sh](../scripts/check-no-iam.sh) fait echouer le pipeline si un module declare une ressource `aws_iam_*`, avant toute action sur AWS. | [terraform.yml](../.github/workflows/terraform.yml) | C07 (pipeline vert) |
| **Pas de role IAM pour le pipeline (pas d'OIDC)** : il utilise les identifiants temporaires de la session de lab. | [docs/ci-cd.md](ci-cd.md#pourquoi-des-secrets-plutot-quoidc) | C10 |

**Contrainte LabRole.** Les Service Control Policies du Learner Lab interdisent de creer des
roles et des policies IAM. Les instances utilisent donc le role impose `LabRole`, via
`LabInstanceProfile`. Ce role est **plus large que necessaire** : c'est un ecart au moindre
privilege, impose par l'environnement et non choisi. En production, on creerait un role
dedie limite a `AmazonSSMManagedInstanceCore` et a la lecture du seul secret RDS, avec son
propre profil d'instance. Il suffirait alors de changer le profil lu par le module
security.

## Contraintes de l'environnement Learner Lab

| Contrainte | Consequence | Traitement |
|------------|-------------|------------|
| Creation de roles et policies IAM interdite (SCP) | pas de role dedie, pas d'OIDC pour le pipeline | `LabRole` / `LabInstanceProfile` ; secrets GitHub ; `check-no-iam.sh` |
| Volume racine chiffre -> `Client.InternalError` | EBS racine non chiffre | section 7, compense par le chiffrement des donnees |
| `s3:GetBucketObjectLockConfiguration` interdit (SCP) | module storage non instanciable | ci-dessous |
| Pas de nom de domaine | pas de certificat ACM, pas de HTTPS | section 1 |
| Identifiants temporaires | secrets a rafraichir a chaque session | [docs/ci-cd.md](ci-cd.md) |

### Bucket applicatif : contrainte S3 du Learner Lab

Une SCP du Learner Lab interdit explicitement l'action `s3:GetBucketObjectLockConfiguration`.
Or le provider AWS appelle cette API **a chaque lecture** d'une ressource `aws_s3_bucket` :
apres la creation, puis a chaque `plan` et `refresh`. Des que le bucket existe, tout plan de
l'environnement echoue (`AccessDenied ... with an explicit deny in a service control
policy`). C'est la seule lecture refusee : les 14 autres lectures S3 du provider ont ete
testees et passent. Aucune version ni option du provider ne permet d'ignorer ce refus.

Traitement, identique a celui du bucket d'etat Terraform :

- **le module storage est livre, teste et documente** : 8 tests `terraform test`, policy
  TLS-only, chiffrement, blocage d'acces public, ACL desactivees, cycle de vie. Il est
  simplement **non instancie sur ce compte** : `enable_assets_bucket = false` dans dev et
  test. Dans prod, la valeur `true` documente l'intention reelle de l'architecture ;
- **le bucket applicatif existant est protege hors Terraform** par
  [scripts/bootstrap-assets-bucket.ps1](../scripts/bootstrap-assets-bucket.ps1), qui
  applique les memes cinq mesures que le module (versioning, AES256, blocage d'acces
  public, `BucketOwnerEnforced`, policy `DenyInsecureTransport`) puis les relit pour les
  verifier. Execute le 2026-11-29 : les cinq mesures sont acceptees par AWS et verifiees ;
- **le bucket d'etat suit deja ce modele** : il est cree une fois par compte par
  [scripts/bootstrap-backend.ps1](../scripts/bootstrap-backend.ps1), car Terraform ne peut
  pas creer le bucket qui stocke son propre etat.

Sur un compte AWS sans cette SCP, `enable_assets_bucket = true` suffit pour que Terraform
gere le bucket et ses protections.
