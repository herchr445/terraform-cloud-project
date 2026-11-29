# Tests obligatoires

Les neuf tests du cahier des charges (section 22), executes le 2026-11-29 sur
l'environnement `dev` (compte Learner Lab, region us-east-1). Les captures sont dans
[docs/captures/](captures/).

Les tests 1 a 3 sont des controles de qualite du code. Les tests 4 a 9 portent sur
l'infrastructure deployee.

## Tableau de synthese

| # | Test | Procedure | Resultat attendu | Resultat obtenu | Capture |
|---|------|-----------|------------------|-----------------|---------|
| 1 | Format | terraform fmt -check -recursive | Aucune difference | Aucune difference, code retour 0 | C04 |
| 2 | Validation | terraform validate | Success | `Success! The configuration is valid.` | C05 |
| 3 | Plan | terraform plan | Plan sans erreur | Plan sans erreur : `44 to add, 0 to change, 0 to destroy` | C06 |
| 4 | Acces Web | Ouvrir l'URL de l'ALB | Page disponible | Page servie en HTTP par l'ALB, avec environnement, hostname, instance et AZ | C19 |
| 5 | Repartition | Actualiser plusieurs fois | Plusieurs hotes observes | Deux hotes en alternance, un par AZ | C22a, C22b |
| 6 | Panne | Arreter une instance | Service toujours disponible | Service maintenu par l'instance de l'autre AZ ; instance arretee remplacee automatiquement par l'ASG | C23, C24, C25 |
| 7 | Auto Scaling | Modifier temporairement la capacite | Nombre d'instances adapte | Capacite portee a 3 : troisieme instance lancee, InService et Healthy | C26 |
| 8 | Securite DB | Tester depuis Internet | Acces refuse | Connexion TCP 3306 impossible (`TcpTestSucceeded : False`) | C27 |
| 9 | Destruction | terraform destroy | Ressources supprimees | `Destroy complete! Resources: 37 destroyed.` ; aucune instance, aucun ALB, aucune base, aucune NAT | C28, C29 |

Les neuf tests sont conformes au resultat attendu. Pour le test 7, le perimetre exact est
precise plus bas : il ne valide pas le declenchement automatique du scaling par la CPU.

## Detail des tests

### 1. Format

- **Procedure** : `terraform -chdir=environments/dev fmt -check -recursive`, puis lecture
  du code retour.
- **Resultat obtenu** : aucune sortie, code retour 0 ([C04](captures/C04_fmt.png)).
- **Complement** : la capture couvre `environments/dev`. Le meme controle lance a la racine
  du depot (`terraform fmt -check -recursive`, qui couvre aussi `modules/` et les trois
  environnements) renvoie lui aussi 0. Le pipeline CI l'execute a la racine a chaque
  push et pull request ([docs/ci-cd.md](ci-cd.md)).

### 2. Validation

- **Procedure** : `terraform -chdir=environments/dev validate`.
- **Resultat obtenu** : `Success! The configuration is valid.`
  ([C05](captures/C05_validate.png)). Le pipeline CI valide aussi test et prod.

### 3. Plan

- **Procedure** : `terraform -chdir=environments/dev plan -out=tfplan`.
- **Resultat obtenu** : `Plan: 44 to add, 0 to change, 0 to destroy.`, plan enregistre
  dans `tfplan`, sans erreur ([C06](captures/C06_plan.png)).
- **Complement** : 44 ressources, dont les 7 du module storage. Au premier `apply`, une
  SCP du Learner Lab a empeche le provider de relire le bucket S3
  (`s3:GetBucketObjectLockConfiguration`). Le module storage a donc ete desactive dans
  dev et test (`enable_assets_bucket = false`). Le deploiement effectif compte
  **37 ressources** (44 - 7), comme le confirme le test 9.

### 4. Acces Web

- **Procedure** : ouvrir `http://<dns-alb>`, l'output `alb_url` de Terraform.
- **Resultat obtenu** : page « Terraform Cloud Project » servie par nginx a travers l'ALB.
  Elle affiche l'environnement (`dev`), le hostname, l'id de l'instance et sa zone
  ([C19](captures/C19_page_web.png)).

### 5. Repartition

