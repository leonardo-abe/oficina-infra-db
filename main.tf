locals {
  nome = "oficina-${var.ambiente}"
}

# A VPC default da conta é a mesma onde o oficina-infra-k8s cria o EKS e onde o
# oficina-lambda-auth coloca as Functions. Usar a VPC default (em vez de criar uma)
# evita depender de ordem entre os repositórios: cada um a encontra sozinho.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_db_subnet_group" "this" {
  name        = local.nome
  description = "Subnets do RDS ${local.nome}"
  subnet_ids  = data.aws_subnets.default.ids
}

# Só aceita conexões de dentro da VPC (nós do EKS e Functions). O banco não tem
# endereço público (publicly_accessible = false), então não há acesso pela internet.
resource "aws_security_group" "rds" {
  name        = "${local.nome}-rds"
  description = "PostgreSQL ${local.nome}: acesso apenas de dentro da VPC"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "PostgreSQL a partir da VPC (EKS e Lambda)"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  egress {
    description = "Respostas e atualizações do RDS dentro da VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }
}

resource "aws_db_parameter_group" "this" {
  name        = local.nome
  family      = "postgres${var.engine_version}"
  description = "Parametros do PostgreSQL ${local.nome}"

  # recusa conexões sem TLS
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  # registra consultas lentas (> 500 ms) no log do RDS
  parameter {
    name  = "log_min_duration_statement"
    value = "500"
  }

  parameter {
    name  = "log_connections"
    value = "1"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Sem caracteres especiais de propósito: a senha entra numa URL de conexão
# (postgresql+asyncpg://usuario:senha@host/banco) montada pelo CI da aplicação.
resource "random_password" "master" {
  length  = 32
  special = false
}

resource "aws_db_instance" "this" {
  # Exceções conscientes do Checkov (ver README, seção Segurança):
  #checkov:skip=CKV_AWS_157:Multi-AZ dobra o custo; fica configurável por ambiente (var.multi_az)
  #checkov:skip=CKV_AWS_293:AWS Academy recicla a conta; o pipeline precisa destruir e recriar o banco
  #checkov:skip=CKV_AWS_118:Enhanced monitoring exige criar um IAM role, o que o AWS Academy não permite
  #checkov:skip=CKV_AWS_353:consultas lentas vão para o log do RDS e a latência é monitorada no Datadog pela API
  identifier     = local.nome
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  db_name  = var.db_name
  username = var.db_username
  password = random_password.master.result
  port     = 5432

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  parameter_group_name   = aws_db_parameter_group.this.name
  publicly_accessible    = false
  # habilitado para permitir login por token IAM no futuro; a aplicação usa usuário e senha
  iam_database_authentication_enabled = true
  multi_az                            = var.multi_az

  backup_retention_period    = var.backup_retention_days
  backup_window              = "06:00-07:00"
  maintenance_window         = "sun:07:30-sun:08:30"
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  enabled_cloudwatch_logs_exports = ["postgresql"]

  # O AWS Academy recicla a conta entre sessões: o banco precisa poder ser destruído e
  # recriado pelo pipeline sem intervenção manual. Numa conta permanente, produção
  # teria deletion_protection = true e snapshot final.
  deletion_protection      = false
  skip_final_snapshot      = true
  delete_automated_backups = true

  apply_immediately = true
}
