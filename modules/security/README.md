# Module security

Porte les trois Security Groups de l'architecture, chaines en cascade stricte, et
l'identite IAM des instances (profil existant `LabInstanceProfile`).

## Cascade des Security Groups

```
            Internet (allowed_http_cidrs, defaut 0.0.0.0/0)
                              |
                              |  TCP 80, 443
                              v
                 +--------------------------+
                 |  SG alb  <prefix>-sg-alb |   sortant : tout
                 +--------------------------+
                              |
                              |  TCP 80, source = SG alb uniquement
                              v
                 +--------------------------+
                 |  SG app  <prefix>-sg-app |   sortant : tout
                 +--------------------------+   aucun SSH (acces via SSM)
                              |
                              |  TCP db_port (3306), source = SG app uniquement
                              v
                 +--------------------------+
                 |  SG db   <prefix>-sg-db  |   sortant : aucun
                 +--------------------------+
```

- Les SG app et db n'acceptent **aucune** source CIDR : seul le SG de l'etage precedent
  peut les joindre. Une instance ou une base ne peut donc pas etre exposee par erreur.
- **Pas de SSH** sur le SG app : l'acces administratif passe par AWS Systems Manager
  Session Manager (connexion sortante de l'agent SSM, ni port entrant ni cle SSH). C'est ce
  qui rend l'acces administratif limite (aucun port ouvert) et justifie (sessions tracees
  par IAM et CloudTrail).
- **Aucune regle sortante** sur le SG db : les Security Groups sont stateful, les reponses
  aux requetes autorisees repartent sans regle egress, et la base n'a aucune raison
  d'initier de connexion. Le resource `aws_security_group` supprime a la creation la regle
  sortante « tout autoriser » qu'AWS ajoute par defaut.
- Les regles sont des ressources `aws_vpc_security_group_ingress_rule` /
  `aws_vpc_security_group_egress_rule` separees, et non des blocs inline : les groupes se
  referencent sans dependance circulaire et chaque regle porte sa propre description.

## Port 443 ouvert sans listener HTTPS : choix assume

Le SG alb autorise TCP 443 depuis `allowed_http_cidrs`, mais **aucun listener HTTPS n'est
deploye** sur l'ALB. Ce n'est pas un oubli :

- le cahier des charges exige que le Load Balancer accepte HTTP **et** HTTPS depuis
  Internet ; la regle 443 est conservee pour rester conforme a l'architecture demandee ;
- un listener HTTPS exige un certificat ACM, dont l'emission suppose un nom de domaine
  valide (validation DNS ou e-mail). Le Learner Lab ne fournit aucun domaine, le certificat
  ne peut donc pas etre emis.

Consequence : le port 443 est autorise par le SG mais rien n'y ecoute ; une connexion y est
refusee par l'ALB. Le jour ou un domaine est disponible, il suffit d'ajouter le certificat
ACM et le listener HTTPS dans le module load-balancer, sans toucher a ce SG.

## Entrees

| Nom                  | Type           | Defaut          | Description |
|----------------------|----------------|-----------------|-------------|
| `name_prefix`        | `string`       | aucun (requis)  | Prefixe `<projet>-<environnement>`, ex : `cloud5-dev`. |
| `vpc_id`             | `string`       | aucun (requis)  | VPC cible (sortie `vpc_id` du module network). |
| `allowed_http_cidrs` | `list(string)` | `["0.0.0.0/0"]` | CIDR IPv4 autorises sur l'ALB en 80 et 443 (au moins un). |
| `db_port`            | `number`       | `3306`          | Port TCP de la base, entre 1 et 65535. |

## Sorties

| Nom                     | Description |
|-------------------------|-------------|
| `alb_security_group_id` | Id du SG de l'ALB. |
| `app_security_group_id` | Id du SG des instances applicatives. |
| `db_security_group_id`  | Id du SG de la base de donnees. |
| `instance_profile_name` | Nom du profil d'instance a attacher (`LabInstanceProfile`). |

## Exemple d'appel

```hcl
module "security" {
  source = "../../modules/security"

  name_prefix = "${var.project_name}-${var.environment}"
  vpc_id      = module.network.vpc_id
}
```

## Identite des instances : LabInstanceProfile

Les Service Control Policies du Learner Lab AWS Academy interdisent de creer des roles et
des policies IAM. Le module ne declare donc **aucune** ressource `aws_iam_role`,
`aws_iam_policy` ou `aws_iam_instance_profile` : il lit le profil existant
`LabInstanceProfile` (role `LabRole`) via un data source `aws_iam_instance_profile` et en
expose le nom, que le module compute attachera aux instances.

C'est un ecart assume au principe du moindre privilege, impose par l'environnement
pedagogique : `LabRole` est large. En production, on creerait un role dedie, limite par
exemple a `AmazonSSMManagedInstanceCore` et a la lecture du seul secret RDS, avec son
propre profil d'instance.

## Tests

Les tests de [tests/security.tftest.hcl](tests/security.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis.

```sh
terraform -chdir=modules/security init -backend=false
terraform -chdir=modules/security test
```

Ils verifient la cascade (source du SG app = SG alb, source du SG db = SG app), l'absence
de toute source CIDR sur les SG app et db, les regles de l'ALB, le port DB, le profil
`LabInstanceProfile` et les validations d'entree.

Un test Terraform ne peut pas enumerer les ressources par type. L'absence de ressource IAM
dans tous les modules se verifie donc statiquement par
[scripts/check-no-iam.sh](../../scripts/check-no-iam.sh) (code 0 si aucune ressource
`aws_iam_*`, code 1 sinon) :

```sh
bash scripts/check-no-iam.sh
```
