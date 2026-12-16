# Contrato com os outros repositórios: o oficina-app e o oficina-lambda-auth leem os
# dados de conexão daqui, sem depender do state deste Terraform.
locals {
  prefixo_ssm = "/oficina/${var.ambiente}/db"

  parametros = {
    host     = aws_db_instance.this.address
    port     = tostring(aws_db_instance.this.port)
    name     = aws_db_instance.this.db_name
    username = aws_db_instance.this.username
  }
}

resource "aws_ssm_parameter" "conexao" {
  #checkov:skip=CKV2_AWS_34:host, porta, nome do banco e usuário não são segredos; a senha fica em SecureString
  for_each = local.parametros

  name        = "${local.prefixo_ssm}/${each.key}"
  description = "RDS ${local.nome}: ${each.key}"
  type        = "String"
  value       = each.value
}

resource "aws_ssm_parameter" "password" {
  #checkov:skip=CKV_AWS_337:criptografado com a chave gerenciada aws/ssm; uma CMK própria não muda o controle de acesso neste projeto
  name        = "${local.prefixo_ssm}/password"
  description = "RDS ${local.nome}: senha do usuário administrador"
  type        = "SecureString"
  value       = random_password.master.result
}
