# Bucket APPLICATIF (ressources, journaux, sauvegardes). A ne pas confondre avec le bucket
# d'etat Terraform (cloud5-shared-tfstate-<compte>), cree hors Terraform par
# scripts/bootstrap-backend.ps1 et jamais gere par cette configuration.

# L'id de compte garantit l'unicite mondiale du nom tout en le gardant deterministe et
# lisible (un random_id changerait le nom a chaque recreation de l'etat).
data "aws_caller_identity" "current" {}

locals {
  bucket_name = "${var.name_prefix}-assets-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "this" {
  bucket = local.bucket_name
  # Voir variables.tf : true pour la demonstration, false en production.
  force_destroy = var.force_destroy

  tags = {
    Name = local.bucket_name
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Les quatre protections actives : le cahier des charges exige de bloquer l'acces public
# sauf exigence documentee, et ce bucket n'en a aucune.
resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# ACL desactivees : le proprietaire du bucket possede tous les objets et seules les
# policies controlent l'acces. C'est deja le defaut des buckets crees depuis avril 2023 ;
# l'ecrire rend la desactivation des ACL visible dans le code et verifiable par les tests.
resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Chiffrement en transit : toute requete sans TLS (aws:SecureTransport = false) est
# refusee, quel que soit le demandeur. Complement du chiffrement au repos (AES256).
# Ce Deny ne rend pas le bucket public : il est compatible avec block_public_policy.
# jsonencode plutot que data "aws_iam_policy_document" : document lisible ici et
# verifiable par les tests mock (un data source simule renverrait un JSON aleatoire).
resource "aws_s3_bucket_policy" "tls_only" {
  bucket = aws_s3_bucket.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource = [
        aws_s3_bucket.this.arn,
        "${aws_s3_bucket.this.arn}/*",
      ]
      Condition = {
        Bool = {
          "aws:SecureTransport" = "false"
        }
      }
    }]
  })

  # Evite une course entre l'application du blocage d'acces public et celle de la policy.
  depends_on = [aws_s3_bucket_public_access_block.this]
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  count = var.enable_lifecycle ? 1 : 0

  bucket = aws_s3_bucket.this.id

  # Chaque regle porte un filter {} explicite (toutes les cles). Sans lui, le provider
  # AWS 5.x emet l'avertissement "Invalid Attribute Combination", annonce comme une erreur
  # dans une version future : le filtre explicite rend la configuration perenne.
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_expiration_days
    }
  }

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Une regle sur les versions non courantes suppose le versioning deja actif.
  depends_on = [aws_s3_bucket_versioning.this]
}
