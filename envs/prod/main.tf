data "aws_ami" "debian" {
  most_recent = true
  # compte officiel Debian
  owners = ["136693071363"]

  filter {
    name = "name"
    # A figer sur le nom exact apres le premier deploiement reussi (sinon le plan change seul).
    values = ["debian-12-amd64-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

module "web" {
  source = "git::https://github.com/Radiolak/terraform-aws-web-stack.git?ref=v1.0.0"

  project               = "novasphere"
  environment           = var.environment
  vpc_id                = module.vpc.vpc_id
  subnet_ids            = module.vpc.public_subnets
  ami_id                = data.aws_ami.debian.id
  instance_type         = var.instance_type
  instance_profile_name = var.instance_profile_name

  # Les instances lisent le parametre au demarrage : il doit exister avant elles.
  depends_on = [aws_ssm_parameter.db_password]
}
