# Tests du module compute. mock_provider : aucun appel AWS, aucun identifiant requis.
# Lancement :
#   terraform -chdir=modules/compute init -backend=false
#   terraform -chdir=modules/compute test
#
# command = apply est sans risque : le provider est simule.

mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = {
      id = "ami-0123456789abcdef0"
    }
  }

  # Le provider valide le format de l'id passe a l'ASG (prefixe lt-).
  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 3
    }
  }

  # Simule le default_tags du provider tel que l'environnement le definira.
  mock_data "aws_default_tags" {
    defaults = {
      tags = {
        Project     = "cloud5"
        Environment = "dev"
        Owner       = "Rami Herch"
        ManagedBy   = "Terraform"
      }
    }
  }
}

variables {
  name_prefix           = "cloud5-dev"
  instance_type         = "t3.micro"
  min_size              = 2
  max_size              = 4
  app_subnet_ids        = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb"]
  security_group_id     = "sg-0123456789abcdef0"
  target_group_arn      = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/cloud5-dev-tg-abcd/0123456789abcdef"
  instance_profile_name = "LabInstanceProfile"
  environment           = "dev"
}

run "launch_template" {
  command = apply

  assert {
    condition     = aws_launch_template.this.image_id == "ami-0123456789abcdef0" && output.ami_id == "ami-0123456789abcdef0"
    error_message = "Le launch template doit utiliser l'AMI du data source."
  }

  assert {
    condition     = aws_launch_template.this.iam_instance_profile[0].name == "LabInstanceProfile"
    error_message = "Le launch template doit utiliser le profil d'instance fourni."
  }

  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 doit etre obligatoire (http_tokens = required)."
  }

  assert {
    condition = (
      aws_launch_template.this.block_device_mappings[0].device_name == "/dev/xvda" &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].volume_type == "gp3" &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].volume_size == 8 &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].delete_on_termination == "true"
    )
    error_message = "Volume racine attendu : /dev/xvda, gp3, 8 Go, supprime avec l'instance."
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].encrypted == "false"
    error_message = "Le volume racine ne doit pas etre chiffre par defaut (Client.InternalError sur le Learner Lab)."
  }
}

run "user_data" {
  command = plan

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "dnf install -y nginx")
    error_message = "Le user_data doit installer nginx avec dnf."
  }

  assert {
    condition     = !strcontains(base64decode(aws_launch_template.this.user_data), "yum ")
    error_message = "Le user_data ne doit pas utiliser yum (Amazon Linux 2023)."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "-X PUT \"$IMDS/api/token\"")
    error_message = "Le user_data doit obtenir un jeton IMDSv2 par PUT."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "<td>Environnement</td><td>dev</td>")
    error_message = "La page doit afficher l'environnement interpole par Terraform."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "<title>Terraform Cloud Project</title>")
    error_message = "La page doit porter le titre Terraform Cloud Project."
  }
}

run "tags_instances_et_asg" {
  command = apply

  assert {
    condition     = one([for t in aws_launch_template.this.tag_specifications : t.tags["Name"] if t.resource_type == "instance"]) == "cloud5-dev-app"
    error_message = "Les instances doivent s'appeler <name_prefix>-app."
  }

  assert {
    condition = alltrue([
      for t in aws_launch_template.this.tag_specifications :
      alltrue([for k in ["Project", "Environment", "Owner", "ManagedBy"] : contains(keys(t.tags), k)])
    ])
    error_message = "Instances et volumes doivent porter les 4 tags obligatoires."
  }

  assert {
    condition     = one([for t in aws_autoscaling_group.this.tag : t.propagate_at_launch if t.key == "Name"]) == false
    error_message = "Le Name de l'ASG ne doit pas etre propage aux instances."
  }

  assert {
    condition     = one([for t in aws_autoscaling_group.this.tag : t.value if t.key == "Name"]) == "cloud5-dev-asg"
    error_message = "L'ASG doit porter Name = <name_prefix>-asg."
  }

  assert {
    condition     = alltrue([for k in ["Project", "Environment", "Owner", "ManagedBy"] : contains([for t in aws_autoscaling_group.this.tag : t.key], k)])
    error_message = "L'ASG doit porter les 4 tags obligatoires."
  }
}

run "auto_scaling_group" {
  command = apply

  assert {
    condition = (
      aws_autoscaling_group.this.min_size == 2 &&
      aws_autoscaling_group.this.max_size == 4 &&
      toset(aws_autoscaling_group.this.vpc_zone_identifier) == toset(var.app_subnet_ids)
    )
    error_message = "Taille ou sous-reseaux de l'ASG incorrects."
  }

  assert {
    condition     = toset(aws_autoscaling_group.this.target_group_arns) == toset([var.target_group_arn])
    error_message = "L'ASG doit etre rattache au target group fourni."
  }

  assert {
    condition     = aws_autoscaling_group.this.health_check_type == "ELB" && aws_autoscaling_group.this.health_check_grace_period == 180
    error_message = "Health check attendu : ELB, grace period 180 s."
  }

  assert {
    condition     = aws_autoscaling_group.this.launch_template[0].version == tostring(aws_launch_template.this.latest_version)
    error_message = "L'ASG doit referencer le numero de version du launch template, pas $Latest."
  }

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].strategy == "Rolling" &&
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage == 50
    )
    error_message = "Instance refresh attendu : Rolling, 50 % d'instances saines minimum."
  }
}

run "politique_cpu" {
  command = apply

  assert {
    condition = (
      aws_autoscaling_policy.cpu_target.policy_type == "TargetTrackingScaling" &&
      aws_autoscaling_policy.cpu_target.target_tracking_configuration[0].predefined_metric_specification[0].predefined_metric_type == "ASGAverageCPUUtilization" &&
      aws_autoscaling_policy.cpu_target.target_tracking_configuration[0].target_value == 60
    )
    error_message = "Politique attendue : suivi de cible ASGAverageCPUUtilization a 60 %."
  }
}

run "chiffrement_reactivable" {
  command = plan

  variables {
    encrypt_root_volume = true
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].encrypted == "true"
    error_message = "encrypt_root_volume = true doit chiffrer le volume racine."
  }
}

run "type_instance_interdit_rejete" {
  command = plan

  variables {
    instance_type = "m5.large"
  }

  expect_failures = [var.instance_type]
}

run "desired_hors_bornes_rejete" {
  command = plan

  variables {
    desired_capacity = 5
  }

  expect_failures = [var.desired_capacity]
}
