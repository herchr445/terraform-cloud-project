# Module network

Cree un VPC multi-AZ (2 zones de disponibilite) a trois niveaux de sous-reseaux :

| Niveau      | Sous-reseaux        | CIDR par defaut               | Acces sortant                |
|-------------|---------------------|-------------------------------|------------------------------|
| public      | public-a, public-b  | 10.20.1.0/24, 10.20.2.0/24    | Internet Gateway             |
| private-app | app-a, app-b        | 10.20.11.0/24, 10.20.12.0/24  | NAT Gateway (si activee)     |
| private-db  | db-a, db-b          | 10.20.21.0/24, 10.20.22.0/24  | Aucun                        |

Ressources creees : `aws_vpc` (DNS support et hostnames actifs), `aws_internet_gateway`,
6 `aws_subnet` (3 groupes en `for_each`), une `aws_eip` et une `aws_nat_gateway` optionnelles
(dans `public-a`), 3 tables de routage et leurs associations, et une `aws_route`
optionnelle (sortie de la table app vers la NAT).

Chaque sous-reseau est nomme `<name_prefix>-subnet-<cle>` et porte un tag `Tier`
(`public`, `private-app` ou `private-db`). Les tags communs (Project, Environment, Owner,
ManagedBy) ne sont pas poses ici : ils proviennent du `default_tags` du provider defini
dans l'environnement appelant.

## Entrees

| Nom                        | Type           | Defaut                               | Description |
|----------------------------|----------------|--------------------------------------|-------------|
| `name_prefix`              | `string`       | aucun (requis)                       | Prefixe `<projet>-<environnement>`, ex : `cloud5-dev`. |
| `vpc_cidr`                 | `string`       | aucun (requis)                       | CIDR IPv4 du VPC, valide par `cidrhost`. |
| `azs`                      | `list(string)` | aucun (requis)                       | Exactement 2 AZ ; la premiere donne le suffixe `a`, la seconde `b`. |
| `public_subnet_cidrs`      | `list(string)` | `["10.20.1.0/24", "10.20.2.0/24"]`   | CIDR des sous-reseaux publics. |
| `private_app_subnet_cidrs` | `list(string)` | `["10.20.11.0/24", "10.20.12.0/24"]` | CIDR des sous-reseaux applicatifs. |
| `private_db_subnet_cidrs`  | `list(string)` | `["10.20.21.0/24", "10.20.22.0/24"]` | CIDR des sous-reseaux base de donnees. |
| `enable_nat_gateway`       | `bool`         | `true`                               | Cree une NAT Gateway unique. Cout indicatif : environ 1,1 USD par jour. |

Les trois listes de CIDR doivent contenir exactement 2 blocs valides.

## Sorties

| Nom                   | Description |
|-----------------------|-------------|
| `vpc_id`              | Identifiant du VPC. |
| `vpc_cidr`            | Bloc CIDR du VPC. |
| `public_subnet_ids`   | Liste des ids des sous-reseaux publics (ordre a, b). |
| `app_subnet_ids`      | Liste des ids des sous-reseaux applicatifs (ordre a, b). |
| `db_subnet_ids`       | Liste des ids des sous-reseaux base de donnees (ordre a, b). |
| `nat_gateway_enabled` | `true` si la NAT Gateway a ete creee. |

## Exemple d'appel

```hcl
data "aws_availability_zones" "available" {
  state = "available"
}

module "network" {
  source = "../../modules/network"

  name_prefix        = "${var.project_name}-${var.environment}"
  vpc_cidr           = var.vpc_cidr
  azs                = slice(data.aws_availability_zones.available.names, 0, 2)
  enable_nat_gateway = var.enable_nat_gateway
}
```

## Tests

Les tests de [tests/network.tftest.hcl](tests/network.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis (executables en CI).

```sh
terraform -chdir=modules/network init -backend=false
terraform -chdir=modules/network test
```

Ils couvrent les cles, noms, tags et CIDR des sous-reseaux, la NAT et sa route, l'absence
de route sur la table db, les validations d'entree, et la regression du passage de
`enable_nat_gateway` de `true` a `false` (la route app doit etre supprimee).

## Note : isolation de la table de routage db

La table de routage `<name_prefix>-rt-db` ne contient **aucune route** en dehors de la
route locale du VPC, ajoutee automatiquement par AWS. Les sous-reseaux `db-a` et `db-b`
n'ont donc ni chemin vers l'Internet Gateway ni chemin vers la NAT Gateway.

C'est une isolation par construction : meme si un groupe de securite etait mal configure,
la base RDS ne pourrait ni etre jointe depuis Internet ni initier de connexion sortante.
Elle n'est accessible que depuis l'interieur du VPC, et le module security restreint
ensuite cet acces aux seules instances applicatives.

## Choix : route inline pour public, ressource aws_route pour app

L'argument `route` de `aws_route_table` est traite en mode « attributes as blocks » :
quand aucun bloc `route` n'est ecrit, Terraform conserve les routes existantes au lieu de
les supprimer. Une route conditionnelle ecrite en bloc inline (`dynamic "route"`) ne
disparaitrait donc pas en passant `enable_nat_gateway` de `true` a `false` : la NAT serait
detruite et la route resterait en etat blackhole.

- Table **public** : la route `0.0.0.0/0` vers l'IGW est inconditionnelle et ne sera jamais
  supprimee ; elle reste en bloc inline.
- Table **app** : la route `0.0.0.0/0` vers la NAT est une ressource `aws_route` separee
  (`count = var.enable_nat_gateway ? 1 : 0`), creee et supprimee proprement quand la NAT
  est activee ou desactivee, y compris sur un environnement deja deploye.

Une meme table ne melange jamais routes inline et ressources `aws_route`, ce qui
provoquerait des conflits permanents entre les deux.

## Note : NAT unique

Une NAT unique est un compromis cout/disponibilite assume : si l'AZ de `public-a` tombe,
les instances de l'autre AZ perdent leur acces sortant, mais l'application reste servie.
