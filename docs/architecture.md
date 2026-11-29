# Architecture

Architecture trois tiers, haute disponibilite sur deux zones de disponibilite, deployee par
Terraform dans un compte AWS Academy Learner Lab (region `us-east-1`). Le schema represente
un environnement (dev, test et prod ont le meme assemblage ; seules les tailles changent).

## Schema

```mermaid
flowchart TB
    user(["Utilisateur (Internet)"])

    subgraph aws["AWS us-east-1"]
        s3[("S3 cloud5-env-assets-compte<br/>AES256, TLS obligatoire,<br/>acces public bloque")]
        sm["Secrets Manager<br/>mot de passe maitre RDS"]

        subgraph vpc["VPC cloud5-env-vpc 10.20.0.0/16"]
            igw["Internet Gateway"]

            subgraph aza["AZ a (us-east-1a)"]
                subgraph puba["Public 10.20.1.0/24"]
                    alba["ALB (noeud a)"]
                    nat["NAT Gateway + EIP"]
                end
                subgraph appa["Prive app 10.20.11.0/24"]
                    ec2a["EC2 t3.micro<br/>nginx, IMDSv2"]
                end
                subgraph dba["Prive db 10.20.21.0/24"]
                    rds[("RDS MySQL 8.0<br/>db.t3.micro, chiffree")]
                end
            end

            subgraph azb["AZ b (us-east-1b)"]
                subgraph pubb["Public 10.20.2.0/24"]
                    albb["ALB (noeud b)"]
                end
                subgraph appb["Prive app 10.20.12.0/24"]
                    ec2b["EC2 t3.micro<br/>nginx, IMDSv2"]
                end
                subgraph dbb["Prive db 10.20.22.0/24"]
                    rdsb[("RDS standby<br/>prod uniquement, Multi-AZ")]
                end
            end

            asg{{"Auto Scaling Group<br/>min 2, suivi CPU 60 %"}}
        end
    end

    user -- "HTTP 80 (SG alb : 80, 443)" --> igw
    igw --> alba & albb
    alba & albb -- "HTTP 80 (SG app : depuis SG alb)" --> ec2a & ec2b
    ec2a & ec2b -- "MySQL 3306 (SG db : depuis SG app)" --> rds
    rds -. "replication synchrone (prod)" .-> rdsb
    ec2a & ec2b -- "sortie : dnf, SSM" --> nat
    nat --> igw
    asg -. "lance et remplace" .-> ec2a & ec2b
    rds -. "identifiants" .- sm
    ec2a & ec2b -. "HTTPS (prevu)" .-> s3
```

