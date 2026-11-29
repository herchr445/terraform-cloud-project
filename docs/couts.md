# Couts de l'infrastructure

Estimation du cout de l'environnement `dev` tel que deploye a l'etape 11 (37 ressources),
puis cout reel de la demonstration et rapport au credit du Learner Lab.

Hypotheses :

- region `us-east-1`, tarifs a la demande (USD, hors taxes), releves le 2026-11-29 ;
- **fiabilite des tarifs** : aucun tarif n'a ete releve directement dans la liste de prix
  officielle d'AWS (Price List API ou page de tarification pour us-east-1). La colonne
  « Verification » du tableau indique l'origine de chacun. Tous les montants de ce document
  sont donc des **estimations**, a confirmer avec le
  [AWS Pricing Calculator](https://calculator.aws/) avant toute decision ;
- mois = 730 heures ;
- trafic de demonstration negligeable : les couts a l'usage (Go traites par la NAT, LCU de
  l'ALB, transfert sortant) sont mentionnes mais comptes a zero ;
- seules les ressources facturees figurent dans le tableau : VPC, subnets, tables de
  routage, internet gateway, security groups, target group, launch template, ASG et
  politique de scaling sont gratuits.

## Cout de dev, par ressource

| Ressource | Qte | Tarif unitaire | Verification | USD / heure | USD / jour | USD / mois |
|-----------|:---:|----------------|--------------|------------:|-----------:|-----------:|
| NAT Gateway | 1 | 0,045 /h (+ 0,045 /Go traite) | S, O* | 0,0450 | 1,08 | 32,85 |
| IPv4 publique de la NAT (Elastic IP) | 1 | 0,005 /h | S | 0,0050 | 0,12 | 3,65 |
| Application Load Balancer | 1 | 0,0225 /h (+ 0,008 /LCU-h) | S (LCU : N) | 0,0225 | 0,54 | 16,43 |
| IPv4 publiques de l'ALB (une par AZ) | 2 | 0,005 /h | S | 0,0100 | 0,24 | 7,30 |
| EC2 t3.micro (ASG, 2 instances) | 2 | 0,0104 /h | S | 0,0208 | 0,50 | 15,18 |
| EBS gp3 8 Go (volume racine) | 2 | 0,08 /Go-mois | N | 0,0018 | 0,04 | 1,28 |
| RDS MySQL db.t3.micro, mono-AZ | 1 | 0,017 /h | S, divergent | 0,0170 | 0,41 | 12,41 |
| Stockage RDS gp3 20 Go | 1 | 0,115 /Go-mois | N | 0,0032 | 0,08 | 2,30 |
| Secret Secrets Manager (mot de passe RDS) | 1 | 0,40 /mois | N | 0,0005 | 0,01 | 0,40 |
| **Total dev (estimation)** | | | | **0,1258** | **3,02** | **91,80** |

Colonne « Verification » :

- **S** : tarif donne par au moins une source secondaire (calculateur, article), concordant
  avec les autres sources consultees ;
- **O\*** : le meme tarif figure sur la page officielle Amazon VPC pricing, mais dans un
  exemple libelle US East (Ohio), us-east-2, et non us-east-1 ;
- **divergent** : les sources secondaires varient (environ 0,0164 a 0,018 USD/h) ; la
  valeur retenue est une valeur mediane ;
- **N** : non verifie lors de la redaction (valeur usuelle connue, aucune source consultee
  ne la confirme).

Les postes N pesent ensemble moins de 5 % du total : une erreur sur ces tarifs ne change
pas les ordres de grandeur ni les conclusions.

**La NAT Gateway et son adresse IPv4 pesent 40 %** du total (36,50 USD/mois). L'ALB et ses
adresses IPv4 en pesent 26 % (23,73 USD/mois). Le calcul (deux instances t3.micro) ne
represente que 17 %.

Le bucket applicatif S3 (vide, non instancie par Terraform sur ce compte) et le bucket
d'etat Terraform (quelques Ko) coutent moins d'un centime par mois.

### test et prod

- **test** : meme assemblage et memes tailles que dev (`max_size` 3 au lieu de 2, sans
  effet tant que le scaling ne se declenche pas). Environ **91,80 USD/mois**.
- **prod** : deux t3.small (0,0208 /h chacune) et RDS Multi-AZ (instance et stockage
  doubles). Environ **0,167 USD/h, 4,00 USD/jour, 121,70 USD/mois**, en restant a deux
  instances. prod n'est jamais deploye sur le Learner Lab (voir
  [environments/prod/README.md](../environments/prod/README.md)).

## Cout reel de la demonstration

dev a tourne **1 h 19** le 2026-11-29, de 15 h 07 (debut du premier `apply`) a 16 h 26
(fin du `destroy`, capture [C28](captures/C28_destroy.png) ; console vide :
[C29](captures/C29_console_vide.png)).

| Poste | Calcul | USD |
|-------|--------|----:|
| Infrastructure complete pendant 1 h 19 | 0,1258 x 1,32 h | 0,17 |
| Troisieme instance pendant le test de capacite (C26) | quelques minutes de t3.micro | < 0,01 |
| Trafic (NAT, LCU, transfert sortant) | quelques Mo | < 0,01 |
| **Total estime** | | **environ 0,17** |

