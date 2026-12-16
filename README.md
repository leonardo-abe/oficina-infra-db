# oficina-infra-db

Infraestrutura do **banco de dados gerenciado** do sistema da oficina mecânica (Tech
Challenge FIAP SOAT, Fase 3): PostgreSQL no **AWS RDS**, uma instância para homologação e
outra para produção, provisionadas com **Terraform**.

Faz parte de um projeto com 4 repositórios; a visão geral do sistema está no
[oficina-app](https://github.com/leonardo-abe/oficina-app#readme).

| Repositório | Responsabilidade |
|---|---|
| [oficina-app](https://github.com/leonardo-abe/oficina-app) | API FastAPI e deploy no Kubernetes |
| [oficina-lambda-auth](https://github.com/leonardo-abe/oficina-lambda-auth) | API Gateway e Functions serverless (autenticação por CPF, authorizer, notificação) |
| [oficina-infra-k8s](https://github.com/leonardo-abe/oficina-infra-k8s) | Cluster EKS, Datadog Agent, dashboards e monitores |
| **oficina-infra-db** (este) | Bancos PostgreSQL gerenciados (RDS) |

## Propósito

Entregar a cada ambiente um PostgreSQL gerenciado, sem acesso público, e publicar os
dados de conexão no SSM Parameter Store para que a API e a Function de autenticação os
encontrem sem depender deste repositório.

## Tecnologias

- Terraform (provider AWS 5.x), state remoto no S3 com lock nativo
- AWS RDS for PostgreSQL 16, SSM Parameter Store
- GitHub Actions, Checkov (análise de segurança do Terraform)

## Arquitetura

```mermaid
flowchart LR
    subgraph VPC["VPC default da conta"]
        subgraph SG["Security group: 5432 só a partir da VPC"]
            RDSH[("RDS oficina-homolog\nPostgreSQL 16")]
            RDSP[("RDS oficina-prod\nPostgreSQL 16")]
        end
        EKS["Pods da API (EKS)\noficina-infra-k8s / oficina-app"]
        Lambda["λ auth-cpf\noficina-lambda-auth"]
    end

    TF["Terraform\n(este repositório)"] -->|cria| RDSH
    TF -->|cria| RDSP
    TF -->|"grava host, porta, banco,\nusuário e senha"| SSM["SSM Parameter Store\n/oficina/{ambiente}/db/*"]
    SSM -->|lido no deploy| EKS
    SSM -->|lido no deploy| Lambda
    EKS -->|TLS| RDSH
    EKS -->|TLS| RDSP
    Lambda -->|TLS| RDSH
    Lambda -->|TLS| RDSP
```

## O que é criado (por ambiente)

| Recurso | Configuração |
|---|---|
| `aws_db_instance` | PostgreSQL 16, `gp3` criptografado, sem acesso público, IAM auth habilitado, logs exportados para o CloudWatch, autoscaling de disco |
| `aws_db_parameter_group` | `rds.force_ssl=1` (recusa conexão sem TLS), log de consultas acima de 500 ms e de conexões |
| `aws_security_group` | Porta 5432 aberta só para o CIDR da VPC (nós do EKS e Functions) |
| `aws_db_subnet_group` | Subnets default da VPC |
| `random_password` | Senha do usuário administrador, gerada pelo Terraform e nunca versionada |
| `aws_ssm_parameter` | `/oficina/<ambiente>/db/{host,port,name,username}` (String) e `/oficina/<ambiente>/db/password` (SecureString) |

| | Homologação | Produção |
|---|---|---|
| Identificador | `oficina-homolog` | `oficina-prod` |
| Classe | `db.t3.micro` | `db.t3.small` |
| Disco | 20 GB, até 30 GB | 20 GB, até 50 GB |
| Backups | 1 dia | 7 dias |

Os valores ficam em [`envs/homolog.tfvars`](envs/homolog.tfvars) e
[`envs/prod.tfvars`](envs/prod.tfvars). Cada ambiente tem seu próprio state
(`oficina-infra-db/<ambiente>.tfstate`), então um apply em homologação nunca toca
produção.

## Por que PostgreSQL gerenciado

- **Domínio relacional**: cliente → veículo → Ordem de Serviço → itens de serviço e peça,
  com integridade referencial entre eles.
- **Concorrência na baixa de estoque**: duas OS podem consumir a mesma peça ao mesmo
  tempo; a API usa `UPDATE` atômico condicional dentro de uma transação ACID.
- **Valores monetários exatos** com `NUMERIC`.
- **Gerenciado (RDS)** em vez de container no cluster: backup automático, atualização de
  versão, disco com autoscaling e o banco deixa de disputar CPU e memória com a API.

O diagrama ER e a justificativa completa estão no
[README do oficina-app](https://github.com/leonardo-abe/oficina-app#banco-de-dados) e em
[docs/banco-de-dados.md](https://github.com/leonardo-abe/oficina-app/blob/main/docs/banco-de-dados.md).
O schema (tabelas e índices) é criado pelas migrations Alembic da API, rodadas no deploy
do oficina-app.

## Integração com os outros repositórios

| Parâmetro no SSM | Lido por |
|---|---|
| `/oficina/<ambiente>/db/host`, `port`, `name`, `username` | oficina-app (monta o `DATABASE_URL`), oficina-lambda-auth |
| `/oficina/<ambiente>/db/password` (SecureString) | oficina-app, oficina-lambda-auth |

Ordem para subir o projeto do zero: **oficina-infra-db** e oficina-infra-k8s →
oficina-app → oficina-lambda-auth.

## CI/CD

| Evento | O que roda |
|---|---|
| Pull Request para `develop` ou `main` | `terraform fmt`, `validate`, Checkov e `plan` do ambiente de destino |
| Merge em `develop` | `apply` em **homologação** |
| Merge em `main` | `apply` em **produção** |
| Manual (Actions → terraform → Run workflow) | `apply` ou `destroy` de um ambiente (produção só a partir da `main`) |

- `main` e `develop` são protegidas: merge só por Pull Request.
- O `plan` e o `apply` automáticos só rodam com a variável de repositório
  `DEPLOY_HABILITADO=true`; sem ela, o Pull Request roda só as validações.
- O bucket do state (`oficina-tfstate-<account_id>`) é criado pelo próprio pipeline
  ([`scripts/bootstrap-state.sh`](scripts/bootstrap-state.sh)), com versionamento,
  criptografia e bloqueio de acesso público. Numa conta nova do AWS Academy não há passo
  manual.

### Secrets e variáveis

| Escopo | Nome | Observação |
|---|---|---|
| Secret do repositório | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Credenciais da sessão atual do AWS Academy (expiram em poucas horas) |
| Variável do repositório | `DEPLOY_HABILITADO` | `true` para o pipeline aplicar na AWS |

Environments `homolog` e `production` existem para separar os deploys no histórico do
GitHub; não guardam secrets.

## Executar manualmente

Requisitos: Terraform 1.10 ou mais recente, AWS CLI e credenciais da sessão do AWS
Academy exportadas (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`).

```bash
AMBIENTE=homolog   # ou prod
BUCKET=$(./scripts/bootstrap-state.sh)

terraform init -reconfigure \
  -backend-config="bucket=${BUCKET}" \
  -backend-config="key=oficina-infra-db/${AMBIENTE}.tfstate" \
  -backend-config="region=us-east-1"

terraform plan  -var-file="envs/${AMBIENTE}.tfvars"
terraform apply -var-file="envs/${AMBIENTE}.tfvars"
```

A criação de uma instância leva de 5 a 10 minutos. Para conferir:

```bash
aws ssm get-parameters-by-path --path "/oficina/${AMBIENTE}/db" --query 'Parameters[].Name'
```

Para remover: `terraform destroy -var-file="envs/${AMBIENTE}.tfvars"`.

## Segurança

- Sem endereço público; acesso só de dentro da VPC e só com TLS.
- Disco, backups e senha (SecureString) criptografados.
- Senha gerada pelo Terraform, fora do código e dos logs.
- Checkov roda em todo Pull Request. Exceções conscientes, justificadas no código:

| Regra | Motivo |
|---|---|
| Multi-AZ (`CKV_AWS_157`) | Dobra o custo; fica configurável por ambiente (`multi_az`) |
| Proteção contra exclusão (`CKV_AWS_293`) | O AWS Academy recicla a conta; o pipeline precisa destruir e recriar o banco. Numa conta permanente, produção teria `deletion_protection = true` e snapshot final |
| Enhanced monitoring (`CKV_AWS_118`) | Exige criar um IAM role, o que o AWS Academy não permite |
| Performance Insights (`CKV_AWS_353`) | Fora do escopo: consultas lentas vão para o log do RDS (`log_min_duration_statement`) e o Datadog monitora a latência na API |
| KMS CMK no SSM (`CKV_AWS_337`) | A senha usa a chave gerenciada `aws/ssm` |
| Parâmetros não criptografados (`CKV2_AWS_34`) | Host, porta, banco e usuário não são segredos |

## AWS Academy

- As credenciais expiram em poucas horas: atualize os 3 secrets `AWS_*` a cada sessão.
- A sessão pode trocar de conta, e aí os bancos e o bucket de state somem junto. Basta
  rodar o pipeline de novo (merge ou execução manual): o bucket é recriado e o Terraform
  cria os bancos do zero. Depois, rode de novo o deploy do oficina-app para aplicar as
  migrations.

## Colaboradores

<table>
  <tr>
    <td align="center">
      <a href="https://github.com/leonardo-abe">
        <img src="https://github.com/leonardo-abe.png" width="100px;" alt="Foto de Leonardo Tadanory Abe no GitHub"/>
        <br />
        <sub><b>Leonardo Tadanory Abe</b></sub>
      </a>
    </td>
  </tr>
</table>