- **Procedure** : actualiser la page plusieurs fois.
- **Resultat obtenu** : deux hotes distincts repondent en alternance
  ([C22a](captures/C22a_hostname_1.png), [C22b](captures/C22b_hostname_2.png)) :

  | Hostname | Instance | AZ |
  |----------|----------|----|
  | `ip-10-20-12-8.ec2.internal` | `i-08d29a8749cf1df96` | us-east-1b |
  | `ip-10-20-11-208.ec2.internal` | `i-03a2adebc3ef3fafe` | us-east-1a |

  Une serie de six requetes en ligne de commande a donne la meme alternance stricte
  (round robin de l'ALB).

### 6. Panne

- **Procedure** : arreter une instance depuis la console EC2 (*Instance state > Stop
  instance*). Ni commande Terraform, ni generation de charge.
- **Resultat obtenu** :
  1. **Remplacement par l'ASG** ([C25](captures/C25_asg_remplacement.png), historique
     d'activite de l'ASG) :
     - a 15:08:57 UTC, l'instance arretee `i-08d29a8749cf1df96` est retiree du service.
       Cause indiquee par AWS : *« in response to an EC2 health check indicating it has
       been terminated or stopped »*. L'ASG est en `health_check_type = ELB`, mode qui
       combine les controles EC2 et ceux du target group ; c'est ici le controle EC2 qui
       a detecte l'arret ;
     - deux secondes plus tard, l'ASG lance l'instance de remplacement
       `i-0fdab808b8b1422fd` (*« launched in response to an unhealthy instance needing to
       be replaced »*).
  2. **Continuite de service** ([C23](captures/C23_cible_unhealthy.png)) : pendant
     l'incident, le target group compte une cible `Healthy` (`i-03a2adebc3ef3fafe`,
     us-east-1a) et une cible `Unhealthy` (*Health checks failed*). La cible `Unhealthy`
     est l'instance de remplacement `i-0fdab808b8b1422fd`, encore en cours
     d'initialisation. L'ALB n'envoie le trafic qu'aux cibles saines : l'instance de
     l'AZ a a servi seule les requetes.
  3. **Retour a la normale** ([C24](captures/C24_service_continu.png)) : la page est
     servie par l'instance de remplacement `i-0fdab808b8b1422fd`
     (`ip-10-20-12-249`, us-east-1b). Le service est revenu a deux cibles saines, une
     par AZ.
- **Conclusion** : le service est reste disponible pendant toute la panne, et la capacite
  nominale de deux instances a ete restauree sans intervention.
- **Limite** : le delai entre l'arret et la detection n'apparait sur aucune capture.

### 7. Auto Scaling

- **Procedure** : dans la console, sur l'Auto Scaling Group, porter temporairement
  `max_size` et `desired_capacity` a 3, puis les remettre a 2 apres l'observation.
- **Resultat obtenu** ([C26](captures/C26_auto_scaling.png)) : capacite desiree 3, limites
  2 a 3. L'ASG lance une troisieme instance (`i-099cf3f5faddb530c`). Les trois instances
  sont `InService` et `Healthy`, reparties sur les deux AZ.
- **Perimetre du test, a lire explicitement** :
  - ce test valide la **capacite de l'ASG a ajuster le nombre d'instances** a une
    capacite demandee : lancement, enregistrement dans le target group, mise en service ;
  - il **ne valide pas le declenchement automatique par la CPU**. La politique de suivi
    de cible (`ASGAverageCPUUtilization`, cible 60 %) est bien deployee (module compute),
    mais **elle n'a pas ete declenchee pendant les tests** : aucune charge CPU artificielle
    n'a ete generee ;
  - c'est la procedure demandee par le cahier des charges : « Modifier temporairement la
    capacite ».
- **Remarque** : la modification manuelle n'a pas laisse d'ecart avec Terraform. Les
  valeurs ont ete remises a 2, comme dans `terraform.tfvars`, et le code ne fixe pas
  `desired_capacity` (`null`), pour ne pas contredire la politique de scaling.

### 8. Securite DB

- **Procedure** : depuis le poste de travail, sur Internet, recuperer l'endpoint de la
  base (`terraform output -raw db_endpoint`), puis
  `Test-NetConnection <endpoint> -Port 3306`.
- **Resultat obtenu** ([C27](captures/C27_db_inaccessible.png)) :
  - l'endpoint se resout en adresse **privee** (`10.20.22.19`, subnet db) ;
  - `TcpTestSucceeded : False` : acces refuse depuis Internet.
- **Mesures qui produisent ce resultat** : `publicly_accessible = false`, subnets db sans
  route sortante, security group db qui n'accepte le port 3306 que depuis le SG app.

### 9. Destruction

