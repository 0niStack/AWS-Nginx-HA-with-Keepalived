variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "nginx-vip"
}

variable "ami_id" {
  description = "Ubuntu 24.04 LTS amd64 (us-east-1). Change it if you change the region."
  type        = string
  default     = "ami-0d6dd9e8265d48906"
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "root_volume_gb" {
  type    = number
  default = 30
}

variable "public_key_path" {
  description = "Existing public key, imported as the EC2 key pair."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ssh_private_key_path" {
  description = "Matching private key, used by Ansible and the helper scripts."
  type        = string
  default     = "~/.ssh/id_ed25519"
}

variable "admin_cidr" {
  description = "Who may SSH in. Set this to your own IP, e.g. 203.0.113.10/32."
  type        = string
  default     = "0.0.0.0/0"
}

variable "client_cidr" {
  description = "Who may reach the proxies on 80/443."
  type        = string
  default     = "0.0.0.0/0"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "subnet_cidr" {
  type    = string
  default = "10.0.1.0/24"
}

variable "vip_private_ip" {
  description = "Floating private IP. Empty = .100 of the subnet. Must be unused."
  type        = string
  default     = ""
}

variable "expose_public" {
  description = "true = allocate an Elastic IP that follows the VIP (public access). false = private VIP only."
  type        = bool
  default     = true
}

variable "backend_count" {
  type    = number
  default = 2
}
