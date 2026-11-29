# Pipeline CI/CD

Le pipeline [.github/workflows/terraform.yml](../.github/workflows/terraform.yml) verifie,
planifie et deploie l'infrastructure des trois environnements avec GitHub Actions.

```
             pull_request / push / workflow_dispatch
                              |
         +--------------------+--------------------+
         |  test-modules (6 modules, en parallele) |   terraform test, mock_provider
         +--------------------+--------------------+
                              |
         +--------------------+--------------------+
         |    validate (dev, test, prod, en //)    |   fmt, controles statiques,
         +--------------------+--------------------+   init, validate, plan
                              |
                              |  workflow_dispatch uniquement
                              v
         +-----------------------------------------+
         |   apply (environnement choisi)          |   environment GitHub :
         |   -> attend l'approbation (test, prod)  |   validation manuelle
         +-----------------------------------------+
```

## Declenchement

| Evenement                     | test-modules | validate (plan) | apply |
|-------------------------------|:------------:|:---------------:|:-----:|
| `pull_request` vers `main`    | oui          | oui, plan commente sur la PR | non |
| `push` sur `main`             | oui          | oui             | non   |
| `workflow_dispatch` (manuel)  | oui          | oui             | oui, sur l'environnement choisi (`dev` par defaut) |

Le deploiement n'est **jamais** automatique : seul un declenchement manuel
(`workflow_dispatch`) execute le job `apply`, et seulement apres la reussite de `validate`.

## Etapes

### Job `test-modules`

Pour chacun des six modules, en parallele : `terraform init -backend=false` puis
`terraform test`. Les tests utilisent `mock_provider` : ils ne demandent aucun identifiant
AWS et ne creent rien.

### Job `validate` (matrice dev, test, prod)

1. `actions/checkout@v4`
2. `hashicorp/setup-terraform@v3`, Terraform 1.14.6 (wrapper desactive, pour que
   `terraform show > plan.txt` ecrive la sortie brute)
3. `terraform fmt -check -recursive` a la racine du depot
4. `scripts/check-no-iam.sh` : echoue si un module declare une ressource `aws_iam_*`,
   interdite par les SCP du Learner Lab (l'erreur n'apparaitrait sinon qu'a l'apply)
5. `scripts/check-env-parity.sh` : echoue si `main.tf`, `variables.tf` ou `outputs.tf`
   divergent entre dev, test et prod (toute difference doit passer par une variable)
6. `aws-actions/configure-aws-credentials@v4` avec les secrets du depot, region `us-east-1`
7. `terraform init -input=false` (backend S3, cle `<env>/terraform.tfstate`)
8. `terraform validate`
9. `terraform plan -input=false -var-file=terraform.tfvars.example -out=tfplan`
10. `terraform show -no-color tfplan > plan.txt`
11. `actions/upload-artifact@v4` : artefact `plan-<env>`, conserve 7 jours
12. Sur une pull request : commentaire du plan (tronque a 60 000 caracteres) via
    `actions/github-script@v7`. Un commentaire par environnement, mis a jour a chaque push
    sur la PR plutot que duplique.

En CI, les valeurs de variables viennent de `terraform.tfvars.example`, qui ne contient
aucune valeur sensible. Le fichier `terraform.tfvars` n'existe qu'en local et est ignore
par git.

### Job `apply`

- s'execute uniquement sur `workflow_dispatch`, apres `validate` ;
- cible l'environment GitHub choisi (`environment: ${{ inputs.environment }}`) : pour
  `test` et `prod`, le job **attend l'approbation d'un reviewer** avant de demarrer ;
- un seul apply a la fois par environnement (`concurrency`) ;
- authentification et `terraform init` identiques a `validate`, puis
  `terraform apply -auto-approve -var-file=terraform.tfvars.example`.

`-auto-approve` ne contourne pas la validation : l'approbation a lieu en amont, au niveau
de l'environment GitHub, avant meme que le job ne demarre.

## Gestion des secrets

### Pourquoi des secrets plutot qu'OIDC

La bonne pratique est l'identite federee OIDC : GitHub Actions assume un role IAM dedie,
sans aucun secret longue duree. Elle exige de creer un fournisseur d'identite et un role
IAM, ce que les Service Control Policies du Learner Lab interdisent. Le pipeline utilise
donc les identifiants temporaires de la session de lab.

### Secrets du depot

*Settings > Secrets and variables > Actions > Repository secrets* :

| Secret                  | Contenu |
|-------------------------|---------|
| `AWS_ACCESS_KEY_ID`     | cle d'acces temporaire de la session (`ASIA...`) |
| `AWS_SECRET_ACCESS_KEY` | cle secrete associee |
| `AWS_SESSION_TOKEN`     | jeton de session |

- Aucune cle n'est ecrite dans le depot : le workflow ne fait que lire `secrets.*`.
- GitHub masque automatiquement la valeur des secrets dans les journaux.
- Les secrets ne sont pas transmis aux workflows declenches depuis un fork : une pull
  request venant d'un fork echouerait a l'etape d'authentification.
- Ces identifiants sont temporaires : leur fuite expose le compte au plus jusqu'a la fin
  de la session.

### Rafraichissement des identifiants (a chaque session de lab)

