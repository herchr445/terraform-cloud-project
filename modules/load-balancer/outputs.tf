output "alb_arn" {
  description = "ARN de l'Application Load Balancer."
  value       = aws_lb.this.arn
}

output "alb_dns_name" {
  description = "Nom DNS public de l'ALB : c'est l'URL a ouvrir pour la demonstration (http://<alb_dns_name>/)."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Zone hebergee Route 53 de l'ALB (pour un eventuel enregistrement alias)."
  value       = aws_lb.this.zone_id
}

output "target_group_arn" {
  description = "ARN du target group, a rattacher a l'Auto Scaling Group du module compute."
  value       = aws_lb_target_group.this.arn
}
