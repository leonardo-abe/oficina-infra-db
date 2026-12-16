terraform {
  required_version = ">= 1.10.0"

  # State remoto no S3, um arquivo por ambiente. Bucket e key são passados no
  # "terraform init" (ver scripts/bootstrap-state.sh e o workflow), porque o nome do
  # bucket depende da conta do AWS Academy, que muda entre sessões.
  backend "s3" {
    encrypt = true
    # lock nativo do S3 (arquivo .tflock), sem tabela DynamoDB
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto       = "oficina"
      Ambiente      = var.ambiente
      Repositorio   = "oficina-infra-db"
      GerenciadoPor = "terraform"
    }
  }
}
