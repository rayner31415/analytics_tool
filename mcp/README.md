# MCP Server Local (Gemma + DuckDB)

Servidor MCP local que expõe o repositório DuckDB (`analytics_fastapi`) e integra o modelo local **Gemma** (via Ollama) para responder perguntas sobre os dados.

## Pré-requisitos
1. Instalar dependências:
   ```bash
   pip install -r requirements.txt
   ```
2. Garantir que o Ollama está rodando com o modelo Gemma:
   ```bash
   ollama run gemma3
   ```

## Executar o MCP Server
```bash
python server.py
```

Variáveis de ambiente opcionais:
- `DUCKDB_PATH`: caminho para o arquivo `.duckdb` (padrão: `../analytics_fastapi/app/data_lake/analytics.duckdb`)
- `OLLAMA_URL`: URL do Ollama (padrão: `http://localhost:11434`)
- `GEMMA_MODEL`: nome do modelo Gemma no Ollama (padrão: `gemma3`)