Les identifiants du Learner Lab expirent a la fin de chaque session (quelques heures). Un
pipeline lance avec des secrets perimes echoue a `terraform init` (`ExpiredToken`). Au
debut de chaque session :

1. Demarrer le lab (*Start Lab*), attendre le voyant vert.
2. Ouvrir *AWS Details > AWS CLI : Show*. Le bloc affiche les trois valeurs.
3. Mettre a jour le fichier local `~/.aws/credentials` (profil `default`) avec ce bloc.
4. Mettre a jour les trois secrets du depot, par l'une des deux methodes :
   - **Interface web** : *Settings > Secrets and variables > Actions*, bouton *Update* sur
     chacun des trois secrets ; coller la valeur correspondante.
   - **GitHub CLI** (si `gh` est installe et authentifie), depuis PowerShell, en lisant les
     valeurs dans le fichier local sans les afficher :

     ```powershell
     gh secret set AWS_ACCESS_KEY_ID     --body (aws configure get aws_access_key_id)
     gh secret set AWS_SECRET_ACCESS_KEY --body (aws configure get aws_secret_access_key)
     gh secret set AWS_SESSION_TOKEN     --body (aws configure get aws_session_token)
     ```

5. Verifier : relancer le dernier run (*Re-run all jobs*) ou declencher un
   `workflow_dispatch` sur `dev`. L'etape `terraform init` doit passer.

Ne jamais coller ces valeurs dans un fichier du depot, un message de commit, une issue ou
un commentaire de PR.

## Environnements GitHub et validation manuelle

*Settings > Environments > New environment*, un par environnement :

| Environment | Required reviewers | Deployment branches | Effet |
|-------------|--------------------|---------------------|-------|
| `dev`       | aucun              | `main`              | l'apply demarre des que `validate` reussit |
| `test`      | **oui** (au moins un) | `main`           | l'apply attend une approbation |
| `prod`      | **oui** (au moins un) | `main`           | l'apply attend une approbation, **obligatoire** |

Pour `test` et `prod` : cocher *Required reviewers*, ajouter le compte du responsable,
enregistrer (*Save protection rules*). Dans *Deployment branches and tags*, choisir
*Selected branches and tags* et autoriser `main` seulement.

Sur un depot a un seul developpeur, le reviewer est le developpeur lui-meme : laisser
*Prevent self-review* decoche, sinon personne ne pourrait approuver.

> **Attention : creer les environnements AVANT tout `workflow_dispatch`.** Si le job
> `apply` cible un environment qui n'existe pas encore, GitHub le cree automatiquement
> **sans aucune protection** : l'apply demarrerait alors sans attendre d'approbation.

### prod n'est jamais applique

prod n'a jamais ete applique : le credit du Learner Lab ne le permet pas (voir
[environments/prod/README.md](../environments/prod/README.md)). C'est la protection de
l'environment GitHub `prod`, avec ses required reviewers, qui le garantit : aucun apply
ne peut demarrer sans une approbation explicite, qui n'a jamais ete donnee. Le job existe
pour demontrer la validation manuelle obligatoire exigee pour prod.

## Capture C11 : ecran de validation manuelle, SANS deployer

Objectif : montrer l'ecran *Review deployments* / *Waiting* du job `apply` sur `test`,
puis annuler. **Ne jamais approuver** : l'approbation lancerait un apply reel sur `test`
(44 ressources, dont une NAT Gateway et une base RDS) et consommerait du credit.

Prerequis :

- l'environment `test` existe avec *Required reviewers* (sinon l'apply partirait sans
  attendre, voir l'avertissement ci-dessus) ;
- les secrets sont a jour pour la session en cours (sinon `validate` echoue avant
  d'atteindre `apply`).

Manipulation :

1. *Actions > terraform > Run workflow* ; branche `main`, environnement **`test`** ;
   *Run workflow*.
2. Attendre la fin de `test-modules` puis des trois `validate` (verts). Ces jobs ne font
   que des plans : rien n'est cree.
3. Le job `apply (test)` passe en **Waiting**, avec le bandeau *Review deployments*.
   **Prendre la capture C11 a ce moment.**
4. **Ne pas cliquer sur *Review deployments* > *Approve and deploy*.**
5. Cliquer sur **Cancel workflow** (en haut a droite du run).
6. Verifier que le run est *Cancelled* et que le job `apply (test)` n'a jamais demarre
   (aucune etape executee).

Le job annule n'ayant jamais demarre, aucune commande `terraform apply` n'a ete executee et
aucune ressource n'a ete creee sur `test`.

## Limites connues

- **Secrets a rafraichir a chaque session** : consequence de l'absence d'OIDC sur le
  Learner Lab. Entre deux sessions, les runs declenches par un `push` echouent a
  l'authentification ; c'est attendu.
- **L'apply recalcule le plan** : le job `apply` ne reutilise pas le fichier `tfplan` du
  job `validate`, il relance `terraform apply` avec les memes valeurs. Le plan revu dans
  l'artefact et ce qui est applique peuvent differer si l'etat ou l'AMI la plus recente ont
  change entre les deux jobs.
- **Le plan de prod est calcule a chaque run** : `validate` lit l'etat de prod (vide) et
  calcule son plan, sans rien creer. Cela verifie que prod reste deployable.

<!-- Premiere execution du pipeline sur Pull Request -->
