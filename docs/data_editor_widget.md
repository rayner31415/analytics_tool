# Documentação do Widget `data_editor` (Notebook Studio)

Widget tabular nativo, **100% offline (zero CDN externo)** e de alta performance (60 FPS, zero flicker), inspirado no `st.data_editor` do Streamlit e integrado ao kernel Python do **Notebook Studio** e ao modo **Voilà / Dashboards**.

Arquivos envolvidos:
- **Backend / Widget:** `analytics_fastapi/app/views/notebooks/widget_data_editor.py`
- **Exportação no kernel:** `analytics_fastapi/app/views/notebooks/widgets_extended.py` e `kernel_manager.py`
- **Bridge e tema no iframe:** `frontend/lib/ui/features/notebooks/widgets/notebook_output_renderer.dart`

---

## 1. Arquitetura

O `data_editor` evita recarregar o HTML ou recriar o `iframe` a cada edição. Toda interação de UI ocorre em memória no navegador (JavaScript) e sincroniza silenciosamente com o objeto Python:

```text
┌──────────────────────────────────────────────────────────────────────┐
│ Flutter Web (NotebookOutputRenderer / _HtmlWidgetOutput)             │
│  • Injeta variáveis CSS de tema (--nb-bg, --nb-fg, --nb-border, ...) │
│  • Injeta scrollbars estilo Flutter e color-scheme (dark/light)      │
│  • Expõe window._nbEmitWidgetChange(widgetId, jsonPayload)           │
└──────────────────────────┬───────────────────────────────────────────┘
                           │ postMessage (JSON)
                           ▼
┌──────────────────────────────────────────────────────────────────────┐
│ FastAPI / PythonKernelSession                                        │
│  • handle_widget_event() -> widget.fire_change(payload)              │
│  • Atualiza self._rows e self.value (DataFrame)                      │
│  • Dispara callbacks .on_cell_change() e .observe()                  │
│  • Retorna [] (sync silencioso, sem recarregar a tabela)             │
└──────────────────────────────────────────────────────────────────────┘
```

> **Importante:** se um callback retornar HTML/widget (ou usar `print()`), esse conteúdo é exibido **abaixo** da tabela em `<div id="{widget_id}_out">`, preservando a tabela intacta e sem perder foco.

---

## 2. API Pública

As funções e classes já ficam disponíveis automaticamente no namespace do kernel Python (não é necessário importar manualmente):

- `data_editor(data, ...)` — helper recomendado (equivalente ao `st.data_editor`).
- `DataEditor(data, ...)` — classe subjacente do widget (estende `_BaseWidget`).
- `column_config` — namespace com as configurações tipadas de coluna.
- `Spreadsheet(data, ...)` — atalho para `DataEditor` com grade padrão **1000 × 26** (`A`–`Z`), expandindo automaticamente se o DataFrame for maior.

### Parâmetros de `data_editor(...)` / `DataEditor(...)`

| Parâmetro | Tipo | Padrão | Descrição |
|-----------|------|--------|-----------|
| `data` | `pd.DataFrame` \| `list[dict]` \| `None` | `None` | Dados iniciais. Aceita DataFrames pandas ou listas de dicionários. |
| `num_rows` | `"dynamic"` \| `"fixed"` | `"dynamic"` | `"dynamic"` habilita `+ Linha` e exclusão (`×` no hover da coluna de índice). |
| `column_config` | `dict[str, _ColumnConfig]` | `None` | Mapeia nome da coluna para configuração explícita de editor/rótulo. |
| `disabled` | `bool` \| `list[str]` | `False` | Desabilita todas as colunas (`True`) ou apenas as listadas. |
| `default_rows` | `int` | `0` | Quantidade mínima de linhas (apenas em `DataEditor`; `Spreadsheet` usa `1000`). |
| `default_cols` | `int` | `0` | Quantidade mínima de colunas (apenas em `DataEditor`; `Spreadsheet` usa `26`). |
| `page_size` | `int` | `50` | Linhas exibidas por página no navegador (mínimo `10`). |
| `height` | `int` | `430` | Altura máxima da área rolável em pixels (mínimo `220`). |
| `description` | `str` | `"Data Editor"` | Descrição/título lógico do widget. |

### Propriedades e Métodos

| Membro | Descrição |
|--------|-----------|
| `editor.df` | Retorna o `pd.DataFrame` atualizado (linhas totalmente vazias no final são aparadas automaticamente). |
| `editor.to_dataframe()` | Mesmo retorno de `editor.df`. |
| `editor.value` | Valor atual (mantido em sincronia com `editor.df`). |
| `editor.on_cell_change(fn)` | Registra callback `fn(row, col, old_value, new_value, df_atual)`. |
| `editor.observe(fn)` | Registra observer compatível com ipywidgets: `fn({"name": "value", "old": ..., "new": ..., "owner": editor, ...})`. |