- **Procedure** : `terraform -chdir=environments/dev destroy`, puis verification par la
  CLI.
- **Resultat obtenu** :
  - `Destroy complete! Resources: 37 destroyed.` ([C28](captures/C28_destroy.png)) ;
  - verification ([C29](captures/C29_console_vide.png)) : aucune instance en cours
    d'execution taguee `Project=cloud5`, aucun load balancer, aucune base RDS, aucune NAT
    Gateway `available`.
- **Hors perimetre de Terraform, conserves volontairement** :
  - le bucket d'etat `cloud5-shared-tfstate-958052550307`
    ([scripts/bootstrap-backend.ps1](../scripts/bootstrap-backend.ps1)) ;
  - le bucket applicatif `cloud5-dev-assets-958052550307`, sorti de l'etat
    (`terraform state rm`) et securise par
    [scripts/bootstrap-assets-bucket.ps1](../scripts/bootstrap-assets-bucket.ps1).
  Leurs couts sont negligeables ([docs/couts.md](couts.md)).

## A refaire en repetition

Les captures C23 et C24 sont conservees telles quelles : la chaine de preuve du test 6
reste complete. C23 montre qu'une cible etait saine pendant l'incident, C25 la terminaison
et le relancement par l'ASG, C24 le service disponible. Le test n'a pas ete rejoue
aussitot : il aurait fallu redeployer les 37 ressources (environ 8 minutes d'apply) et
payer une nouvelle facturation.

Elles seront refaites lors du deploiement de repetition avant la soutenance, pour montrer
l'instance arretee elle-meme en `Unhealthy` et le service servi par une seule instance :

1. Ouvrir deux onglets : le target group (onglet *Targets*) et la page web de l'ALB.
2. Ouvrir la vue du target group **avant** d'arreter l'instance, et noter l'id de
   l'instance a arreter.
3. Arreter l'instance depuis la console EC2 (*Instance state > Stop instance*).
4. Rafraichir la vue du target group toutes les 15 s, jusqu'a voir **l'instance arretee
   elle-meme** en `Unhealthy`. **Capturer** : nouvelle C23.
5. Dans l'autre onglet, rafraichir la page web plusieurs fois **pendant qu'une seule
   instance repond** : le meme hostname, celui de l'autre AZ, revient a chaque fois.
   **Capturer** : nouvelle C24.
6. Laisser l'ASG remplacer l'instance, puis capturer l'historique d'activite (C25) et le
   retour a deux cibles `Healthy`.

L'ASG peut terminer l'instance arretee avant que le target group ne l'affiche en
`Unhealthy` : c'est le controle EC2 qui detecte un arret (voir le test 6). Il faut donc
rafraichir des l'arret. Si la cible passe directement en `Draining` ou disparait de la
liste, capturer cet etat et l'historique d'activite de l'ASG avec son horodatage.

### Acces administratif par SSM Session Manager (capture C31)

Ce test prouve l'exigence « l'acces administratif doit etre limite et justifie » : une
session d'administration ouverte sur une instance, **sans aucune regle SSH entrante**. Il
n'a pas ete execute pendant la demonstration du 2026-11-29.

1. Console EC2 > *Instances* > selectionner une instance `cloud5-dev-app` > **Connect** >
   onglet **Session Manager** > **Connect**.
2. Dans le terminal du navigateur, executer `hostname` (et eventuellement `whoami`,
   `systemctl is-active nginx`).
3. Ouvrir a cote la vue du SG `cloud5-dev-sg-app`, onglet *Inbound rules* : une seule
   regle (HTTP 80 depuis le SG alb), **aucune regle sur le port 22**.
4. **Capturer les deux vues ensemble** : C31.
5. Fermer la session (*Terminate*).

**Si la session echoue, ne pas forcer** : ne pas ouvrir le port 22, ne pas modifier le SG
ni le profil d'instance. Relever le message d'erreur, puis identifier la cause :

| Symptome | Cause probable |
|----------|----------------|
| onglet Session Manager grise, instance absente de *Fleet Manager* | agent SSM non enregistre : pas de sortie Internet (NAT) ou permissions manquantes |
| `TargetNotConnected` | agent injoignable (NAT, table de routage app) |
| `AccessDenied` sur `ssm:StartSession` | permission refusee au compte de lab ou au `LabRole` |

Puis documenter l'echec et sa cause dans [docs/securite.md](securite.md) (section 5) a la
place de l'affirmation actuelle. Une limite constatee vaut mieux qu'une affirmation non
verifiee.
