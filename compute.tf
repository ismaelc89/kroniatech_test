resource "aws_lb" "main" {
  name                       = "${var.app_name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = [aws_subnet.public.id, aws_subnet.public_b.id]
  enable_deletion_protection = true
  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "app" {
  name     = "${var.app_name}-tg"
  port     = 8080
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/health"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-2016-08"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_launch_template" "app" {
  name_prefix   = "${var.app_name}-"
  image_id      = var.ami_id
  instance_type = "t3.small"

  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.instances.id]
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    yum update -y
    yum install -y python3 python3-pip

    mkdir -p /opt/app
    cat > /opt/app/app.py << 'PYEOF'
${file("${path.module}/app/app.py")}
    PYEOF

    cat > /opt/app/requirements.txt << 'REQEOF'
${file("${path.module}/app/requirements.txt")}
    REQEOF

    pip3 install -r /opt/app/requirements.txt

    cat > /etc/systemd/system/app.service << 'SVC'
[Unit]
Description=Kronia demo app
After=network.target

[Service]
WorkingDirectory=/opt/app
ExecStart=/usr/local/bin/uvicorn app:app --host 0.0.0.0 --port 8080
Restart=always
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SVC

    systemctl daemon-reload
    systemctl enable app
    systemctl start app
  EOF
  )
}

resource "aws_autoscaling_group" "app" {
  name                = "${var.app_name}-asg"
  desired_capacity    = 2
  min_size            = 1
  max_size            = 2
  target_group_arns   = [aws_lb_target_group.app.arn]
  vpc_zone_identifier = [aws_subnet.public.id, aws_subnet.public_b.id]

  tag {
    key                 = "Environment"
    value               = var.environment
    propagate_at_launch = true
  }

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }
}
