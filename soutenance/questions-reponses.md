# Soutenance : questions probables du jury

Reponses courtes, tirees du rapport et du depot. Chaque reponse renvoie a la section du
rapport ou au fichier qui la justifie.

## 1. Pourquoi une seule NAT Gateway ?

Par arbitrage de cout. La NAT et son adresse IPv4 representent deja 40 % du cout de dev
(36,50 USD par mois sur 91,80). Une NAT par zone doublerait ce poste. Consequence assumee :
si l'AZ a tombe, les instances de l'AZ b perdent leur acces sortant, mais le site continue
de repondre, car le trafic web ne passe pas par la NAT. En production, je mettrais une NAT
par zone. (Rapport, sections 2 et 8.)

## 2. Pourquoi le volume racine n'est-il pas chiffre, alors que tout le reste l'est ?

Parce que le Learner Lab le refuse : une instance dont le volume racine est chiffre est
terminee aussitot avec `Client.InternalError`, et l'ASG relancerait des instances en boucle.
`encrypt_root_volume` vaut donc `false` par defaut. Ce volume ne contient que le systeme et
nginx, recrees a l'identique a chaque lancement. Les donnees sensibles sont chiffrees
ailleurs : RDS, S3 et l'etat Terraform. Sur un compte standard, passer la variable a `true`
suffit. (Section 5, point 7.)

## 3. Au test 6, qui a detecte la panne : le controle EC2 ou le target group ?

Le controle EC2 de l'Auto Scaling Group. L'historique de l'ASG (C25) donne comme cause
« an EC2 health check indicating it has been terminated or stopped ». L'ASG est en
`health_check_type = ELB`, qui combine les deux controles ; pour une instance arretee, c'est
le controle EC2 qui a reagi. Le delai entre l'arret et la detection n'apparait sur aucune
capture : je ne le chiffre pas. (Section 7, test 6.)

## 4. Ou est le mot de passe de la base ?

Dans AWS Secrets Manager, et nulle part ailleurs. Avec `manage_master_user_password = true`,
RDS genere le mot de passe et le stocke dans un secret chiffre. Il n'apparait ni dans le
code, ni dans une variable, ni dans l'etat Terraform ; le module n'expose que l'ARN du
secret. La console RDS montre l'ARN du secret (C17a). (Sections 3 et 5.)

## 5. Pourquoi le bucket applicatif n'est-il pas gere par Terraform ?

Une SCP du Learner Lab interdit `s3:GetBucketObjectLockConfiguration`, que le provider AWS
appelle a chaque lecture d'un `aws_s3_bucket`. Des que le bucket existe, tout `plan` echoue.
Le module storage est donc livre et teste, mais desactive (`enable_assets_bucket = false`).
Le bucket deja cree a ete sorti de l'etat sans etre supprime, et
`bootstrap-assets-bucket.ps1` lui applique les memes protections que le module. C'est le
meme modele que le bucket d'etat, deja cree hors Terraform. (Section 5.)

## 6. Avez-vous teste la politique de scaling par CPU ?

Non. Elle est deployee (suivi de cible a 60 % de CPU), mais aucune charge ne l'a declenchee.
Le test 7 du cahier des charges demande de « modifier temporairement la capacite » : j'ai
porte la capacite a 3 a la main, et l'ASG a lance une troisieme instance saine. Ce test
valide l'ajustement du nombre d'instances, pas le declenchement automatique. (Section 7,
test 7.)

## 7. Avez-vous ouvert une session SSM ?

Non. Aucune session n'a ete ouverte pendant la demonstration. Ce qui est prouve, c'est
l'absence d'acces SSH : aucune paire de cles, aucune regle sur le port 22 (C20a). L'acces
par Session Manager reste une affirmation de conception, non verifiee. La procedure de
verification est ecrite dans `docs/tests.md`. (Section 5, point 5.)

## 8. Pourquoi les fichiers .terraform.lock.hcl sont-ils versionnes ?

C'est la pratique recommandee par HashiCorp. Ces fichiers figent la version et les
empreintes du provider AWS (5.100.0) : le pipeline et le poste local installent exactement le
meme provider. Ils ne contiennent aucun secret. Le controle de proprete du depot vise le
repertoire `.terraform/`, les fichiers d'etat, les `.tfvars` reels et les plans, pas ces
fichiers. (README, section « Proprete du depot ».)

## 9. Garantissez-vous que ce qui est applique est ce qui a ete revu ?

En local, oui : j'ai applique le plan relu avec `terraform apply tfplan`. Dans le pipeline,
non : le job `apply` recalcule le plan au lieu d'appliquer l'artefact relu. Ce qui est
applique peut donc differer de ce qui a ete revu, par exemple si une nouvelle AMI est publiee
entre les deux jobs. La correction consiste a publier le fichier `tfplan` et a le faire
appliquer tel quel, en acceptant qu'il devienne invalide si l'etat change entre les deux
jobs. (Section 6 et section 10.)

## 10. Pourquoi prod n'a-t-il jamais ete deploye ?

Faute de credit. prod est dimensionne comme une vraie production (t3.small, base Multi-AZ,
environ 4 USD par jour) ; le deployer aurait consomme le credit necessaire a dev et a test.
Il reste complet et verifie : `init`, `validate` et `plan` passent a chaque execution du
pipeline, avec le meme code que dev. La protection de son environment GitHub garantit
qu'aucun apply ne peut demarrer sans une approbation, jamais donnee. (Sections 4 et 6.)