---

## 3. Referência de `column_config`

Se uma coluna não estiver em `column_config`, o widget infere o tipo automaticamente a partir das primeiras 80 linhas não vazias (`bool` → `checkbox`, numérico → `number`, `YYYY-MM-DD` → `date`, demais → `text`).

| Classe | `kind` | Parâmetros |
|--------|--------|------------|
| `TextColumn` | `text` | `label`, `disabled` |
| `NumberColumn` | `number` | `label`, `min_value`, `max_value`, `step`, `format`, `disabled` |
| `SelectboxColumn` | `select` | `label`, `options`, `required`, `disabled`, `depends_on`, `options_map` |
| `CheckboxColumn` | `checkbox` | `label`, `default`, `disabled` |
| `DateColumn` | `date` | `label`, `disabled` |
| `DatetimeColumn` | `datetime` | `label`, `disabled` |
| `ProgressColumn` | `progress` | `label`, `min_value=0`, `max_value=100` *(somente leitura)* |
| `ColorColumn` | `color` | `label`, `disabled` |
| `LinkColumn` | `link` | `label`, `disabled` |

---

## 4. Exemplos de Uso

### 4.1 Exemplo básico com `column_config` e callback
```python
df = pd.DataFrame([
    {"produto": "Notebook Pro", "categoria": "Eletrônicos", "qtd": 3, "preco": 4500.0, "ativo": True, "meta": 80},
    {"produto": "Cadeira Erg.", "categoria": "Escritório", "qtd": 10, "preco": 890.0, "ativo": False, "meta": 45},
])

editor = data_editor(
    df,
    num_rows="dynamic",
    column_config={
        "categoria": column_config.SelectboxColumn(
            "Categoria",
            options=["Eletrônicos", "Escritório", "Acessórios"],
        ),
        "qtd": column_config.NumberColumn("Quantidade", min_value=0, step=1),
        "preco": column_config.NumberColumn("Preço", format="R$ %.2f"),
        "ativo": column_config.CheckboxColumn("Ativo"),
        "meta": column_config.ProgressColumn("Meta", min_value=0, max_value=100),
    },
)

editor.on_cell_change(
    lambda row, col, old, new, df_now: print(f"[{row}, {col}] {old} -> {new}")
)
editor
```

Na célula seguinte, consuma os dados editados:
```python
df_editado = editor.df
df_editado["total"] = df_editado["qtd"] * df_editado["preco"]
df_editado
```

### 4.2 Dropdown em cascata (1 nível e multinível)
```python
df_geo = pd.DataFrame([
    {"pais": "Brasil", "estado": "SP", "cidade": "São Paulo"},
    {"pais": "Brasil", "estado": "RJ", "cidade": "Rio de Janeiro"},
])

editor_geo = data_editor(
    df_geo,
    column_config={
        "pais": column_config.SelectboxColumn("País", options=["Brasil", "Portugal"]),
        "estado": column_config.SelectboxColumn(
            "Estado / Distrito",
            depends_on="pais",
            options_map={
                "Brasil": ["SP", "RJ", "MG"],
                "Portugal": ["Lisboa", "Porto"],
            },
        ),
        "cidade": column_config.SelectboxColumn(
            "Cidade",
            depends_on="estado",
            options_map={
                "SP": ["São Paulo", "Campinas"],
                "RJ": ["Rio de Janeiro", "Niterói"],
                "MG": ["Belo Horizonte", "Uberlândia"],
                "Lisboa": ["Lisboa", "Sintra"],
                "Porto": ["Porto", "Vila Nova de Gaia"],
            },
        ),
    },
)
editor_geo
```
Ao alterar `pais`, o widget atualiza `estado` e propaga recursivamente para `cidade`, ajustando valores inválidos para a primeira opção válida e sincronizando tudo em um único `sync_edits`.

### 4.3 Integrando com `%%sql` (DuckDB)
```sql
%%sql df_base
SELECT product_category_name, qty, unit_price
FROM retail_price_2017_2026
LIMIT 20
```
```python
editor_retail = data_editor(df_base, num_rows="dynamic")
editor_retail
```

### 4.4 Planilha ampla com `Spreadsheet` (1000 × 26)
```python
planilha = Spreadsheet(df)
planilha
```
Se `df` tiver mais de 1.000 linhas ou 26 colunas, a grade expande automaticamente. `planilha.df` apara linhas completamente vazias no final.

---

## 5. Interações e Atalhos