C'est une majoration legere : les instances et le SG app n'ont existe qu'a partir de
15 h 25, apres le correctif de la seconde passe d'`apply`.

## Rapport au credit de 50 USD du Learner Lab

Le compteur du lab affiche **3,1 USD utilises sur 50** apres la destruction (capture
[C30](captures/C30_credit_restant.png)). Ce montant est cumule depuis l'ouverture du
compte : il inclut les sessions precedentes, pas seulement cette demonstration. Le
compteur n'est pas mis a jour en temps reel, et une partie de la session peut ne pas y
figurer encore.

| Scenario | Cout | Part du credit de 50 USD |
|----------|-----:|-------------------------:|
| Demonstration de 1 h 19 (deployer, tester, detruire) | 0,17 USD | 0,3 % |
| dev allume 8 h | 1,01 USD | 2 % |
| dev allume 24 h | 3,02 USD | 6 % |
| dev allume en continu | 3,02 USD/jour | credit epuise en 16,6 jours |
| dev et test allumes en continu | 6,04 USD/jour | credit epuise en 8,3 jours |
| prod allume en continu | 4,00 USD/jour | credit epuise en 12,5 jours |

Avec les 46,9 USD restants, dev peut tourner environ **370 heures** au total. Le credit
permet donc largement des demonstrations repetees, a condition de **detruire
l'infrastructure apres chaque session**. Un environnement oublie allume pendant deux
semaines suffirait a l'epuiser.

## Leviers d'economie

### 1. Detruire apres chaque session (deja applique)

C'est le levier principal : 0,17 USD pour une demonstration complete, contre 3,02 USD par
jour d'oubli. `skip_final_snapshot = true`, `force_destroy` et l'absence de protection
contre la suppression dans dev rendent `terraform destroy` complet et rapide (C28, C29).

### 2. La NAT Gateway (40 % du cout)

La NAT sert a deux choses : le `user_data` installe nginx depuis les depots au demarrage,
et l'agent SSM joint ses points de terminaison. Les alternatives :

| Option | USD / mois | Contrepartie |
|--------|-----------:|--------------|
| NAT Gateway actuelle (1 seule, AZ a) | 36,50 | point unique de defaillance pour la sortie Internet de l'AZ b |
| Une NAT Gateway par AZ (haute disponibilite) | 73,00 | double le poste, non retenu pour un environnement de demonstration |
| Instance NAT (t3.micro + IPv4) | environ 11 (estimation) | a administrer soi-meme (correctifs, disponibilite, debit limite) |
| `enable_nat_gateway = false` | 0 | les instances n'ont plus d'acces sortant : le `user_data` ne peut plus installer nginx, SSM ne repond plus |
| AMI preconstruite (nginx inclus) + VPC endpoints | 0 a environ 44 | endpoint S3 Gateway gratuit ; les 3 endpoints interface de SSM (ssm, ssmmessages, ec2messages), a environ 0,01 /h par AZ (tarif N), coutent environ 44 USD/mois sur 2 AZ, plus que la NAT |

La variable `enable_nat_gateway` existe deja : l'option zero NAT ne demande qu'une AMI
contenant nginx, si l'on renonce a SSM. Avec SSM, les endpoints interface coutent plus cher
que la NAT : c'est pourquoi une NAT unique a ete retenue.

### 3. Autres leviers

- **ASG a une instance en dev** (`min_size = 1`) : -7,59 USD/mois, mais il n'y a plus de
  repartition entre deux AZ a demontrer.
- **Base RDS arretee entre deux sessions** (`aws rds stop-db-instance`, 7 jours au plus) :
  le stockage reste facture, l'instance non. Moins utile ici, ou tout est detruit.
- **Ne pas laisser test allume en meme temps que dev** : test sert a valider le pipeline,
  il n'a pas vocation a tourner en continu.
- **Instances reservees ou Savings Plans** : sans objet sur un compte de lab temporaire,
  mais ce serait le premier levier en production (remise de l'ordre de 30 a 40 % sur EC2
  et RDS pour un engagement d'un an, ordre de grandeur non verifie).
- **Instances Graviton (t4g)**, moins cheres a performance egale : exclues ici, le Learner
  Lab n'autorise que t2.micro, t3.micro et t3.small.

## Sources

Consultees le 2026-11-29. Les pages officielles AWS sont citees comme references, mais les
tarifs us-east-1 du tableau n'y ont pas ete releves directement (voir la colonne
« Verification »).

Pages de tarification officielles AWS :

- [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/) : NAT Gateway, adresses IPv4
- [Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)
- [Amazon RDS for MySQL pricing](https://aws.amazon.com/rds/mysql/pricing/)

Sources secondaires :

- [Holori, t3.micro us-east-1](https://calculator.holori.com/aws/ec2/t3.micro)
- [Bytebase, db.t3.micro](https://www.bytebase.com/dbcost/rds/instance/db.t3.micro/)
- [computingforgeeks, couts AWS](https://computingforgeeks.com/aws-costs-explained-real-numbers/)
- [encore.dev, cout de la NAT Gateway](https://encore.dev/articles/aws-nat-gateway-cost)

**Pour un chiffrage engageant, verifier chaque poste avec le
[AWS Pricing Calculator](https://calculator.aws/).**
