# Tests du module storage. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/storage init -backend=false
#   terraform -chdir=modules/storage test
#
# command = apply est sans risque : le provider est simule.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }
}

variables {
  name_prefix = "cloud5-dev"
  environment = "dev"
}

run "nom_et_destroy" {
  command = apply

  assert {
    condition     = aws_s3_bucket.this.bucket == "cloud5-dev-assets-111111111111"
    error_message = "Le bucket doit etre nomme <name_prefix>-assets-<account_id>."
  }

  assert {
    condition     = aws_s3_bucket.this.force_destroy == true
    error_message = "force_destroy doit valoir true par defaut (destroy de la demonstration)."
  }
}

run "protections" {
  command = apply

  assert {
    condition     = aws_s3_bucket_versioning.this.versioning_configuration[0].status == "Enabled"
    error_message = "Le versioning doit etre active."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "Le chiffrement par defaut doit etre AES256."
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.this.block_public_acls &&
      aws_s3_bucket_public_access_block.this.ignore_public_acls &&
      aws_s3_bucket_public_access_block.this.block_public_policy &&
      aws_s3_bucket_public_access_block.this.restrict_public_buckets
    )
    error_message = "Les quatre options de blocage de l'acces public doivent etre actives."
  }
}

run "chiffrement_en_transit" {
  command = apply

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.tls_only.policy).Statement :
      s.Effect == "Deny" && s.Principal == "*" && s.Action == "s3:*" &&
      try(s.Condition.Bool["aws:SecureTransport"], "") == "false"
    ])
    error_message = "La bucket policy doit refuser (Deny) toute requete avec aws:SecureTransport = false."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.tls_only.policy).Statement :
      contains(s.Resource, aws_s3_bucket.this.arn) && contains(s.Resource, "${aws_s3_bucket.this.arn}/*")
    ])
    error_message = "Le Deny doit couvrir le bucket et tous ses objets."
  }

  assert {
    condition     = aws_s3_bucket_policy.tls_only.bucket == aws_s3_bucket.this.id
    error_message = "La policy doit etre attachee au bucket applicatif."
  }
}

run "acl_desactivees" {
  command = apply

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.this.rule).object_ownership == "BucketOwnerEnforced"
    error_message = "Les ACL doivent etre desactivees (BucketOwnerEnforced)."
  }
}

run "cycle_de_vie" {
  command = apply

  assert {
    condition     = length(aws_s3_bucket_lifecycle_configuration.this) == 1
    error_message = "La configuration de cycle de vie doit exister par defaut."
  }

  assert {
    condition     = toset([for r in aws_s3_bucket_lifecycle_configuration.this[0].rule : r.id]) == toset(["expire-noncurrent-versions", "abort-incomplete-multipart-uploads"])
    error_message = "Les deux regles de cycle de vie attendues sont absentes."
  }

  assert {
    condition     = alltrue([for r in aws_s3_bucket_lifecycle_configuration.this[0].rule : length(r.filter) == 1 && r.status == "Enabled"])
    error_message = "Chaque regle doit etre active et porter un bloc filter explicite."
  }

  assert {
    condition = one([
      for r in aws_s3_bucket_lifecycle_configuration.this[0].rule :
      one(r.noncurrent_version_expiration).noncurrent_days if r.id == "expire-noncurrent-versions"
    ]) == 30
    error_message = "Les versions non courantes doivent expirer apres 30 jours par defaut."
  }

  assert {
    condition = one([
      for r in aws_s3_bucket_lifecycle_configuration.this[0].rule :
      one(r.abort_incomplete_multipart_upload).days_after_initiation if r.id == "abort-incomplete-multipart-uploads"
    ]) == 7
    error_message = "Les uploads multipart incomplets doivent etre abandonnes apres 7 jours."
  }
}

run "cycle_de_vie_desactivable" {
  command = plan

  variables {
    enable_lifecycle = false
  }

  assert {
    condition     = length(aws_s3_bucket_lifecycle_configuration.this) == 0
    error_message = "enable_lifecycle = false ne doit creer aucune configuration de cycle de vie."
  }
}

run "environnement_incoherent_rejete" {
  command = plan

  variables {
    environment = "prod"
  }

  expect_failures = [var.environment]
}

run "prefixe_trop_long_rejete" {
  command = plan

  variables {
    name_prefix = "un-prefixe-beaucoup-trop-long-pour-s3-xx-dev" # 44 caracteres
    environment = "dev"
  }

  expect_failures = [var.name_prefix]
}
