# Cascade stricte : Internet -> SG alb -> SG app -> SG db.
# Les regles sont des ressources aws_vpc_security_group_*_rule separees (pas de blocs
# ingress/egress inline) : les groupes se referencent entre eux sans dependance
# circulaire, et chaque regle est creee ou supprimee individuellement.

locals {
  # Une regle entrante par couple (port, CIDR) sur l'ALB, cle lisible : "http-0.0.0.0/0".
  alb_ports = {
    http  = 80
    https = 443
  }

  alb_ingress = {
    for pair in setproduct(keys(local.alb_ports), var.allowed_http_cidrs) :
    "${pair[0]}-${pair[1]}" => {
      port = local.alb_ports[pair[0]]
      cidr = pair[1]
    }
  }
}

# ---------------------------------------------------------------------------
# Security Groups (sans regles inline)
# ---------------------------------------------------------------------------
# Les descriptions envoyees a AWS n'acceptent que a-zA-Z0-9. _-:/()#,@[]+=&;{}!$*
# (pas d'apostrophe ni d'accent) : CreateSecurityGroup echoue sinon (InvalidParameterValue).
# Le test "descriptions_charset" verrouille cette contrainte.
#
# A la creation, le resource aws_security_group supprime la regle sortante "tout
# autoriser" qu'AWS ajoute par defaut : seules les regles declarees ci-dessous existent.

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-sg-alb"
  description = "ALB public : HTTP/HTTPS depuis les CIDR autorises"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-alb"
  }
}

resource "aws_security_group" "app" {
  name        = "${var.name_prefix}-sg-app"
  description = "Instances applicatives : HTTP depuis le SG alb uniquement, pas de SSH"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-app"
  }
}

resource "aws_security_group" "db" {
  name        = "${var.name_prefix}-sg-db"
  description = "Base de donnees : port DB depuis les instances applicatives uniquement"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-db"
  }
}

# ---------------------------------------------------------------------------
# SG alb : entrant 80/443 depuis allowed_http_cidrs, sortant tout
# ---------------------------------------------------------------------------
# Le port 443 est ouvert conformement au cahier des charges (HTTP et HTTPS depuis
# Internet), mais aucun listener HTTPS n'est deploye : un certificat ACM exige un nom
# de domaine, indisponible sur le Learner Lab. Voir README, section "Port 443".

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each = local.alb_ingress

  security_group_id = aws_security_group.alb.id
  description       = "${upper(split("-", each.key)[0])} depuis ${each.value.cidr}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr

  tags = {
    Name = "${var.name_prefix}-sgr-alb-${split("-", each.key)[0]}"
  }
}

resource "aws_vpc_security_group_egress_rule" "alb_all" {
  security_group_id = aws_security_group.alb.id
  description       = "Sortant tout (health checks et trafic vers les cibles)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sgr-alb-egress"
  }
}

# ---------------------------------------------------------------------------
# SG app : entrant 80 depuis le SG alb UNIQUEMENT, sortant tout
# ---------------------------------------------------------------------------
# Aucune regle SSH (22) : l'acces administratif passe par AWS Systems Manager
# Session Manager (agent SSM sortant via la NAT), sans port entrant ni cle SSH.

resource "aws_vpc_security_group_ingress_rule" "app_http_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "HTTP depuis le SG alb uniquement"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id

  tags = {
    Name = "${var.name_prefix}-sgr-app-http"
  }
}

resource "aws_vpc_security_group_egress_rule" "app_all" {
  security_group_id = aws_security_group.app.id
  description       = "Sortant tout (mises a jour, SSM, base de donnees)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sgr-app-egress"
  }
}

# ---------------------------------------------------------------------------
# SG db : entrant db_port depuis le SG app UNIQUEMENT, aucun sortant
# ---------------------------------------------------------------------------
# Aucune regle sortante : les Security Groups sont stateful, les reponses aux
# connexions entrantes autorisees repartent sans regle egress. La base n'a aucune
# raison d'initier une connexion (et sa table de routage n'a de toute facon aucune
# route sortante, cf. module network).

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "Port DB depuis les instances applicatives uniquement"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sgr-db-app"
  }
}

# ---------------------------------------------------------------------------
# Identite des instances
# ---------------------------------------------------------------------------
# Choix impose par l'environnement pedagogique : les Service Control Policies du
# Learner Lab AWS Academy interdisent de creer des roles et policies IAM. Le module
# n'ecrit donc AUCUNE ressource aws_iam_role / aws_iam_policy / aws_iam_instance_profile
# et reutilise le profil existant LabInstanceProfile (role LabRole).
# En production, on creerait un role dedie au moindre privilege (par exemple
# AmazonSSMManagedInstanceCore + lecture du seul secret RDS) et son profil d'instance.

data "aws_iam_instance_profile" "lab" {
  name = "LabInstanceProfile"
}
