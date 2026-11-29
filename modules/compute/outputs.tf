output "asg_name" {
  description = "Nom de l'Auto Scaling Group (genere a partir du prefixe <name_prefix>-asg-)."
  value       = aws_autoscaling_group.this.name
}

output "launch_template_id" {
  description = "Identifiant du launch template des instances applicatives."
  value       = aws_launch_template.this.id
}

output "ami_id" {
  description = "AMI Amazon Linux 2023 x86_64 retenue au moment du plan."
  value       = data.aws_ami.al2023.id
}
