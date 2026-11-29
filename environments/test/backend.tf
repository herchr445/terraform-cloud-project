# Etat distant isole par environnement : seule la cle change entre dev, test et prod.
terraform {
  backend "s3" {
    bucket       = "cloud5-shared-tfstate-958052550307"
    key          = "test/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
