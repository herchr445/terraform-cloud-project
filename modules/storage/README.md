# Module storage

Cree le bucket S3 **applicatif** de l'environnement, destine aux ressources de
l'application, aux journaux et aux sauvegardes.

- `aws_s3_bucket` nomme `<name_prefix>-assets-<account_id>` ;
- versioning active ;
- chiffrement cote serveur par defaut (SSE-S3, `AES256`) ;
- blocage de l'acces public, les quatre options actives ;
- bucket policy refusant toute requete hors TLS (chiffrement en transit) ;
- ACL desactivees (`BucketOwnerEnforced`) ;
- cycle de vie optionnel : expiration des versions non courantes et abandon des uploads
  multipart incomplets apres 7 jours.

## Bucket applicatif et bucket d'etat Terraform : deux buckets distincts

|                     | Bucket applicatif (ce module)              | Bucket d'etat Terraform |
|---------------------|--------------------------------------------|-------------------------|
| Nom                 | `cloud5-<env>-assets-<account_id>`         | `cloud5-shared-tfstate-958052550307` |
| Nombre              | un par environnement                       | un seul, partage par dev, test et prod (une cle par environnement) |
| Contenu             | ressources, journaux, sauvegardes de l'application | fichiers `terraform.tfstate` |
| Cree par            | Terraform, ce module                       | `scripts/bootstrap-backend.ps1`, **hors Terraform** |
| Detruit par `terraform destroy` | oui (`force_destroy = true`)   | **jamais** |

Le bucket d'etat ne peut pas etre gere par la configuration qu'il heberge : il doit exister
avant le premier `terraform init`, et un `terraform destroy` qui le supprimerait effacerait
l'etat de tous les environnements. Il est donc cree une fois pour toutes par le script de
bootstrap, avec les memes protections (versioning, chiffrement AES256, blocage de l'acces
public). Ce module ne le reference ni ne le modifie.

## Non instancie sur le Learner Lab

Une SCP du Learner Lab interdit `s3:GetBucketObjectLockConfiguration`, que le provider AWS
appelle a chaque lecture d'un `aws_s3_bucket`. Des que le bucket existe, tout `plan`
echoue. Les environnements appellent donc ce module sous `count`, avec
`enable_assets_bucket = false` dans dev et test, et `true` dans prod pour documenter
l'intention. Le module reste livre et teste (`terraform test`, `mock_provider`). Sur ce
compte, le bucket applicatif recoit les memes protections hors Terraform, par
[scripts/bootstrap-assets-bucket.ps1](../../scripts/bootstrap-assets-bucket.ps1). Detail :
[docs/securite.md](../../docs/securite.md#bucket-applicatif--contrainte-s3-du-learner-lab).

## Entrees

| Nom                                  | Type     | Defaut         | Description |
|--------------------------------------|----------|----------------|-------------|
| `name_prefix`                        | `string` | aucun (requis) | Prefixe `<projet>-<environnement>`, 43 caracteres max (nom de bucket limite a 63). |
| `environment`                        | `string` | aucun (requis) | `dev`, `test` ou `prod` ; `name_prefix` doit se terminer par `-<environment>`. |
| `force_destroy`                      | `bool`   | `true`         | `destroy` vide et supprime le bucket. `true` pour la demonstration, `false` en production. |
| `noncurrent_version_expiration_days` | `number` | `30`           | Jours avant suppression d'une version non courante, entier >= 1. |
| `enable_lifecycle`                   | `bool`   | `true`         | Active les deux regles de cycle de vie. |

## Sorties

| Nom                  | Description |
|----------------------|-------------|
| `bucket_id`          | Nom du bucket. |
| `bucket_arn`         | ARN du bucket. |
| `bucket_domain_name` | Nom de domaine du bucket (acces authentifie uniquement). |

## Exemple d'appel

```hcl
module "storage" {
  source = "../../modules/storage"

  name_prefix   = "${var.project_name}-${var.environment}"
  environment   = var.environment
  force_destroy = var.environment != "prod"
}
```

## Choix techniques

- **Nom deterministe** : l'id de compte (`data.aws_caller_identity`) garantit l'unicite
  mondiale du nom sans suffixe aleatoire. Le nom reste lisible, conforme a la convention
  `<projet>-<environnement>-<ressource>`, et identique d'une recreation a l'autre.
- **Acces public bloque** : le cahier des charges impose de bloquer l'acces public sauf
  exigence documentee ; ce bucket n'en a aucune. L'application y accede de facon
  authentifiee.
- **Chiffrement au repos et en transit** : le chiffrement SSE-S3 (`AES256`) protege les
  objets stockes ; la bucket policy `DenyInsecureTransport` refuse (`Deny`, tout principal,
  toute action) les requetes ou `aws:SecureTransport` vaut `false`, c'est-a-dire sans TLS.
  Ensemble, ils couvrent l'exigence de chiffrement des donnees sensibles du cahier des
  charges. Ce Deny ne rend pas le bucket public et reste compatible avec
  `block_public_policy`.
- **ACL desactivees** (`BucketOwnerEnforced`) : le proprietaire du bucket possede tous les
  objets, seules les policies controlent l'acces. C'est deja le defaut des buckets recents
  (constate sur le bucket d'etat) ; l'ecrire rend ce reglage visible dans le code et
  verifiable par les tests.
- **Policy en `jsonencode`** plutot que `data "aws_iam_policy_document"` : le document est
  lisible dans le code et verifiable par les tests mock, un data source simule renvoyant un
  JSON aleatoire.
- **Versioning et cycle de vie** : le versioning protege contre l'ecrasement et la
  suppression accidentels ; l'expiration des versions non courantes apres 30 jours en
  borne le cout. L'abandon des uploads multipart incomplets apres 7 jours supprime des
  fragments invisibles mais factures.
- **`filter {}` explicite** sur chaque regle : le provider AWS attend un filtre (ou un
  prefixe) par regle. Sans lui, la version 5.x emet l'avertissement « Invalid Attribute
  Combination » et annonce une erreur dans une version future (constate avec 5.100.0) ; le
  filtre vide explicite, qui cible toutes les cles, rend la configuration perenne.
- **`force_destroy = true`** par defaut : sans lui, `terraform destroy` echoue sur un
  bucket non vide (et un bucket versionne l'est des qu'il a contenu un objet). A passer a
  `false` en production.

## Tests

Les tests de [tests/storage.tftest.hcl](tests/storage.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis.

```sh
terraform -chdir=modules/storage init -backend=false
terraform -chdir=modules/storage test
```
