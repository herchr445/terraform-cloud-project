# ---------------------------------------------------------------------------
# AMI : derniere Amazon Linux 2023 x86_64 publiee par Amazon
# ---------------------------------------------------------------------------

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# Tags obligatoires (Project, Environment, Owner, ManagedBy) definis par le default_tags
# du provider. Ils ne s'appliquent NI aux tag_specifications d'un launch template NI aux
# tags d'un ASG : on les relit ici pour les reporter sur les instances, leurs volumes et
# l'ASG lui-meme.
data "aws_default_tags" "current" {}

# ---------------------------------------------------------------------------
# Launch template
# ---------------------------------------------------------------------------
# name_prefix (et non name) : create_before_destroy impose deux noms distincts pendant un
# remplacement. AWS genere le suffixe ; le prefixe et le tag Name restent conformes a la
# convention <projet>-<environnement>-<ressource>.

resource "aws_launch_template" "this" {
  name_prefix            = "${var.name_prefix}-lt-"
  image_id               = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.security_group_id]
  update_default_version = true

  iam_instance_profile {
    name = var.instance_profile_name
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_type           = "gp3"
      volume_size           = 8
      delete_on_termination = true
      # Chiffrement DESACTIVE par defaut : le Learner Lab renvoie Client.InternalError au
      # lancement d'une instance dont le volume racine est chiffre. Le chiffrement au repos
      # reste actif sur RDS, sur S3 et sur l'etat Terraform (backend encrypt = true).
      encrypted = var.encrypt_root_volume
    }
  }

  # IMDSv2 obligatoire : les metadonnees (dont les identifiants temporaires du profil)
  # ne sont accessibles qu'avec un jeton de session, ce qui bloque les attaques SSRF
  # exploitant IMDSv1.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  user_data = base64encode(templatefile("${path.module}/user_data.sh.tftpl", {
    environment = var.environment
  }))

  tag_specifications {
    resource_type = "instance"
    tags = merge(data.aws_default_tags.current.tags, {
      Name = "${var.name_prefix}-app"
    })
  }

  tag_specifications {
    resource_type = "volume"
    tags = merge(data.aws_default_tags.current.tags, {
      Name = "${var.name_prefix}-app-root"
    })
  }

  tags = {
    Name = "${var.name_prefix}-lt"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Auto Scaling Group
# ---------------------------------------------------------------------------

resource "aws_autoscaling_group" "this" {
  name_prefix         = "${var.name_prefix}-asg-"
  vpc_zone_identifier = var.app_subnet_ids
  min_size            = var.min_size
  max_size            = var.max_size
  desired_capacity    = var.desired_capacity

  target_group_arns         = [var.target_group_arn]
  health_check_type         = "ELB"
  health_check_grace_period = 180

  # latest_version et non "$Latest" : la chaine "$Latest" ne change jamais, Terraform ne
  # verrait aucune modification de l'ASG et l'instance_refresh ne se declencherait pas.
  # Avec le numero de version, toute nouvelle version du launch template (user_data,
  # AMI, type d'instance...) relance un remplacement progressif des instances.
  launch_template {
    id      = aws_launch_template.this.id
    version = aws_launch_template.this.latest_version
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
    }
  }

  # Name de l'ASG non propage : les instances recoivent Name = <prefix>-app du launch
  # template. Si les deux posaient Name, la valeur de l'ASG l'emporterait.
  tag {
    key                 = "Name"
    value               = "${var.name_prefix}-asg"
    propagate_at_launch = false
  }

  # Tags obligatoires sur l'ASG lui-meme ; les instances les recoivent deja via le
  # launch template, d'ou propagate_at_launch = false.
  dynamic "tag" {
    for_each = data.aws_default_tags.current.tags

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = false
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Scaling : suivi de cible sur le CPU moyen
# ---------------------------------------------------------------------------

resource "aws_autoscaling_policy" "cpu_target" {
  name                   = "${var.name_prefix}-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.this.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 60
  }
}
