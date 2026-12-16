output "endpoint" {
  description = "Host do RDS (também em /oficina/<ambiente>/db/host no SSM)."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Porta do PostgreSQL."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Nome do banco."
  value       = aws_db_instance.this.db_name
}

output "ssm_prefix" {
  description = "Prefixo no SSM Parameter Store com os dados de conexão."
  value       = local.prefixo_ssm
}

output "security_group_id" {
  description = "Security group do RDS."
  value       = aws_security_group.rds.id
}
