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

---

## Deploy em Windows Server (IIS)

O projeto inclui o arquivo pronto [frontend/web/web.config](frontend/web/web.config), que é copiado automaticamente para `frontend/build/web/web.config` ao compilar o Flutter Web.

### Pré-requisitos no Windows Server
1. **IIS** com o recurso **WebSocket Protocol** habilitado (*Server Manager → Add Roles and Features → Web Server (IIS) → Application Development → WebSocket Protocol*).
2. Extensões oficiais do IIS:
   - **URL Rewrite 2.1**
   - **Application Request Routing (ARR) 3.0**
   - No *IIS Manager* (nível do servidor) → **Application Request Routing Cache** → **Server Proxy Settings**:
     - Marque **Enable proxy**;
     - Defina **Time-out** como `300` segundos;
     - Defina **Response buffer threshold (KB)** como `0` (evita buffer no streaming SSE do Chat IA).
3. **Python 3.12 (64-bit)** e **Visual C++ Build Tools** (caso use `llama-cpp-python`).

### 1. Instalar dependências e configurar `.env`

No Windows, utilize **Waitress** no lugar do Gunicorn:

```powershell
cd C:\apps\analytics_tool
copy .env.example .env
notepad .env
```

Para **Intranet em HTTP**, ajuste no `.env`:
```env
DJANGO_DEBUG=false
DJANGO_ALLOWED_HOSTS=192.168.x.x,analytics.empresa.local,localhost,127.0.0.1
DJANGO_CSRF_TRUSTED_ORIGINS=http://192.168.x.x,http://analytics.empresa.local
CORE_DJANGO_URL=http://127.0.0.1:8000/api
```

Crie o ambiente virtual e instale as dependências:
```powershell
python -m venv C:\apps\analytics_tool\.venv
C:\apps\analytics_tool\.venv\Scripts\Activate.ps1

pip install -r core_django\requirements.txt waitress
pip install -r analytics_fastapi\requirements.txt
```

### 2. Registrar os Backends no Agendador de Tarefas do Windows (Task Scheduler)

Sem precisar de NSSM ou binários externos, execute como **Administrador** o script pronto em `deploy\windows\`:

```powershell
powershell -ExecutionPolicy Bypass -File C:\apps\analytics_tool\deploy\windows\register_tasks.ps1
```

Isso cria e inicia automaticamente duas tarefas (`AnalyticsCoreDjango` na porta `8000` e `AnalyticsFastAPI` na porta `8001` com `--workers 1`), configuradas com:
- Execução como `NT AUTHORITY\SYSTEM` (*estando o usuário conectado ou não*);
- Gatilho **Ao inicializar o servidor** (`AtStartup`);
- Sem limite de tempo de execução (`ExecutionTimeLimit = 0`) e reinício automático em falha;
- Logs salvos em `deploy\windows\logs\django.log` e `deploy\windows\logs\fastapi.log`.

Para parar e remover as tarefas futuramente:
```powershell
powershell -ExecutionPolicy Bypass -File C:\apps\analytics_tool\deploy\windows\unregister_tasks.ps1
```

### 3. Compilar e publicar o Frontend no IIS

```powershell
cd C:\apps\analytics_tool\frontend
flutter build web --release `
  --dart-define=CORE_DJANGO_URL=/django/api `
  --dart-define=ANALYTICS_FASTAPI_URL=/analytics
