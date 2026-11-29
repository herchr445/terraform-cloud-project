# Module load-balancer

Cree l'Application Load Balancer public de l'architecture :

- `aws_lb` de type `application`, expose sur Internet (`internal = false`), place dans les
  sous-reseaux publics (au moins 2 AZ) et protege par le SG alb du module security ;
- `aws_lb_target_group` HTTP 80, cibles de type `instance` (rattachees par l'Auto Scaling
  Group du module compute), avec health check ;
- `aws_lb_listener` HTTP 80 dont l'action par defaut transmet au target group.

Aucun listener HTTPS n'est deploye : un certificat ACM exige un nom de domaine,
indisponible sur le Learner Lab (justification complete dans le README du module security,
section « Port 443 »).

## Entrees

| Nom                   | Type           | Defaut         | Description |
|-----------------------|----------------|----------------|-------------|
| `name_prefix`         | `string`       | aucun (requis) | Prefixe `<projet>-<environnement>`, 24 caracteres max. |
| `vpc_id`              | `string`       | aucun (requis) | VPC du target group. |
| `public_subnet_ids`   | `list(string)` | aucun (requis) | Sous-reseaux publics, **au moins 2** (deux AZ exigees). |
| `security_group_id`   | `string`       | aucun (requis) | SG de l'ALB (sortie `alb_security_group_id` du module security). |
| `health_check_path`   | `string`       | `"/"`          | Chemin du health check, doit commencer par `/`. |
| `deregistration_delay_seconds` | `number` | `30`         | Delai de drainage d'une cible retiree, entier de 0 a 3600 (defaut AWS : 300). |
| `deletion_protection` | `bool`         | `false`        | Protection contre la suppression. Laisser `false` pour permettre le `terraform destroy` exige par les tests. |

## Sorties

| Nom                | Description |
|--------------------|-------------|
| `alb_arn`          | ARN de l'ALB. |
| `alb_dns_name`     | **URL de la demonstration** : ouvrir `http://<alb_dns_name>/`. |
| `alb_zone_id`      | Zone hebergee Route 53 de l'ALB (alias DNS eventuel). |
| `target_group_arn` | ARN du target group, a passer au module compute. |

## Exemple d'appel

```hcl
module "load_balancer" {
  source = "../../modules/load-balancer"

  name_prefix       = "${var.project_name}-${var.environment}"
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  security_group_id = module.security.alb_security_group_id
}
```

## Note : choix des seuils de health check

| Parametre             | Valeur | Defaut AWS |
|-----------------------|--------|------------|
| `interval`            | 15 s   | 30 s       |
| `timeout`             | 5 s    | 5 s        |
| `healthy_threshold`   | 2      | 5          |
| `unhealthy_threshold` | 2      | 2          |
| `matcher`             | `200`  | `200`      |

Le cahier des charges demande un test de panne : arreter une instance et constater que
l'application reste servie. Avec ces seuils :

- une instance en panne est retiree du trafic apres 2 echecs consecutifs, soit environ
  **30 s** (2 x 15 s), contre 60 s avec les valeurs par defaut ;
- une instance de remplacement recoit du trafic apres 2 succes, soit environ **30 s**,
  contre 150 s (5 x 30 s) par defaut.

Le resultat du test est donc visible en moins d'une minute pendant la demonstration. La
contrepartie est un health check deux fois plus frequent, negligeable pour une page nginx
statique. `matcher = "200"` exige une reponse exacte : une redirection ou une erreur rend
la cible non saine.

## Note : delai de drainage (deregistration_delay) a 30 s

Quand une cible quitte le target group (instance en panne remplacee, scale-in de l'ASG,
`terraform destroy`), l'ALB cesse de lui envoyer de nouvelles requetes puis attend
`deregistration_delay` secondes avant de la detacher, pour laisser finir les requetes en
cours. Le module fixe ce delai a **30 s** au lieu des 300 s par defaut :

- l'application est une page nginx statique, sans session persistante ni requete longue :
  il n'y a rien a drainer, une requete se termine en quelques millisecondes ;
- les 300 s par defaut ralentiraient de cinq minutes par cible le test de panne et le
  `terraform destroy` exiges par le cahier des charges, sans aucun benefice.

En production, avec des sessions applicatives, des telechargements ou des connexions
longues, on reviendrait a une valeur plus elevee (typiquement la duree maximale d'une
requete), via la variable `deregistration_delay_seconds`.

## Note : nom du target group et create_before_destroy

Le target group est en `create_before_destroy` : en cas de remplacement, le nouveau est
cree et le listener bascule dessus avant la suppression de l'ancien, sans coupure. AWS
refusant deux target groups du meme nom, son nom porte un suffixe de 4 caracteres
(`<prefix>-tg-xxxx`), hash des seuls attributs qui forcent un remplacement (VPC, port,
protocole, type de cible). Il reste stable d'un `apply` a l'autre et ne change que lors
d'un remplacement. Le tag `Name` reste `<prefix>-tg`.

## Tests

Les tests de [tests/load_balancer.tftest.hcl](tests/load_balancer.tftest.hcl) utilisent
`mock_provider` : aucun appel AWS, aucun identifiant requis.

```sh
terraform -chdir=modules/load-balancer init -backend=false
terraform -chdir=modules/load-balancer test
```
