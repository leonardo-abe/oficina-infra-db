variable "ambiente" {
  description = "Ambiente provisionado: homolog ou prod. Cada um tem seu próprio state e sua própria instância RDS."
  type        = string

  validation {
    condition     = contains(["homolog", "prod"], var.ambiente)
    error_message = "ambiente deve ser \"homolog\" ou \"prod\"."
  }
}

variable "aws_region" {
  description = "Região AWS."
  type        = string
  default     = "us-east-1"
}

variable "engine_version" {
  description = "Versão major do PostgreSQL (a AWS escolhe a minor mais recente)."
  type        = string
  default     = "16"
}

variable "instance_class" {
  description = "Classe da instância RDS. O AWS Academy só permite classes pequenas (até *.medium)."
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Armazenamento inicial, em GB."
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Limite do autoscaling de armazenamento, em GB."
  type        = number
  default     = 50
}

variable "db_name" {
  description = "Nome do banco criado na instância."
  type        = string
  default     = "oficina"
}

variable "db_username" {
  description = "Usuário administrador do banco."
  type        = string
  default     = "oficina"
}

variable "backup_retention_days" {
  description = "Dias de retenção dos backups automáticos."
  type        = number
  default     = 1
}

variable "multi_az" {
  description = "Cria uma réplica standby em outra zona (failover automático)."
  type        = bool
  default     = false
}
