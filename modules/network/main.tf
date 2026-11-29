locals {
  # Suffixe lisible par position d'AZ : index 0 -> a, index 1 -> b.
  az_suffixes = ["a", "b"]

  public_subnets = {
    for i, cidr in var.public_subnet_cidrs : "public-${local.az_suffixes[i]}" => {
      cidr = cidr
      az   = var.azs[i]
    }
  }

  app_subnets = {
    for i, cidr in var.private_app_subnet_cidrs : "app-${local.az_suffixes[i]}" => {
      cidr = cidr
      az   = var.azs[i]
    }
  }

  db_subnets = {
    for i, cidr in var.private_db_subnet_cidrs : "db-${local.az_suffixes[i]}" => {
      cidr = cidr
      az   = var.azs[i]
    }
  }
}

# ---------------------------------------------------------------------------
# VPC et Internet Gateway
# ---------------------------------------------------------------------------

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name_prefix}-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-igw"
  }
}

# ---------------------------------------------------------------------------
# Sous-reseaux (3 niveaux x 2 AZ)
# ---------------------------------------------------------------------------

resource "aws_subnet" "public" {
  for_each = local.public_subnets

  vpc_id                  = aws_vpc.this.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.name_prefix}-subnet-${each.key}"
    Tier = "public"
  }
}

resource "aws_subnet" "app" {
  for_each = local.app_subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az

  tags = {
    Name = "${var.name_prefix}-subnet-${each.key}"
    Tier = "private-app"
  }
}

resource "aws_subnet" "db" {
  for_each = local.db_subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az

  tags = {
    Name = "${var.name_prefix}-subnet-${each.key}"
    Tier = "private-db"
  }
}

# ---------------------------------------------------------------------------
# NAT Gateway unique (optionnelle), dans le premier sous-reseau public
# ---------------------------------------------------------------------------

resource "aws_eip" "nat" {
  count = var.enable_nat_gateway ? 1 : 0

  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-eip-nat"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = var.enable_nat_gateway ? 1 : 0

  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public["public-a"].id

  tags = {
    Name = "${var.name_prefix}-nat"
  }

  depends_on = [aws_internet_gateway.this]
}

# ---------------------------------------------------------------------------
# Tables de routage
# ---------------------------------------------------------------------------

# Pourquoi les tables public et app sont traitees differemment :
# l'argument "route" de aws_route_table est en mode "attributes as blocks". Quand aucun
# bloc route n'est ecrit, Terraform conserve les routes existantes au lieu de les
# supprimer. Une route conditionnelle ne peut donc pas etre un bloc inline (dynamic) :
# la desactiver laisserait une route blackhole vers une NAT detruite.
# - public : route inconditionnelle, jamais supprimee -> bloc inline.
# - app    : route conditionnelle (enable_nat_gateway) -> ressource aws_route separee.
# Une meme table ne melange jamais routes inline et ressources aws_route (conflit).

# Public : sortie Internet directe via l'IGW.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.name_prefix}-rt-public"
  }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# App : aucune route inline ; la sortie Internet via la NAT est une ressource aws_route
# creee et supprimee proprement selon enable_nat_gateway.
resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-rt-app"
  }
}

resource "aws_route" "app_nat" {
  count = var.enable_nat_gateway ? 1 : 0

  route_table_id         = aws_route_table.app.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[0].id
}

resource "aws_route_table_association" "app" {
  for_each = aws_subnet.app

  subnet_id      = each.value.id
  route_table_id = aws_route_table.app.id
}

# DB : aucune route sortante (seule la route locale du VPC existe).
# Isolation par construction : la base ne peut ni joindre ni etre jointe depuis Internet.
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-rt-db"
  }
}

resource "aws_route_table_association" "db" {
  for_each = aws_subnet.db

  subnet_id      = each.value.id
  route_table_id = aws_route_table.db.id
}
