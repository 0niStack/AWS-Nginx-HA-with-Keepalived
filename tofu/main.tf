data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az             = data.aws_availability_zones.available.names[0]
  vip_private_ip = var.vip_private_ip != "" ? var.vip_private_ip : cidrhost(var.subnet_cidr, 100)
  proxy_ips      = [for i in range(2) : cidrhost(var.subnet_cidr, 11 + i)]
  backend_ips    = [for i in range(var.backend_count) : cidrhost(var.subnet_cidr, 21 + i)]
  tags           = { Project = var.project_name }
}

# ---------- Network ----------
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = "${var.project_name}-vpc" })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.tags, { Name = "${var.project_name}-igw" })
}

resource "aws_subnet" "this" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = true
  tags                    = merge(local.tags, { Name = "${var.project_name}-subnet" })
}

resource "aws_route_table" "this" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = merge(local.tags, { Name = "${var.project_name}-rt" })
}

resource "aws_route_table_association" "this" {
  subnet_id      = aws_subnet.this.id
  route_table_id = aws_route_table.this.id
}

# ---------- Security groups ----------
resource "aws_security_group" "proxy" {
  name_prefix = "${var.project_name}-proxy-"
  description = "nginx proxies"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.client_cidr]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.client_cidr]
  }

  ingress {
    description = "Node to node, includes VRRP (IP protocol 112)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.project_name}-proxy-sg" })
}

resource "aws_security_group" "backend" {
  name_prefix = "${var.project_name}-backend-"
  description = "nginx backends"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "HTTP from inside the VPC only"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.project_name}-backend-sg" })
}

# ---------- Key pair (imported) ----------
resource "aws_key_pair" "this" {
  key_name_prefix = "${var.project_name}-"
  public_key      = file(pathexpand(var.public_key_path))
}

# ---------- IAM: lets keepalived move the VIP ----------
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "vip" {
  statement {
    actions = [
      "ec2:AssignPrivateIpAddresses",
      "ec2:AssociateAddress",
      "ec2:DisassociateAddress",
      "ec2:DescribeAddresses",
      "ec2:DescribeInstances",
      "ec2:DescribeNetworkInterfaces",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "proxy" {
  name_prefix        = "${var.project_name}-proxy-"
  assume_role_policy = data.aws_iam_policy_document.assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy" "vip" {
  name   = "move-vip"
  role   = aws_iam_role.proxy.id
  policy = data.aws_iam_policy_document.vip.json
}

resource "aws_iam_instance_profile" "proxy" {
  name_prefix = "${var.project_name}-proxy-"
  role        = aws_iam_role.proxy.name
}

# ---------- Instances ----------
resource "aws_instance" "proxy" {
  count                       = 2
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.this.id
  private_ip                  = local.proxy_ips[count.index]
  vpc_security_group_ids      = [aws_security_group.proxy.id]
  key_name                    = aws_key_pair.this.key_name
  iam_instance_profile        = aws_iam_instance_profile.proxy.name
  associate_public_ip_address = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags       = merge(local.tags, { Name = "${var.project_name}-proxy-${count.index + 1}", Role = "proxy" })
  depends_on = [aws_internet_gateway.this]
}

resource "aws_instance" "backend" {
  count                       = var.backend_count
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.this.id
  private_ip                  = local.backend_ips[count.index]
  vpc_security_group_ids      = [aws_security_group.backend.id]
  key_name                    = aws_key_pair.this.key_name
  associate_public_ip_address = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags       = merge(local.tags, { Name = "${var.project_name}-backend-${count.index + 1}", Role = "backend" })
  depends_on = [aws_internet_gateway.this]
}

# ---------- Elastic IPs ----------
# One permanent EIP per proxy: stable SSH/outbound access, and the AWS API stays reachable
# for the node that becomes MASTER.
resource "aws_eip" "proxy_mgmt" {
  count    = 2
  domain   = "vpc"
  instance = aws_instance.proxy[count.index].id
  tags     = merge(local.tags, { Name = "${var.project_name}-proxy-${count.index + 1}-mgmt" })
}

# The public VIP. It is NOT attached here: keepalived attaches it to the MASTER.
resource "aws_eip" "vip" {
  count  = var.expose_public ? 1 : 0
  domain = "vpc"
  tags   = merge(local.tags, { Name = "${var.project_name}-vip" })
}

# ---------- Ansible inventory ----------
resource "random_string" "vrrp_pass" {
  length  = 8 # VRRP PASS auth is limited to 8 characters
  special = false
}

resource "local_file" "inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0600"
  content = templatefile("${path.module}/templates/inventory.tftpl", {
    proxy_public_ips     = aws_eip.proxy_mgmt[*].public_ip
    proxy_private_ips    = local.proxy_ips
    backend_public_ips   = aws_instance.backend[*].public_ip
    backend_private_ips  = local.backend_ips
    ssh_private_key_path = pathexpand(var.ssh_private_key_path)
    region               = var.region
    vip_private_ip       = local.vip_private_ip
    vip_eip_alloc_id     = var.expose_public ? aws_eip.vip[0].id : ""
    vrrp_auth_pass       = random_string.vrrp_pass.result
  })
}