`env` vaut `dev`, `test` ou `prod`. Le schema place l'instance RDS principale dans l'AZ a
par commodite : en mono-AZ, AWS choisit l'AZ dans le subnet group (us-east-1b lors du
deploiement de dev). Le bucket S3 n'est pas instancie sur le Learner Lab (voir
[Limites](#limites-de-larchitecture)).

## Flux et Security Groups

| Flux | Source | Destination | Port | Regle |
|------|--------|-------------|------|-------|
| Trafic web | Internet (`0.0.0.0/0`) | ALB | TCP 80 et 443 | SG `cloud5-<env>-sg-alb` |
| Repartition | ALB | Instances EC2 | TCP 80 | SG `cloud5-<env>-sg-app` : source = SG alb uniquement |
| Base de donnees | Instances EC2 | RDS | TCP 3306 | SG `cloud5-<env>-sg-db` : source = SG app uniquement, aucune regle sortante |
| Sortie des instances | Instances EC2 | Internet (via NAT) | tous | SG app : sortant tout ; table de routage app vers la NAT |
| Administration | Console AWS | Instances EC2 | aucun port entrant | SSM Session Manager (connexion sortante de l'agent), pas de SSH |

La chaine de Security Groups (Internet -> alb -> app -> db) fait que chaque niveau n'accepte
que le niveau precedent, designe par son Security Group et non par une plage d'adresses.

## Plan d'adressage

| Sous-reseau | AZ a | AZ b | Table de routage | Contenu |
|-------------|------|------|------------------|---------|
| Public | 10.20.1.0/24 | 10.20.2.0/24 | `0.0.0.0/0` -> Internet Gateway | ALB, NAT Gateway |
| Prive app | 10.20.11.0/24 | 10.20.12.0/24 | `0.0.0.0/0` -> NAT Gateway | instances de l'ASG |
| Prive db | 10.20.21.0/24 | 10.20.22.0/24 | **aucune route sortante** (locale seulement) | RDS (subnet group sur les deux AZ) |

## Composants

| Composant | Role | Module |
|-----------|------|--------|
| VPC, subnets, IGW, NAT, tables de routage | reseau trois niveaux sur deux AZ | [network](../modules/network/README.md) |
| Security Groups alb, app, db ; profil d'instance | cascade de filtrage ; identite des instances (`LabInstanceProfile`) | [security](../modules/security/README.md) |
| ALB, target group, listener HTTP | point d'entree unique, health checks, repartition | [load-balancer](../modules/load-balancer/README.md) |
| Launch template, ASG, politique de scaling | instances nginx sur AL2023, auto-reparation, montee en charge | [compute](../modules/compute/README.md) |
| RDS MySQL, DB subnet group | base privee, chiffree, mot de passe dans Secrets Manager | [database](../modules/database/README.md) |
| Bucket S3 applicatif | stockage des ressources de l'application | [storage](../modules/storage/README.md) |

Hors Terraform, crees une fois par compte :

- le bucket d'etat `cloud5-shared-tfstate-<compte>` (versioning, AES256, acces public
  bloque), par [scripts/bootstrap-backend.ps1](../scripts/bootstrap-backend.ps1). Il contient
  un etat par environnement (cle `<env>/terraform.tfstate`), avec verrouillage natif S3
  (`use_lockfile`) ;
- sur le Learner Lab, la configuration de securite du bucket applicatif, par
  [scripts/bootstrap-assets-bucket.ps1](../scripts/bootstrap-assets-bucket.ps1).

## Haute disponibilite

- **ALB** : un noeud par sous-reseau public, donc par AZ.
- **Instances** : l'ASG repartit au moins deux instances sur les deux sous-reseaux app. Une
  instance defaillante (controle EC2 ou health check de l'ALB) est remplacee
  automatiquement (test 6 de [docs/tests.md](tests.md)).
- **Base** : mono-AZ en dev et test (cout), Multi-AZ en prod (`db_multi_az = true`),
  avec une instance de secours synchrone dans la seconde AZ.
- **NAT Gateway** : une seule, dans l'AZ a. La perte de l'AZ a coupe l'acces sortant des
  instances de l'AZ b, sans couper le service web, qui ne depend pas de la NAT. Une NAT par
  AZ doublerait ce poste ([docs/couts.md](couts.md)).

## Environnements

| | dev | test | prod |
|---|---|---|---|
| Instances | t3.micro, 2 a 2 | t3.micro, 2 a 3 | t3.small, 2 a 4 |
| RDS | mono-AZ | mono-AZ | Multi-AZ, snapshot final |
| Protection de l'ALB contre la suppression | non | non | oui |
| Bucket applicatif | non instancie (Learner Lab) | non instancie (Learner Lab) | instancie |
| Deploiement | manuel ou pipeline | pipeline, approbation requise | jamais sur le Learner Lab |

## Limites de l'architecture

- **Meme plage d'adresses dans les trois environnements** : dev, test et prod utilisent tous
  `10.20.0.0/16` et les six sous-reseaux ci-dessus, plan d'adressage impose par le cahier
  des charges. Les VPC et les etats sont independants et aucune interconnexion n'est
  prevue, donc il n'y a pas de conflit. En revanche, **aucun peering VPC, Transit Gateway
  ou VPN entre environnements n'est possible sans re-adressage** : deux plages qui se
  chevauchent ne peuvent pas etre routees entre elles. Pour interconnecter les
  environnements, il faudrait des plages distinctes (par exemple 10.20, 10.21, 10.22) et
  deriver les sous-reseaux de `vpc_cidr` avec `cidrsubnet()`.
- **NAT unique** : voir Haute disponibilite.
- **HTTP seulement** : le port 443 est ouvert sur le SG alb mais aucun listener HTTPS n'est
  deploye, faute de nom de domaine pour un certificat ACM ([docs/securite.md](securite.md)).
- **Bucket applicatif non instancie sur le Learner Lab** : une SCP du lab bloque une lecture
  dont le provider AWS a besoin ([docs/securite.md](securite.md)).
