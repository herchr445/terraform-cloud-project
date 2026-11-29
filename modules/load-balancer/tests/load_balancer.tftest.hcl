# Tests du module load-balancer. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/load-balancer init -backend=false
#   terraform -chdir=modules/load-balancer test
#
# command = apply est sans risque : le provider est simule. Il est necessaire pour que
# les ARN soient connus et comparables entre ressources.

# Le provider valide le format des ARN passes au listener : le mock doit en fournir des
# realistes au lieu de chaines aleatoires.
mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/cloud5-dev-alb/0123456789abcdef"
      dns_name = "cloud5-dev-alb-123456789.us-east-1.elb.amazonaws.com"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/cloud5-dev-tg/0123456789abcdef"
    }
  }
}

variables {
  name_prefix       = "cloud5-dev"
  vpc_id            = "vpc-0123456789abcdef0"
  public_subnet_ids = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb"]
  security_group_id = "sg-0123456789abcdef0"
}

run "alb_public_sur_deux_az" {
  command = apply

  assert {
    condition     = aws_lb.this.load_balancer_type == "application" && aws_lb.this.internal == false
    error_message = "L'ALB doit etre de type application et expose sur Internet."
  }

  assert {
    condition     = toset(aws_lb.this.subnets) == toset(var.public_subnet_ids)
    error_message = "L'ALB doit etre place dans les sous-reseaux publics fournis."
  }

  assert {
    condition     = toset(aws_lb.this.security_groups) == toset([var.security_group_id])
    error_message = "L'ALB doit porter uniquement le SG fourni."
  }

  assert {
    condition     = aws_lb.this.enable_deletion_protection == false
    error_message = "La protection contre la suppression doit etre desactivee par defaut (destroy des tests)."
  }

  assert {
    condition     = aws_lb.this.name == "cloud5-dev-alb"
    error_message = "L'ALB doit etre nomme <name_prefix>-alb."
  }
}

run "target_group_et_health_check" {
  command = apply

  assert {
    condition = (
      aws_lb_target_group.this.port == 80 &&
      aws_lb_target_group.this.protocol == "HTTP" &&
      aws_lb_target_group.this.target_type == "instance" &&
      aws_lb_target_group.this.vpc_id == var.vpc_id
    )
    error_message = "Le target group doit etre HTTP 80, cibles instance, dans le VPC fourni."
  }

  assert {
    condition = (
      aws_lb_target_group.this.health_check[0].path == "/" &&
      aws_lb_target_group.this.health_check[0].matcher == "200" &&
      aws_lb_target_group.this.health_check[0].interval == 15 &&
      aws_lb_target_group.this.health_check[0].timeout == 5 &&
      aws_lb_target_group.this.health_check[0].healthy_threshold == 2 &&
      aws_lb_target_group.this.health_check[0].unhealthy_threshold == 2
    )
    error_message = "Parametres du health check incorrects."
  }

  assert {
    condition     = can(regex("^cloud5-dev-tg-[0-9a-f]{4}$", aws_lb_target_group.this.name))
    error_message = "Le target group doit etre nomme <name_prefix>-tg-<suffixe 4 hex>."
  }
}

run "drainage_court_par_defaut" {
  command = plan

  assert {
    # L'attribut est de type string dans le provider : comparaison sur la valeur convertie.
    condition     = tonumber(aws_lb_target_group.this.deregistration_delay) == 30
    error_message = "Le delai de drainage doit valoir 30 s par defaut."
  }
}

run "drainage_hors_bornes_rejete" {
  command = plan

  variables {
    deregistration_delay_seconds = 3601
  }

  expect_failures = [var.deregistration_delay_seconds]
}

run "listener_http_vers_target_group" {
  command = apply

  assert {
    condition     = aws_lb_listener.http.port == 80 && aws_lb_listener.http.protocol == "HTTP"
    error_message = "Le listener doit ecouter en HTTP sur le port 80."
  }

  assert {
    condition     = aws_lb_listener.http.load_balancer_arn == aws_lb.this.arn
    error_message = "Le listener doit etre rattache a l'ALB."
  }

  assert {
    condition = (
      aws_lb_listener.http.default_action[0].type == "forward" &&
      aws_lb_listener.http.default_action[0].target_group_arn == aws_lb_target_group.this.arn
    )
    error_message = "L'action par defaut du listener doit transmettre au target group."
  }

  assert {
    condition     = output.target_group_arn == aws_lb_target_group.this.arn && output.alb_dns_name == aws_lb.this.dns_name
    error_message = "Les sorties doivent exposer l'ARN du target group et le DNS de l'ALB."
  }
}

run "health_check_path_personnalise" {
  command = plan

  variables {
    health_check_path = "/health"
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].path == "/health"
    error_message = "Le health check doit suivre health_check_path."
  }
}

run "nom_tg_tient_dans_32_caracteres" {
  command = plan

  variables {
    name_prefix = "abcdefghijkl-prod-abcdef" # 24 caracteres, maximum autorise
  }

  assert {
    condition     = length(aws_lb_target_group.this.name) <= 32
    error_message = "Le nom du target group depasse 32 caracteres."
  }
}

run "un_seul_sous_reseau_rejete" {
  command = plan

  variables {
    public_subnet_ids = ["subnet-0aaaaaaaaaaaaaaaa"]
  }

  expect_failures = [var.public_subnet_ids]
}

run "health_check_path_invalide_rejete" {
  command = plan

  variables {
    health_check_path = "health"
  }

  expect_failures = [var.health_check_path]
}
