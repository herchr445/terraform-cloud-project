# Tests du module security. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/security init -backend=false
#   terraform -chdir=modules/security test
#
# command = apply est sans risque : le provider est simule. Il est necessaire pour que
# les ids des Security Groups soient connus et comparables entre eux.

mock_provider "aws" {}

variables {
  name_prefix = "cloud5-dev"
  vpc_id      = "vpc-0123456789abcdef0"
}

run "cascade_alb_app_db" {
  command = apply

  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_http_from_alb.referenced_security_group_id == aws_security_group.alb.id
    error_message = "La regle entrante du SG app doit avoir pour source le SG de l'ALB."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_http_from_alb.from_port == 80 &&
      aws_vpc_security_group_ingress_rule.app_http_from_alb.to_port == 80 &&
      aws_vpc_security_group_ingress_rule.app_http_from_alb.ip_protocol == "tcp"
    )
    error_message = "Le SG app ne doit accepter que TCP 80."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.db_from_app.referenced_security_group_id == aws_security_group.app.id
    error_message = "La regle entrante du SG db doit avoir pour source le SG app."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.db_from_app.from_port == 3306 &&
      aws_vpc_security_group_ingress_rule.db_from_app.to_port == 3306
    )
    error_message = "Le SG db doit n'ouvrir que le port db_port (3306 par defaut)."
  }
}

run "app_et_db_fermes_a_internet" {
  command = apply

  # Ni CIDR (donc ni 0.0.0.0/0 ni ::/0) ni prefix list : la seule source possible est un SG.
  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_http_from_alb.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.app_http_from_alb.cidr_ipv6 == null &&
      aws_vpc_security_group_ingress_rule.app_http_from_alb.prefix_list_id == null
    )
    error_message = "Le SG app ne doit accepter aucune source CIDR (en particulier 0.0.0.0/0)."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.db_from_app.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.db_from_app.cidr_ipv6 == null &&
      aws_vpc_security_group_ingress_rule.db_from_app.prefix_list_id == null
    )
    error_message = "Le SG db ne doit accepter aucune source CIDR (en particulier 0.0.0.0/0)."
  }
}

run "alb_ouvert_sur_80_et_443" {
  command = apply

  assert {
    condition     = toset(keys(aws_vpc_security_group_ingress_rule.alb)) == toset(["http-0.0.0.0/0", "https-0.0.0.0/0"])
    error_message = "L'ALB doit avoir exactement une regle HTTP et une HTTPS depuis 0.0.0.0/0."
  }

  assert {
    condition     = toset([for r in aws_vpc_security_group_ingress_rule.alb : r.from_port]) == toset([80, 443])
    error_message = "Les regles de l'ALB doivent porter sur les ports 80 et 443."
  }
}

run "alb_restreint_a_plusieurs_cidr" {
  command = apply

  variables {
    allowed_http_cidrs = ["203.0.113.0/24", "198.51.100.0/24"]
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.alb) == 4
    error_message = "2 ports x 2 CIDR doivent donner 4 regles entrantes sur l'ALB."
  }

  assert {
    condition     = !contains([for r in aws_vpc_security_group_ingress_rule.alb : r.cidr_ipv4], "0.0.0.0/0")
    error_message = "0.0.0.0/0 ne doit plus etre autorise quand allowed_http_cidrs est restreint."
  }
}

run "db_port_personnalise" {
  command = apply

  variables {
    db_port = 5432
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.db_from_app.from_port == 5432
    error_message = "Le SG db doit suivre db_port."
  }
}

# Identite : le profil provient du data source sur LabInstanceProfile existant.
# L'absence de toute ressource aws_iam_* est verifiee statiquement (voir README,
# section Tests) : un test Terraform ne peut pas enumerer les ressources par type.
run "identite_lab_instance_profile" {
  command = apply

  assert {
    condition     = data.aws_iam_instance_profile.lab.name == "LabInstanceProfile"
    error_message = "Le module doit lire le profil existant LabInstanceProfile."
  }

  assert {
    condition     = output.instance_profile_name == "LabInstanceProfile"
    error_message = "La sortie instance_profile_name doit valoir LabInstanceProfile."
  }
}

run "cidr_ipv6_rejete" {
  command = plan

  variables {
    allowed_http_cidrs = ["::/0"]
  }

  expect_failures = [var.allowed_http_cidrs]
}

run "db_port_invalide_rejete" {
  command = plan

  variables {
    db_port = 70000
  }

  expect_failures = [var.db_port]
}

# Regression (apply dev de l'etape 11) : une apostrophe dans une description faisait
# echouer CreateSecurityGroup (InvalidParameterValue). AWS n'accepte que ce jeu de
# caracteres ; le mock ne le verifie pas, ce test le fait.
run "descriptions_charset" {
  command = apply

  assert {
    condition = alltrue([
      for d in concat(
        [
          aws_security_group.alb.description,
          aws_security_group.app.description,
          aws_security_group.db.description,
          aws_vpc_security_group_egress_rule.alb_all.description,
          aws_vpc_security_group_ingress_rule.app_http_from_alb.description,
          aws_vpc_security_group_egress_rule.app_all.description,
          aws_vpc_security_group_ingress_rule.db_from_app.description,
        ],
        [for r in aws_vpc_security_group_ingress_rule.alb : r.description],
      ) : can(regex("^[][a-zA-Z0-9. _:/()#,@+=&;{}!$*-]{1,255}$", d))
    ])
    error_message = "Une description contient un caractere refuse par AWS (apostrophe, accent...)."
  }
}
