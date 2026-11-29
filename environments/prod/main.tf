# Assemblage des six modules. Ce fichier est STRICTEMENT IDENTIQUE dans
# environments/dev, environments/test et environments/prod : seuls backend.tf (cle d'etat)
# et les valeurs de variables (terraform.tfvars) different d'un environnement a l'autre.
# L'ordre de creation est deduit des references entre modules (aucun depends_on).

provider "aws" {
  region = var.aws_region

  # Seul endroit ou les tags obligatoires sont definis : ils s'appliquent a toutes les
  # ressources du provider. Le module compute les relit (data "aws_default_tags") pour
  # les reporter sur les instances, leurs volumes et l'ASG, que default_tags ne couvre pas.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "Terraform"
    }
  }
}

# Zones standard uniquement : les Local Zones et Wavelength Zones (opt-in) n'offrent pas
# tous les services (RDS, ALB) et ne doivent pas etre retenues.
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
  azs         = slice(data.aws_availability_zones.available.names, 0, 2)
}

module "network" {
  source = "../../modules/network"

  name_prefix        = local.name_prefix
  vpc_cidr           = var.vpc_cidr
  azs                = local.azs
  enable_nat_gateway = var.enable_nat_gateway
}

module "security" {
  source = "../../modules/security"

  name_prefix = local.name_prefix
  vpc_id      = module.network.vpc_id
}

module "load_balancer" {
  source = "../../modules/load-balancer"

  name_prefix         = local.name_prefix
  vpc_id              = module.network.vpc_id
  public_subnet_ids   = module.network.public_subnet_ids
  security_group_id   = module.security.alb_security_group_id
  deletion_protection = var.alb_deletion_protection
}

module "compute" {
  source = "../../modules/compute"

  name_prefix           = local.name_prefix
  environment           = var.environment
  instance_type         = var.instance_type
  min_size              = var.min_size
  max_size              = var.max_size
  app_subnet_ids        = module.network.app_subnet_ids
  security_group_id     = module.security.app_security_group_id
  target_group_arn      = module.load_balancer.target_group_arn
  instance_profile_name = module.security.instance_profile_name
}

module "database" {
  source = "../../modules/database"

  name_prefix         = local.name_prefix
  db_subnet_ids       = module.network.db_subnet_ids
  security_group_id   = module.security.db_security_group_id
  db_instance_class   = var.db_instance_class
  db_username         = var.db_username
  multi_az            = var.db_multi_az
  skip_final_snapshot = var.db_skip_final_snapshot
}

# Bucket applicatif. Non instancie sur le Learner Lab (enable_assets_bucket = false) :
# une SCP du lab interdit s3:GetBucketObjectLockConfiguration, que le provider appelle a
# chaque lecture d'un aws_s3_bucket ; tout plan echouerait des que le bucket existe. Le
# module reste livre et teste ; prod (true) documente l'intention reelle de l'architecture.
module "storage" {
  source = "../../modules/storage"
  count  = var.enable_assets_bucket ? 1 : 0

  name_prefix   = local.name_prefix
  environment   = var.environment
  force_destroy = var.assets_force_destroy
}
