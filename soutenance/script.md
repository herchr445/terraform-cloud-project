# Script de soutenance

Texte a dire pour chaque diapositive de `soutenance.pptx`. Il reprend les notes du
presentateur (generees par `generer_presentation.py`), une section par diapositive.

## Diapositive 1 : Titre

Bonjour. Je vais vous présenter une plateforme web trois tiers, décrite entièrement en Terraform, déployée sur AWS et pilotée par un pipeline GitHub Actions. Plutôt que de suivre le plan du rapport, je vais raconter le projet : le problème, les choix de conception, ce que j'ai prouvé, ce qui a cassé, ce que ça coûte, et ce que je changerais. Tout ce que je montre est dans le dépôt, que vous pouvez consulter à l'adresse affichée.

## Diapositive 2 : Le projet en quatre chiffres

Quatre chiffres résument le projet. Six modules, parce que chaque brique, réseau, sécurité, équilibreur, calcul, base et stockage, a son propre code, sa documentation et ses tests. Trois environnements, mais un seul code : c'est la décision qui structure tout, j'y reviendrai. Quarante-sept tests qui tournent dans le pipeline sans jamais toucher à AWS. Et dix-sept centimes : c'est ce qu'a coûté une démonstration complète, parce que l'infrastructure est détruite dès qu'elle a servi.

## Diapositive 3 : Le besoin et les contraintes

Le besoin est classique : un équilibreur de charge public, des instances privées derrière lui, et une base de données que rien ne peut joindre depuis Internet. Ce qui l'est moins, c'est l'environnement. Le compte AWS Academy interdit de créer le moindre rôle IAM : le rôle LabRole est imposé, et le pipeline ne peut pas utiliser OIDC. Il refuse les volumes EBS racine chiffrés : un volume chiffré provoque Client.InternalError. Et une politique de l'organisation, une SCP, interdit s3:GetBucketObjectLockConfiguration, une lecture dont Terraform a besoin pour gérer un bucket. Enfin, le crédit est de cinquante dollars : l'infrastructure est détruite après chaque session. Aucune de ces contraintes n'a été contournée : chacune est documentée, avec sa compensation et ce qui changerait sur un compte standard.

## Diapositive 4 : Architecture cible

Voici le schéma, le même que dans le rapport, généré à partir du même code. Trois niveaux sur deux zones : public, application, base de données, chacun avec sa propre table de routage. C'est le routage qui isole la base, pas seulement les pare-feux. Seul l'équilibreur est public ; la base n'a aucune route sortante. Il n'y a qu'une NAT, un arbitrage de coût assumé : si sa zone tombe, les instances de l'autre zone perdent leur accès sortant, mais le site continue de répondre.

## Diapositive 5 : La décision qui structure tout

C'est la décision dont tout le reste découle. Les trois environnements partagent exactement le même code : la production exécute donc ce qui a été validé en développement, pas une copie qui aurait divergé. Toute différence passe par une variable, et un script fait échouer le pipeline si un fichier diverge d'un environnement à l'autre. La production n'a jamais été déployée, faute de crédit, mais elle est validée et planifiée à chaque exécution.

## Diapositive 6 : L'état Terraform

L'état est séparé par environnement : un backend S3 partagé, avec une clé par environnement, dev/, test/ et prod/terraform.tfstate. Un destroy sur dev ne peut donc pas toucher prod. Le verrouillage utilise la fonction native de S3, apparue avec Terraform 1.11 : use_lockfile crée un objet .tflock, ce qui évite une table DynamoDB. Le pipeline ajoute une protection : jamais deux apply simultanés sur un même environnement. Le bucket est versionné, chiffré et fermé au public : un état écrasé reste récupérable. Il est créé hors Terraform, par le script bootstrap-backend.ps1, une fois par compte, parce que Terraform ne peut pas créer le bucket de son propre état : il doit exister avant le premier init, et un destroy qui le supprimerait effacerait l'état de tous les environnements.

## Diapositive 7 : La cascade de sécurité

C'est l'affirmation centrale du volet sécurité : chaque étage n'accepte que l'étage précédent, désigné par son Security Group, jamais par une plage d'adresses. La seule règle entrante du SG app a pour source sg-0c4f84d2ec144dc16 : c'est l'identifiant du Security Group de l'ALB, que l'on retrouve dans la console des load balancers. Une adresse IP connue ne suffit donc pas pour atteindre une instance. Étage par étage : les instances n'acceptent que le port 80 depuis le SG de l'ALB ; la base n'accepte que le port 3306, avec pour source le SG app. La base n'a aucune règle sortante et aucune route vers Internet, et aucun Security Group n'a de règle SSH. Le port 443 est ouvert pour respecter l'architecture demandée, mais aucun listener HTTPS n'existe, faute de nom de domaine pour un certificat.

## Diapositive 8 : Ce qui est prouvé, ce qui ne l'est pas