| Ação / Atalho | Comportamento |
|---------------|---------------|
| **1 clique** | Seleciona a célula (não entra em edição). |
| **Duplo clique** ou **`Enter`** | Entra no modo de edição com o texto selecionado. |
| **`Enter`** ou **clicar fora** | Confirma a edição e sincroniza silenciosamente com Python. |
| **`Esc`** | Cancela a edição e restaura o valor anterior. |
| **Clique + arrastar** / **`Shift+Clique`** | Multiseleção retangular com borda externa contínua única. |
| **Alça `▪` (canto inf. direito da seleção)** | Preenche o intervalo arrastado com o valor da célula âncora. |
| **`Ctrl+C`** / **`Ctrl+V`** | Copia/cola intervalos em TSV (compatível com Excel/Google Sheets, com fallback `execCommand('copy')`). |
| **`Ctrl+Z`** / **`Ctrl+Y`** | Desfazer / Refazer (até 30 snapshots em memória JS). |
| **Clique no cabeçalho da coluna** | Ordena crescente (`▲`) / decrescente (`▼`). |
| **Ícone `⌕`** | Abre/fecha o campo de filtro rápido. |
| **Ícone `+`** / **`×` no hover** | Adiciona nova linha / exclui a linha (`num_rows="dynamic"`). |
| **Ícone `⇩`** | Exporta as linhas não vazias como `dados.csv`. |
| **Rodapé** | Exibe `linhas × colunas`, paginação (`‹ ›`) e `Seleção / Soma / Média`. |

*(Checkboxes, dropdowns e color pickers permanecem interativos com 1 clique.)*

---

## 6. Protocolo de Eventos (JS → Python)

Enviados via `window._nbEmitWidgetChange(widget_id, JSON.stringify(payload))`:

| `op` | Payload | Efeito no backend |
|------|---------|-------------------|
| `cell_edit` | `{op, row, col_idx, value}` | Atualiza uma célula e dispara `.on_cell_change()` e `.observe()`. |
| `sync_edits` | `{op, edits: [[row, col_idx, value], ...]}` | Aplica múltiplas edições (colagem, fill handle, dropdown em cascata). |
| `sync_rows` | `{op, rows: [[...], ...]}` | Substitui a matriz de linhas (adição/exclusão de linhas, undo/redo). |

---

## 7. Tema e Variáveis CSS

O `NotebookOutputRenderer` injeta automaticamente no `<head>` do `iframe`:

```css
:root {
  color-scheme: dark | light;
  --nb-bg: ...;
  --nb-fg: ...;
  --nb-border: ...;
  --nb-hdr: ...;
  --nb-stripe: ...;
  --nb-accent: #6366f1;
}
```

O `data_editor` consome essas variáveis diretamente (com fallback em `@media (prefers-color-scheme: light)`). As barras de rolagem dentro do `iframe` seguem o estilo minimalista do Flutter (`7px`, trilha transparente, polegar arredondado, sem setas).

---

## 8. Guia para Novas Implementações

### 8.1 Como adicionar um novo tipo de coluna (`column_config`)
1. Crie uma subclasse de `_ColumnConfig` em `widget_data_editor.py`:
   ```python
   class RatingColumn(_ColumnConfig):
       kind = "rating"

       def __init__(self, label=None, max_stars=5, disabled=False):
           super().__init__(label=label, disabled=disabled)
           self.max_stars = int(max_stars)

       def to_dict(self, col_name: str) -> dict[str, Any]:
           d = super().to_dict(col_name)
           d["max_stars"] = self.max_stars
           return d
   ```
2. Exponha a classe em `_ColumnConfigNamespace`.
3. Em `render()` (bloco `<script>`), adicione o ramo `else if (col.kind === 'rating') { ... }` emitindo `emit({op:'cell_edit', row:rIdx, col_idx:cIdx, value:newVal})`.

### 8.2 Como adicionar uma nova operação de backend
1. No JS, dispare `emit({op: 'minha_op', ...})`.
2. Em `DataEditor.fire_change()`, adicione `elif op == "minha_op": ...` mantendo `return results` (não retorne `[HTML(self.to_html())]` para evitar flicker).

### 8.3 Boas práticas ao estender o widget
- **Nunca dependa de CDN externo** — o sistema precisa funcionar offline em intranet e Windows Server/IIS.
- **Evite `innerHTML` global no widget inteiro após edições** — mantenha o estado no array JS `rows` e sincronize silenciosamente com Python.
- **Always set explicit `background-color` / `color` on native popups** (`<select>`, `<option>`) e respeite `color-scheme` para manter contraste em ambos os temas.
- **Mantenha `on_cell_change` leve** — se precisar plotar gráficos ou recalcular tabelas grandes, retorne o widget/HTML ou use `display(...)` para exibir o resultado abaixo da tabela.
- **Teste sempre com `py_compile`** após editar `widget_data_editor.py` e reinicie o `analytics_fastapi` para carregar mudanças no kernel.

