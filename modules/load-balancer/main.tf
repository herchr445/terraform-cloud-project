locals {
  target_port     = 80
  target_protocol = "HTTP"
  target_type     = "instance"

  # create_before_destroy sur le target group impose deux noms differents pendant le
  # remplacement (AWS refuse deux target groups du meme nom). Le suffixe est un hash des
  # seuls attributs qui forcent un remplacement : il est stable tant qu'ils ne changent
  # pas et change exactement quand un remplacement a lieu.
  # Ecart apparent a la convention <projet>-<env>-<ressource> : le tag Name reste
  # "<prefix>-tg", strictement conforme. Justification : README, section "Ecart apparent".
  tg_suffix = substr(md5(join("-", [var.vpc_id, local.target_port, local.target_protocol, local.target_type])), 0, 4)
}

# ---------------------------------------------------------------------------
# Application Load Balancer public, sur 2 AZ minimum
# ---------------------------------------------------------------------------

resource "aws_lb" "this" {
  name               = "${var.name_prefix}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = var.public_subnet_ids
  security_groups    = [var.security_group_id]

  enable_deletion_protection = var.deletion_protection

  # Rejette les en-tetes HTTP mal formes plutot que de les transmettre aux instances.
  drop_invalid_header_fields = true

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

# ---------------------------------------------------------------------------
# Target group : instances applicatives en HTTP 80
# ---------------------------------------------------------------------------

resource "aws_lb_target_group" "this" {
  name        = "${var.name_prefix}-tg-${local.tg_suffix}"
  port        = local.target_port
  protocol    = local.target_protocol
  target_type = local.target_type
  vpc_id      = var.vpc_id

  # 30 s par defaut au lieu de 300 s : rien a drainer sur une page statique (voir README).
  deregistration_delay = var.deregistration_delay_seconds

  # Seuils courts (voir README) : instance declaree en panne en ~30 s, retablie en ~30 s.
  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = "traffic-port"
    path                = var.health_check_path
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = {
    Name = "${var.name_prefix}-tg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Listener HTTP 80 -> target group
# ---------------------------------------------------------------------------
# Pas de listener HTTPS : aucun certificat ACM possible sans nom de domaine sur le
# Learner Lab (voir README du module security, section "Port 443").

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }

  tags = {
    Name = "${var.name_prefix}-listener-http"
  }
}
