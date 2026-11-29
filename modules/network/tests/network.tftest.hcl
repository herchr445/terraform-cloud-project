# Tests du module network. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/network init -backend=false
#   terraform -chdir=modules/network test
#
# command = apply est sans risque ici : le provider est simule, rien n'est cree sur AWS.
# Il est necessaire pour evaluer les attributs calcules apres creation.

mock_provider "aws" {}

variables {
  name_prefix = "cloud5-dev"
  vpc_cidr    = "10.20.0.0/16"
  azs         = ["us-east-1a", "us-east-1b"]
}

run "cles_et_tags_des_sous_reseaux" {
  command = apply

  assert {
    condition     = toset(keys(aws_subnet.public)) == toset(["public-a", "public-b"])
    error_message = "Les cles des sous-reseaux publics doivent etre public-a et public-b."
  }

  assert {
    condition     = toset(keys(aws_subnet.app)) == toset(["app-a", "app-b"])
    error_message = "Les cles des sous-reseaux applicatifs doivent etre app-a et app-b."
  }

  assert {
    condition     = toset(keys(aws_subnet.db)) == toset(["db-a", "db-b"])
    error_message = "Les cles des sous-reseaux db doivent etre db-a et db-b."
  }

  assert {
    condition = (
      aws_subnet.db["db-b"].tags["Name"] == "cloud5-dev-subnet-db-b" &&
      aws_subnet.db["db-b"].tags["Tier"] == "private-db" &&
      aws_subnet.db["db-b"].availability_zone == "us-east-1b" &&
      aws_subnet.db["db-b"].cidr_block == "10.20.22.0/24"
    )
    error_message = "Nom, Tier, AZ ou CIDR du sous-reseau db-b incorrect."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : s.map_public_ip_on_launch])
    error_message = "Les sous-reseaux publics doivent avoir map_public_ip_on_launch = true."
  }
}

run "avec_nat" {
  command = apply

  assert {
    condition     = length(aws_eip.nat) == 1 && length(aws_nat_gateway.this) == 1
    error_message = "Une EIP et une NAT Gateway doivent etre creees."
  }

  assert {
    condition     = aws_nat_gateway.this[0].subnet_id == aws_subnet.public["public-a"].id
    error_message = "La NAT Gateway doit etre dans le sous-reseau public-a."
  }

  assert {
    condition     = length(aws_route.app_nat) == 1 && aws_route.app_nat[0].route_table_id == aws_route_table.app.id
    error_message = "La table app doit avoir une route vers la NAT."
  }

  assert {
    condition     = length(aws_route_table.db.route) == 0
    error_message = "La table db ne doit contenir aucune route sortante."
  }

  assert {
    condition     = output.nat_gateway_enabled
    error_message = "nat_gateway_enabled doit valoir true."
  }
}

# Regression : enchaine apres avec_nat sur le meme etat. Le passage true -> false doit
# supprimer la route de la table app (defaut du bloc dynamic "route" inline).
run "desactivation_nat_supprime_route_app" {
  command = apply

  variables {
    enable_nat_gateway = false
  }

  assert {
    condition     = length(aws_route.app_nat) == 0
    error_message = "La route app vers la NAT doit etre supprimee quand la NAT est desactivee."
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 0 && length(aws_eip.nat) == 0
    error_message = "La NAT Gateway et son EIP doivent etre supprimees."
  }

  assert {
    condition     = output.nat_gateway_enabled == false
    error_message = "nat_gateway_enabled doit valoir false."
  }
}

run "azs_doit_contenir_deux_elements" {
  command = plan

  variables {
    azs = ["us-east-1a"]
  }

  expect_failures = [var.azs]
}

run "cidr_invalide_rejete" {
  command = plan

  variables {
    private_db_subnet_cidrs = ["10.20.21.0/24", "pas-un-cidr"]
  }

  expect_failures = [var.private_db_subnet_cidrs]
}