Cette diapositive est volontairement inconfortable. À gauche, ce que j'ai prouvé par une capture ou une commande sur l'infrastructure réelle : la cascade de Security Groups sur les captures C20a et C20b, l'absence d'accès SSH sur C20a, la base injoignable sur C27, le chiffrement, et l'absence de secret dans Git. À droite, ce que je n'ai pas démontré. Je n'ai jamais ouvert de session SSM : l'accès administratif est une affirmation de conception, seule l'absence de SSH est prouvée. La politique de scaling par CPU existe, mais aucune charge ne l'a déclenchée, et le volume racine n'est pas chiffré parce que le lab le refuse ; les données, elles, le sont. Pour le prouver : ouvrir une session SSM depuis la console, capture à l'appui ; générer une charge contrôlée ; passer encrypt_root_volume à true sur un compte AWS standard.

## Diapositive 9 : Le pipeline

Trois jobs : les tests des six modules, sans identifiant, puis validate sur dev, test et prod, puis apply. Pour chaque environnement, il vérifie le format, refuse toute ressource IAM, vérifie que les trois environnements sont identiques, puis calcule le plan, publié en artefact et commenté sur la pull request. Le déploiement n'est jamais automatique : il faut un déclenchement manuel, et pour test et prod, l'approbation d'un relecteur via les environments GitHub. Une limite assumée : le job apply recalcule son plan au lieu d'appliquer celui qui a été relu. En local, en revanche, j'ai bien appliqué le plan relu tel quel.

## Diapositive 10 : La qualité du code

Les quarante-sept tests simulent le provider AWS : ils vérifient la logique de chaque module sans identifiant et sans rien créer, et ils tournent avant toute action réelle. L'encadré mérite une précision. Ce piège a été repéré à la relecture du module réseau, puis corrigé. Le test de non-régression a été écrit après la correction, pour verrouiller le comportement. Si l'on me demande pourquoi : c'est un comportement documenté de Terraform, l'argument route étant en mode attributes as blocks. Si vous me demandez si un test a détecté un bug, la réponse honnête est non : ces tests protègent contre une régression, ils n'ont rien découvert.

## Diapositive 11 : Les neuf tests obligatoires

Les neuf tests du cahier des charges ont tous donné le résultat attendu. Deux nuances. Au test 6, c'est le contrôle de santé EC2 de l'Auto Scaling Group qui a détecté l'instance arrêtée, avant le target group ; pendant ce temps, l'autre zone a servi seule le trafic. Au test 7, la capacité a été modifiée à la main, comme le demande le cahier des charges : il valide l'ajustement du nombre d'instances, pas le déclenchement par la CPU. Les quarante-quatre ressources du plan sont devenues trente-sept, parce que le module de stockage a dû être désactivé ; c'est la diapositive suivante.

## Diapositive 12 : Quand ça casse

Trois problèmes réels, dont un seul connu d'avance : sur le lab, un volume racine chiffré empêche toute instance de démarrer : elles sont terminées aussitôt avec Client.InternalError. Son chiffrement est donc désactivé par défaut, encrypt_root_volume vaut false, et le chiffrement est maintenu sur RDS, S3 et l'état. Les deux autres sont apparus au premier déploiement. AWS a refusé une apostrophe dans la description d'un Security Group : CreateSecurityGroup a échoué au premier apply, ce que les tests simulés ne vérifiaient pas. La description est corrigée, et le test de non-régression descriptions_charset le vérifie maintenant. Le plus intéressant est le troisième : une politique du lab interdit une lecture que Terraform fait sur chaque bucket, si bien que tout plan échoue en AccessDenied dès que le bucket existe. J'ai sorti le bucket de l'état sans le supprimer, et un script lui applique les mêmes protections que le module.

## Diapositive 13 : Ce que ça coûte

Allumé en continu, dev coûterait environ trois dollars par jour, quatre-vingt-douze par mois. La démonstration complète, une heure dix-neuf, a coûté environ dix-sept centimes. Le premier poste n'est pas le calcul mais la NAT Gateway : avec son adresse IPv4, elle pèse quarante pour cent du total. La remplacer par des points de terminaison SSM coûterait davantage. Ces montants sont des estimations : aucun tarif n'a été relevé directement dans la grille officielle d'AWS, et je l'indique dans le rapport.

## Diapositive 14 : Limites assumées et perspectives

Chaque limite à gauche a sa perspective en face. La plus importante pour moi est la première : aujourd'hui, ce qui est appliqué peut différer de ce qui a été relu. La correction consiste à faire appliquer le plan enregistré, en acceptant qu'il devienne invalide si l'état change entre les deux jobs. Les autres limites viennent surtout du lab : sur un compte AWS standard, un rôle dédié, l'identité fédérée et le chiffrement du volume racine s'activent sans réécrire le code. Deux limites de plus, que je ne détaille pas à l'écran : une seule NAT, et la même plage d'adresses dans tous les environnements. Les perspectives correspondantes sont une NAT par zone, et des sous-réseaux calculés par cidrsubnet().

## Diapositive 15 : Merci / Questions

Merci de votre attention. Le dépôt contient le code, la documentation, le rapport et toutes les captures citées. Je suis prêt à répondre à vos questions, y compris sur ce qui n'a pas été démontré.