```

Copie todo o conteúdo de `frontend\build\web\` (incluindo o `web.config`) para `C:\inetpub\wwwroot\analytics_tool\`, crie o site no IIS apontando para essa pasta (HTTP porta `80` na intranet, ou HTTPS `443` se desejar).

> **Observações Windows:** libere apenas a porta `80` (ou `443`) no Firewall (mantendo `8000` e `8001` restritas a `127.0.0.1`) e garanta permissão NTFS de escrita para `SYSTEM` nas pastas do `db.sqlite3` e `analytics.duckdb`.

---

## Construção de um Novo Repositório no Data Lake (`AnalyticalRepository`)

A camada analítica do `analytics_fastapi` é desacoplada do DuckDB por meio do padrão **Repository + Factory** localizado em `analytics_fastapi/app/data_lake/`:

- [base.py](analytics_fastapi/app/data_lake/base.py): contrato abstrato `AnalyticalRepository`.
- [repository.py](analytics_fastapi/app/data_lake/repository.py): implementação padrão `DuckDBRepository`.
- [factory.py](analytics_fastapi/app/data_lake/factory.py): instancia o conector ativo com base na variável de ambiente `DATA_SOURCE_BACKEND` (padrão `duckdb`).

> **Quando criar um `AnalyticalRepository` vs. usar o Orquestrador ETL (`Cargas ETL`)?**
> - **Orquestrador ETL** (`analytics_fastapi/app/views/data_sync/connectors.py`): copia/sincroniza periodicamente tabelas de BigQuery, Oracle, SQL Server, PostgreSQL ou MySQL **para dentro do DuckDB local**, mantendo consultas em milissegundos e cascata de MVs/Análises.
> - **Novo `AnalyticalRepository`**: substitui o motor principal de consultas em tempo real (consultando diretamente BigQuery, PostgreSQL, ClickHouse, Snowflake, etc. sem replicar tudo no DuckDB).

### Passo 1 — Implementar a subclasse de `AnalyticalRepository`

Crie um novo arquivo em `analytics_fastapi/app/data_lake/` (por exemplo, `postgres_repository.py`) herdando de `AnalyticalRepository`:

```python
import re
import time
from typing import Any

import pyarrow as pa
from auth import UserContext
from .base import AnalyticalRepository

_FORBIDDEN_SQL = re.compile(
    r"\b(DROP|DELETE|INSERT|UPDATE|ALTER|CREATE|TRUNCATE|GRANT|REVOKE)\b",
    re.IGNORECASE,
)


class PostgresRepository(AnalyticalRepository):
    """Conector analítico direto para PostgreSQL respeitando governança RBAC."""

    def __init__(self, dsn: str):
        import psycopg
        self.dsn = dsn
        self._psycopg = psycopg

    def _connect(self):
        return self._psycopg.connect(self.dsn)

    def is_table_allowed(self, table_name: str, user: UserContext | None) -> bool:
        """Aplica a hierarquia Agência -> Cliente -> Usuário definida no core_django."""
        if user is None or user.role == "admin" or user.allowed_tables is None:
            return True
        return table_name.lower() in user.allowed_tables

    def _assert_sql_allowed(self, sql: str, user: UserContext) -> None:
        if _FORBIDDEN_SQL.search(sql):
            raise ValueError("Apenas consultas SELECT (somente leitura) são permitidas.")
        if user.role == "admin" or user.allowed_tables is None:
            return
        referenced = {
            m.group(1).strip('"').lower()
            for m in re.finditer(
                r"\b(?:FROM|JOIN)\s+(\"[^\"]+\"|[a-zA-Z_][a-zA-Z0-9_]*)",
                sql,
                re.IGNORECASE,
            )
        }
        for tbl in referenced:
            if not self.is_table_allowed(tbl, user):
                raise PermissionError(f"Acesso negado à tabela '{tbl}'.")

    def list_tables(self, user: UserContext | None = None) -> list[dict[str, Any]]:
        query = """
            SELECT table_name, column_name, data_type
            FROM information_schema.columns
            WHERE table_schema = 'public'
            ORDER BY table_name, ordinal_position
        """
        grouped: dict[str, list[dict[str, str]]] = {}
        with self._connect() as conn, conn.cursor() as cur:
            cur.execute(query)
            for tbl, col, dtype in cur.fetchall():
                if not self.is_table_allowed(tbl, user):
                    continue
                grouped.setdefault(tbl, []).append({"name": col, "type": dtype})
        return [
            {"table": tbl, "columns": cols}
            for tbl, cols in grouped.items()
        ]

    def execute_query(self, sql: str, user: UserContext) -> dict[str, Any]:
        self._assert_sql_allowed(sql, user)
        t0 = time.perf_counter()
        with self._connect() as conn, conn.cursor() as cur:
            cur.execute(sql)
            cols = [desc[0] for desc in (cur.description or [])]
            rows = [dict(zip(cols, r)) for r in cur.fetchall()]
        return {
            "columns": cols,
            "rows": rows,
            "row_count": len(rows),
            "elapsed_ms": round((time.perf_counter() - t0) * 1000, 2),
        }

    def execute_query_arrow(self, sql: str, user: UserContext) -> bytes:
        """Retorna stream Apache Arrow IPC (usado pelo Perspective Viewer)."""
        result = self.execute_query(sql, user)
        table = pa.Table.from_pylist(result["rows"])
        sink = pa.BufferOutputStream()
        with pa.ipc.new_stream(sink, table.schema) as writer:
            writer.write_table(table)
        return sink.getvalue().to_pybytes()
