# Analytical Tools — Plataforma Analítica (Django + FastAPI/DuckDB + Flutter Web)

Plataforma analítica modular com **Data Lake (DuckDB)**, **Visualização Interativa (Perspective + ECharts + Plotly)**, **Assistente IA (LLM local GGUF)**, **Construtor de Relatórios & Dashboards**, **Calculadora de Inflação (YtD/YoY/MoM)**, **Laboratório Estatístico (Python/R/SQL)**, **Fontes de API (GET Anti-SSRF & WebSocket)**, **Orquestrador de Cargas ETL**, **Gerenciador de Repositório** e **Auditoria & Governança Hierárquica**.

---

## Arquitetura

| Serviço | Tecnologia | Função | Porta Interna |
| --- | --- | --- | --- |
| `core_django` | Django 5 + DRF + SimpleJWT + Gunicorn | Autenticação JWT, RBAC hierárquico (Agência → Cliente → Usuário), Relatórios, Dashboards, Repositório, Fontes API, Cargas ETL e Auditoria | `8000` |
| `analytics_fastapi` | FastAPI + Uvicorn + DuckDB + Perspective + `llama-cpp-python` | Motor SQL/Arrow, Inflação MV, Laboratório Estatístico, Chat IA, WebSockets em tempo real e Agendador de Cargas ETL em cascata | `8001` |
| `frontend` | Flutter Web + Nginx | SPA Flutter Web + Proxy Reverso unificado (`/django/api/` → Django, `/analytics/` → FastAPI) | `80` |

---

## Execução Local (Desenvolvimento)

Para rodar os três serviços localmente (Django na `8000`, FastAPI na `8001` e Flutter Web no Chrome):

```bash
./run_all.sh
```

---

## Deploy em Servidor Linux (Docker Compose)

### Pré-requisitos no servidor Linux
- **Docker Engine** (`>= 24.x`) e **Docker Compose Plugin** (`docker compose version`)
- Mínimo recomendado: **4 GB RAM** (ou **8 GB+ RAM** caso utilize modelo LLM GGUF local)

### 1. Clonar e configurar variáveis de ambiente

```bash
git clone <url-do-repositorio> analytics_tool
cd analytics_tool

cp .env.example .env
nano .env
```

Ajuste principalmente no arquivo `.env`:

```env
APP_PORT=80
DJANGO_SECRET_KEY=gere-uma-chave-aleatoria-com-50-caracteres-ou-mais
DJANGO_DEBUG=false
DJANGO_ALLOWED_HOSTS=analytics.suaempresa.com,127.0.0.1,localhost
DJANGO_CORS_ALLOW_ALL=false
DJANGO_CORS_ALLOWED_ORIGINS=https://analytics.suaempresa.com
DJANGO_CSRF_TRUSTED_ORIGINS=https://analytics.suaempresa.com
LLM_MODEL_PATH=/models/gemma-4-E4B-it-Q4_K_M.gguf
LLM_N_CTX=8192
```

> **Dica para gerar `DJANGO_SECRET_KEY` segura:**
> ```bash
> python3 -c "import secrets; print(secrets.token_urlsafe(50))"
> ```

### 2. (Opcional) Modelo LLM local (GGUF)

Os modelos colocados em `./get_model/models/` são montados automaticamente em `/models` (somente leitura) no container `analytics_fastapi`.

Você pode baixar um modelo via Hugging Face com o script em `get_model/` ou copiar o arquivo `.gguf` diretamente para `./get_model/models/` e atualizar `LLM_MODEL_PATH` no `.env`.

### 3. Build e inicialização em produção

```bash
docker compose up -d --build
```

Na primeira subida:
- `core_django` executa automaticamente `manage.py migrate --noinput`, `manage.py seed_demo` (criando o usuário inicial caso o banco esteja vazio) e inicia o **Gunicorn**.
- `analytics_fastapi` inicia o motor DuckDB com **1 worker** (obrigatório para respeitar o lock *single-writer* do DuckDB) e o agendador de cargas ETL.
- `frontend` compila o bundle Flutter Web em modo release apontando para os caminhos relativos `/django/api` e `/analytics` e serve tudo pela porta configurada em `APP_PORT` (padrão `80`).

### 4. Verificar saúde e logs

```bash
# Status dos containers e healthchecks
docker compose ps

# Logs em tempo real de todos os serviços
docker compose logs -f

# Logs de um serviço específico
docker compose logs -f core_django
docker compose logs -f analytics_fastapi
docker compose logs -f frontend
```

Acesse a aplicação em: `http://<IP_OU_DOMINIO_DO_SERVIDOR>:<APP_PORT>/`

---

## Persistência de Dados e Backup

Os dados são preservados em volumes Docker nomeados:

| Volume | Caminho no Container | Conteúdo |
| --- | --- | --- |
| `django_data` | `/app/data/db.sqlite3` | Usuários, agências, clientes, relatórios, dashboards, repositório, auditoria e agendamentos ETL |
| `duckdb_data` | `/app/app/data_lake` | Banco `analytics.duckdb`, tabelas carregadas, views, materialized views e `sync_schedules.json` |

### Backup rápido dos volumes

```bash
mkdir -p backups
docker compose exec -T core_django cat /app/data/db.sqlite3 > backups/db_$(date +%F).sqlite3
docker compose exec -T analytics_fastapi cat /app/app/data_lake/analytics.duckdb > backups/analytics_$(date +%F).duckdb
```

---

## Publicação com HTTPS (Proxy TLS Externo)

Como o container `frontend` já unifica SPA, API Django, API FastAPI, streaming SSE e WebSockets em uma única porta (`APP_PORT`), basta configurar `APP_PORT=8080` no `.env` e apontar seu proxy TLS (Caddy, Nginx + Certbot ou Traefik) para `http://127.0.0.1:8080`.

Exemplo com **Caddy** (`/etc/caddy/Caddyfile`):

```caddyfile
analytics.suaempresa.com {
    reverse_proxy 127.0.0.1:8080
}
```

---

## Drivers Opcionais para Cargas ETL Reais

Por padrão, conectores externos operam com fallback local/simulado caso o driver Python correspondente não esteja instalado. Para habilitar conexões reais em produção no `analytics_fastapi`, adicione os pacotes desejados em `analytics_fastapi/requirements.txt` e reconstrua (`docker compose up -d --build analytics_fastapi`):

- **Google BigQuery (Conta de Serviço JSON)**: `google-cloud-bigquery`
- **PostgreSQL**: `psycopg[binary]`
- **MySQL**: `pymysql`
- **Oracle**: `oracledb`
- **SQL Server**: `pymssql`

---

## Atualização e Manutenção

```bash
# Atualizar código e reconstruir containers sem perder volumes
git pull
docker compose up -d --build

# Reiniciar apenas um serviço
docker compose restart analytics_fastapi

# Parar todos os serviços (mantendo os dados nos volumes)
docker compose down
```