```

### Passo 2 — Registrar o novo repositório na Factory

Edite `analytics_fastapi/app/data_lake/factory.py`:

```python
import os

from .base import AnalyticalRepository
from .postgres_repository import PostgresRepository
from .repository import DuckDBRepository


def create_repository() -> AnalyticalRepository:
    backend = os.environ.get("DATA_SOURCE_BACKEND", "duckdb").lower()
    if backend == "duckdb":
        return DuckDBRepository()
    if backend == "postgres":
        return PostgresRepository(dsn=os.environ["POSTGRES_DSN"])
    raise ValueError(f"Conector '{backend}' ainda não implementado.")


repository: AnalyticalRepository = create_repository()
```

### Passo 3 — Ativar via variável de ambiente

Adicione no `.env` (ou no serviço NSSM / `docker-compose.yml`):

```env
DATA_SOURCE_BACKEND=postgres
POSTGRES_DSN=postgresql://usuario:senha@host:5432/meubanco
```

### Checklist de compatibilidade ao criar um novo repositório
- **Governança RBAC**: sempre filtre `list_tables` e valide `execute_query` / `execute_query_arrow` usando `user.allowed_tables` — assim **Data Lake**, **Visual IA**, **Relatórios** e o **Assistente LLM** herdam automaticamente as restrições de Agência → Cliente → Usuário.
- **Somente leitura**: bloqueie comandos DDL/DML (`DROP`, `DELETE`, `UPDATE`, `INSERT`, `ALTER`, `TRUNCATE`) em consultas de usuários.
- **Formato Arrow**: implementar `execute_query_arrow` garante que o `PerspectiveViewerWidget` no frontend carregue dezenas de milhares de linhas com alta performance.
- **Upload temporário de CSV (opcional)**: sobrescreva `load_user_csv(...)` e `clear_user_session(...)` caso queira permitir uploads temporários por usuário nesse motor.

---

## Notebook Studio (Python & R) — Atalhos de Teclado

O editor das células de código utiliza **CodeMirror 6** com atalhos inspirados no **JupyterLab** e no **Visual Studio Code**:

### Modo Comando e Execução (JupyterLab)
| Atalho | Ação |
| --- | --- |
| `Ctrl + Enter` (ou `Cmd + Enter`) | Executa a célula atual |
| `Esc` | Sai da edição e entra no **Modo Comando** |
| `Esc` + `A` | Insere uma célula de código **acima** da célula selecionada |
| `Esc` + `B` | Insere uma célula de código **abaixo** da célula selecionada |
| `Esc` + `D` | Exclui a célula selecionada |

### Edição de Código (VS Code)
| Atalho | Ação |
| --- | --- |
| `Alt + Arrastar` | Seleção **multi-coluna / retangular** (box selection) |
| `Ctrl + D` | Seleciona a próxima ocorrência (múltiplos cursores) |
| `Ctrl + Shift + L` | Seleciona todas as ocorrências do trecho selecionado |
| `Shift + Alt + ↓` / `↑` | **Duplica a linha** abaixo / acima |
| `Alt + ↓` / `↑` | **Move a linha** para baixo / cima |
| `Ctrl + /` | Comenta / descomenta a linha ou seleção |
| `Ctrl + Shift + K` | Exclui a linha atual |
| `Ctrl + F` | Localizar e substituir dentro da célula |
| `Tab` / `Shift + Tab` | Indentar / desindentar |
| `Ctrl + Space` | Aciona o autocomplete contextual (Python / R / DuckDB) |

> **Dica:** todos os gráficos estáticos gerados em **Python** (Matplotlib/Seaborn) ou **R** (base R/`ggplot2`) exibem o botão **`Baixar PNG`** / **`Baixar JPG`** no canto superior direito. Gráficos **Plotly** possuem download PNG nativo na barra do gráfico.



