import '../models/methodology_input_schema.dart';

/// Unified model representing both built-in and user-created statistical
/// methodologies (MetricGate-style catalog item).
class StatisticalMethodologyItem {
  const StatisticalMethodologyItem({
    this.id,
    required this.name,
    required this.category,
    required this.summary,
    required this.engine,
    this.builtinType = '',
    required this.documentationMd,
    required this.codeTemplate,
    this.defaultParams = const {},
    this.inputFields = const [],
    this.isBuiltin = false,
    this.isOwner = false,
    this.authorEmail = '',
  });

  final int? id;
  final String name;
  final String category;
  final String summary;
  final String engine; // 'builtin' | 'python' | 'r' | 'sql'
  final String builtinType; // 'sarimax' | 'pca' | 'correlation' | 'kde_pdf' | ''
  final String documentationMd;
  final String codeTemplate;
  final Map<String, Object?> defaultParams;
  final List<MethodologyInputField> inputFields;
  final bool isBuiltin;
  final bool isOwner;
  final String authorEmail;

  factory StatisticalMethodologyItem.fromJson(Map<String, Object?> json) {
    final rawParams = json['default_params'] is Map
        ? (json['default_params'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final rawRelational = json['input_fields'];
    final rawFallback = rawParams['input_schema'];
    final rawSchema = (rawRelational is List && rawRelational.isNotEmpty)
        ? rawRelational
        : rawFallback;
    final parsedFields = rawSchema is List && rawSchema.isNotEmpty
        ? rawSchema
            .whereType<Map>()
            .map((e) => MethodologyInputField.fromJson(e.cast<String, Object?>()))
            .toList()
        : defaultCustomInputFields;

    return StatisticalMethodologyItem(
      id: (json['id'] as num?)?.toInt(),
      name: (json['name'] ?? 'Metodologia').toString(),
      category: (json['category'] ?? 'custom').toString(),
      summary: (json['summary'] ?? '').toString(),
      engine: (json['engine'] ?? 'python').toString(),
      builtinType: (json['builtin_type'] ?? '').toString(),
      documentationMd: (json['documentation_md'] ?? '').toString(),
      codeTemplate: (json['code_template'] ?? '').toString(),
      defaultParams: rawParams,
      inputFields: parsedFields,
      isBuiltin: false,
      isOwner: json['is_owner'] == true,
      authorEmail: (json['author_email'] ?? '').toString(),
    );
  }
}

const List<MethodologyInputField> defaultCustomInputFields = [
  MethodologyInputField(
    key: 'target_column',
    label: 'Coluna Alvo (Y)',
    type: MethodologyInputType.column,
    required: true,
    width: 240,
  ),
  MethodologyInputField(
    key: 'order_column',
    label: 'Ordenar por (Opcional)',
    type: MethodologyInputType.column,
    width: 240,
  ),
  MethodologyInputField(
    key: 'feature_columns',
    label: 'Variáveis Explicativas (X)',
    type: MethodologyInputType.multiColumn,
  ),
  MethodologyInputField(
    key: 'descriptive_columns',
    label: 'Colunas Descritivas no Resultado (opcional)',
    type: MethodologyInputType.multiColumn,
  ),
];

const Map<String, String> methodologyCategories = {
  'all': 'Todas',
  'time_series': 'Séries Temporais',
  'multivariate': 'Multivariada',
  'distributions': 'Distribuições',
  'regression': 'Regressão',
  'hypothesis_testing': 'Testes de Hipótese',
  'custom': 'Customizadas',
};

const String defaultCustomPythonDoc = r'''
## Regressão Linear OLS (Customizada)

Modelo linear clássico que estima a relação entre a variável alvo $Y$ e as variáveis explicativas $X_1, \dots, X_k$ minimizando a soma dos quadrados dos resíduos:

$$
\hat{y} = \beta_0 + \sum_{j=1}^{k} \beta_j x_j
$$

### Pressupostos
- Linearidade nos parâmetros
- Independência e homocedasticidade dos resíduos
- Ausência de multicolinearidade perfeita entre as features

### Bibliotecas e variáveis disponíveis no script Python
- **Bibliotecas liberadas:** `np` (`numpy`), `pd` (`pandas`), `math`, `scipy`, `stats` (`scipy.stats`), `sm` (`statsmodels.api`), `smf` (`statsmodels.formula.api`) — também aceita `import scipy...` / `import statsmodels...`
- `df`: `pandas.DataFrame` carregado do DuckDB (ou CSV local)
- `target_col`: coluna alvo selecionada (`str`)
- `feature_cols`: lista de colunas explicativas (`list[str]`)
- `desc_cols`: colunas descritivas selecionadas (`list[str]`)
- `params`: dicionário de parâmetros extras
- Atribua o resultado final a `result_df` (DataFrame) e métricas a `summary` (`dict`).
''';

const String defaultCustomPythonCode = '''
# Regressão Linear OLS com NumPy + Pandas
if not target_col or len(feature_cols) < 1:
    raise ValueError("Selecione a coluna alvo (Y) e ao menos 1 variável explicativa (X).")

use_cols = [target_col] + [c for c in feature_cols if c != target_col]
clean = df[use_cols].apply(pd.to_numeric, errors="coerce").dropna()
if len(clean) < 3:
    raise ValueError("Registros numéricos insuficientes.")

y = clean[target_col].to_numpy(dtype=float)
X = clean[feature_cols].to_numpy(dtype=float)
X_design = np.column_stack([np.ones(len(X)), X])

beta, _, _, _ = np.linalg.lstsq(X_design, y, rcond=None)
y_hat = X_design @ beta
resid = y - y_hat
ss_res = float(np.sum(resid ** 2))
ss_tot = float(np.sum((y - np.mean(y)) ** 2)) or 1.0
r2 = 1.0 - (ss_res / ss_tot)
rmse = float(np.sqrt(np.mean(resid ** 2)))

out = pd.DataFrame({
    "row_index": np.arange(1, len(y) + 1),
    "actual": np.round(y, 4),
    "predicted": np.round(y_hat, 4),
    "residual": np.round(resid, 4),
})
for dc in desc_cols:
    if dc in df.columns and dc not in out.columns:
        out[dc] = df.loc[clean.index, dc].values

result_df = out
summary = {
    "n_obs": int(len(y)),
    "r2": round(r2, 4),
    "rmse": round(rmse, 4),
    "intercept": round(float(beta[0]), 4),
}
''';

const String defaultCustomSqlCode = '''
SELECT
    {target} AS valor,
    AVG({target}) OVER () AS media_global,
    ({target} - AVG({target}) OVER ()) / NULLIF(STDDEV_SAMP({target}) OVER (), 0) AS z_score
FROM {table}
WHERE {target} IS NOT NULL
LIMIT 10000
''';

const String defaultCustomRDoc = r'''
## Regressão Linear em R (`lm`)

Ajusta um modelo linear clássico em **R nativo** via `stats::lm()`:

$$
Y = \beta_0 + \sum_{j=1}^{k} \beta_j X_j + \varepsilon
$$

### Variáveis disponíveis no script R
- `df`: `data.frame` carregado do DuckDB (ou CSV local)
- `target_col`: nome da coluna alvo (`character`)
- `feature_cols`: vetor de variáveis explicativas (`character`)
- `desc_cols`: vetor de colunas descritivas (`character`)
- `params`: `list` com parâmetros extras
- Atribua o resultado final a `result_df` (`data.frame`) e métricas a `summary` (`list`).
''';

const String defaultCustomRCode = '''
# Regressão Linear em R (base R / stats::lm)
if (is.null(target_col) || length(feature_cols) < 1) {
  stop("Selecione a coluna alvo (Y) e ao menos 1 variável explicativa (X).")
}

use_cols <- unique(c(target_col, feature_cols))
for (col in use_cols) {
  df[[col]] <- suppressWarnings(as.numeric(df[[col]]))
}
valid_idx <- complete.cases(df[, use_cols, drop = FALSE])
clean <- df[valid_idx, , drop = FALSE]
if (nrow(clean) < 3) {
  stop("Registros numéricos insuficientes.")
}

fml <- as.formula(paste0("`", target_col, "` ~ ", paste0("`", feature_cols, "`", collapse = " + ")))
fit <- lm(fml, data = clean)
sm <- summary(fit)
preds <- as.numeric(fitted(fit))
resids <- as.numeric(residuals(fit))

out <- data.frame(
  row_index = seq_len(nrow(clean)),
  actual = round(clean[[target_col]], 4),
  predicted = round(preds, 4),
  residual = round(resids, 4),
  stringsAsFactors = FALSE
)
for (dc in desc_cols) {
  if (dc %in% names(clean) && !(dc %in% names(out))) {
    out[[dc]] <- clean[[dc]]
  }
}

result_df <- out
summary <- list(
  n_obs = nrow(clean),
  r2 = round(sm\$r.squared, 4),
  adj_r2 = round(sm\$adj.r.squared, 4),
  rmse = round(sqrt(mean(resids^2)), 4)
)
''';

const List<StatisticalMethodologyItem> builtinMethodologies = [
  StatisticalMethodologyItem(
    name: 'SARIMA / SARIMAX',
    category: 'time_series',
    summary: 'Modelagem e previsão de séries temporais com sazonalidade e variáveis exógenas.',
    engine: 'builtin',
    builtinType: 'sarimax',
    isBuiltin: true,
    inputFields: [
      MethodologyInputField(
        key: 'target_column',
        label: 'Coluna Alvo (Y)',
        type: MethodologyInputType.column,
        required: true,
        width: 240,
      ),
      MethodologyInputField(
        key: 'order_column',
        label: 'Ordenar por (Temporal)',
        type: MethodologyInputType.column,
        width: 240,
      ),
      MethodologyInputField(
        key: 'p',
        label: 'AR (p)',
        type: MethodologyInputType.number,
        defaultValue: 1,
        width: 95,
      ),
      MethodologyInputField(
        key: 'd',
        label: 'Diff (d)',
        type: MethodologyInputType.number,
        defaultValue: 1,
        width: 95,
      ),
      MethodologyInputField(
        key: 'q',
        label: 'MA (q)',
        type: MethodologyInputType.number,
        defaultValue: 1,
        width: 95,
      ),
      MethodologyInputField(
        key: 'seasonal_period',
        label: 'Sazonal (s)',
        type: MethodologyInputType.number,
        defaultValue: 12,
        width: 115,
      ),
      MethodologyInputField(
        key: 'forecast_steps',
        label: 'Forecast (steps)',
        type: MethodologyInputType.number,
        defaultValue: 12,
        width: 135,
      ),
      MethodologyInputField(
        key: 'feature_columns',
        label: 'Variáveis Exógenas (X) — opcional para SARIMAX',
        type: MethodologyInputType.multiColumn,
      ),
      MethodologyInputField(
        key: 'descriptive_columns',
        label: 'Colunas Descritivas no Resultado (opcional)',
        type: MethodologyInputType.multiColumn,
      ),
    ],
    documentationMd: r'''
## SARIMA / SARIMAX (Séries Temporais)

O modelo **SARIMAX**$(p, d, q)(P, D, Q)_s$ combina componentes autorregressivos ($AR$), diferenciação integrada ($I$), médias móveis ($MA$), sazonalidade de período $s$ e regressores exógenos $X_t$:

$$
\Phi_P(B^s)\phi_p(B)(1 - B)^d(1 - B^s)^D y_t = \Theta_Q(B^s)\theta_q(B)\varepsilon_t + \beta^\top X_t
$$

### Pressupostos e Boas Práticas
- Informe uma **coluna de ordenação temporal** (`order_column`) para garantir a ordem cronológica da série.
- Use $d = 1$ quando houver tendência não-estacionária.
- Para séries mensais com ciclo anual, utilize $s = 12$.

### Interpretação das Métricas
| Métrica | Interpretação |
|---|---|
| **AIC / BIC** | Critérios de informação (menores valores indicam melhor equilíbrio ajuste vs. parcimônia). |
| **RMSE** | Erro quadrático médio na escala original da variável alvo. |
| **ci_lower / ci_upper** | Intervalo de confiança de 95% das previsões futuras. |
''',
    codeTemplate: '''
# Engine nativa FastAPI: statsmodels.tsa.statespace.sarimax.SARIMAX
# Fallback automático em NumPy (tendência linear + resíduo) quando statsmodels não está instalado.
model = SARIMAX(y, exog=exog, order=(p, d, q), seasonal_order=(1, 0, 1, seasonal_period))
res = model.fit(disp=False, maxiter=50)
forecast = res.get_forecast(steps=forecast_steps)
''',
  ),
  StatisticalMethodologyItem(
    name: 'PCA (Componentes Principais)',
    category: 'multivariate',
    summary: 'Redução de dimensionalidade via SVD padronizado e variância explicada.',
    engine: 'builtin',
    builtinType: 'pca',
    isBuiltin: true,
    inputFields: [
      MethodologyInputField(
        key: 'n_components',
        label: 'Componentes (n)',
        type: MethodologyInputType.number,
        defaultValue: 2,
        width: 150,
      ),
      MethodologyInputField(
        key: 'feature_columns',
        label: 'Colunas Numéricas para PCA (mínimo 2)',
        type: MethodologyInputType.multiColumn,
        required: true,
      ),
      MethodologyInputField(
        key: 'descriptive_columns',
        label: 'Colunas Descritivas no Resultado (opcional)',
        type: MethodologyInputType.multiColumn,
      ),
    ],
    documentationMd: r'''
## Análise de Componentes Principais (PCA)

A **PCA** projeta variáveis numéricas padronizadas $Z = \frac{X - \mu}{\sigma}$ em componentes ortogonais via decomposição em valores singulares (SVD):

$$
Z = U \Sigma V^\top, \qquad \text{Variância Explicada}_k = \frac{\sigma_k^2}{\sum_j \sigma_j^2}
$$

### Pressupostos
- Selecione ao menos **2 colunas numéricas**.
- A padronização (média 0, desvio padrão 1) é aplicada automaticamente para evitar que variáveis em escalas maiores dominem os componentes.
- Utilize **Colunas Descritivas** (ex.: categoria, produto) para colorir/agrupar os clusters de `PC1` × `PC2` no Perspective!
''',
    codeTemplate: '''
# Engine nativa FastAPI: SVD padronizado em NumPy
Z = (X - X.mean(axis=0)) / np.where(X.std(axis=0) == 0, 1.0, X.std(axis=0))
u, s, _ = np.linalg.svd(Z, full_matrices=False)
projected = u[:, :k] * s[:k]
''',
  ),
  StatisticalMethodologyItem(
    name: 'Correlação de Pearson',
    category: 'multivariate',
    summary: 'Matriz de correlação linear par-a-par pronta para Heatmap no Perspective.',
    engine: 'builtin',
    builtinType: 'correlation',
    isBuiltin: true,
    inputFields: [
      MethodologyInputField(
        key: 'feature_columns',
        label: 'Colunas Numéricas para Correlação (mínimo 2)',
        type: MethodologyInputType.multiColumn,
        required: true,
      ),
      MethodologyInputField(
        key: 'descriptive_columns',
        label: 'Colunas Descritivas no Resultado (opcional)',
        type: MethodologyInputType.multiColumn,
      ),
    ],
    documentationMd: r'''
## Matriz de Correlação de Pearson

Mede a força e direção da associação linear entre pares de variáveis numéricas $(X, Y)$:

$$
r_{XY} = \frac{\sum_{i=1}^{n}(x_i - \bar{x})(y_i - \bar{y})}{\sqrt{\sum_{i=1}^{n}(x_i - \bar{x})^2}\sqrt{\sum_{i=1}^{n}(y_i - \bar{y})^2}} \in [-1, 1]
$$

### Interpretação
- $r \approx +1$: forte correlação linear positiva.
- $r \approx 0$: ausência de correlação linear (não descarta relações não-lineares).
- $r \approx -1$: forte correlação linear negativa.
- Dica: visualize o resultado no Perspective com o plugin **ECharts Heatmap** (`group_by: feature_x`, `split_by: feature_y`, `columns: correlation`).
''',
    codeTemplate: '''
# Engine nativa FastAPI: pandas.DataFrame.corr(method="pearson")
corr = df[cols].astype(float).corr()
''',
  ),
  StatisticalMethodologyItem(
    name: 'KDE & PDF (Densidade)',
    category: 'distributions',
    summary: 'Estimativa não-paramétrica de densidade (Kernel Gaussiano) vs. Normal teórica.',
    engine: 'builtin',
    builtinType: 'kde_pdf',
    isBuiltin: true,
    inputFields: [
      MethodologyInputField(
        key: 'target_column',
        label: 'Coluna Numérica',
        type: MethodologyInputType.column,
        required: true,
        width: 240,
      ),
      MethodologyInputField(
        key: 'grid_points',
        label: 'Pontos Grid',
        type: MethodologyInputType.number,
        defaultValue: 80,
        width: 140,
      ),
      MethodologyInputField(
        key: 'descriptive_columns',
        label: 'Colunas Descritivas no Resultado (opcional)',
        type: MethodologyInputType.multiColumn,
      ),
    ],
    documentationMd: r'''
## KDE & PDF (Estimativa de Densidade de Probabilidade)

Compara a densidade empírica estimada via **Kernel Gaussiano** (largura de banda pela regra de Silverman) com a **PDF Normal** teórica:

$$
\hat{f}_h(x) = \frac{1}{n h} \sum_{i=1}^{n} K\!\left(\frac{x - x_i}{h}\right), \qquad h = 1.06\,\hat{\sigma}\,n^{-1/5}
$$

### Uso Prático
- Verifique visualmente **assimetria**, **multimodalidade** e **caudas pesadas** comparando `kde_density` e `normal_pdf` no eixo $x$ usando o gráfico **Y Line** ou **ECharts Large Scale Area**.
''',
    codeTemplate: '''
# Engine nativa FastAPI: Gaussian KDE (Silverman) + Normal PDF
bw = max(1e-6, 1.06 * std * (n ** (-1.0 / 5.0)))
kde_vals = np.mean(np.exp(-0.5 * ((grid[:, None] - vals[None, :]) / bw) ** 2), axis=1) / (bw * sqrt(2*pi))
''',
  ),
  StatisticalMethodologyItem(
    name: 'KDE 2D (Contorno)',
    category: 'distributions',
    summary: 'Densidade conjunta bivariada f(x, y) pronta para Gráfico de Contorno no Perspective.',
    engine: 'builtin',
    builtinType: 'kde_2d',
    isBuiltin: true,
    inputFields: [
      MethodologyInputField(
        key: 'target_column',
        label: 'Coluna Eixo X',
        type: MethodologyInputType.column,
        required: true,
        width: 240,
      ),
      MethodologyInputField(
        key: 'y_column',
        label: 'Coluna Eixo Y',
        type: MethodologyInputType.column,
        required: true,
        width: 240,
      ),
      MethodologyInputField(
        key: 'grid_points',
        label: 'Resolução Grid (N×N)',
        type: MethodologyInputType.number,
        defaultValue: 30,
        width: 165,
      ),
      MethodologyInputField(
        key: 'descriptive_columns',
        label: 'Colunas Descritivas no Resultado (opcional)',
        type: MethodologyInputType.multiColumn,
      ),
    ],
    documentationMd: r'''
## KDE 2D (Densidade Conjunta & Gráfico de Contorno)

Estima a função de densidade de probabilidade conjunta $\hat{f}(x, y)$ de duas variáveis numéricas usando um kernel gaussiano bivariado (`scipy.stats.gaussian_kde`, regra de Scott):

$$
\hat{f}(x, y) = \frac{1}{n} \sum_{i=1}^{n} K_H\!\left(\begin{bmatrix} x - x_i \\ y - y_i \end{bmatrix}\right)
$$

### Como visualizar no Perspective
- Selecione o plugin **`KDE 2D (Contorno)`** no Perspective Viewer.
- Deixe `Group By` vazio e mantenha as colunas **`x`**, **`y`** e **`density`** marcadas.
- As curvas de nível (iso-contornos) destacam regiões de maior concentração conjunta e multimodalidade bivariada.
''',
    codeTemplate: '''
# Engine nativa FastAPI: scipy.stats.gaussian_kde em malha 2D (N x N)
kernel = gaussian_kde(np.vstack([x, y]))
z = kernel(np.vstack([xx.ravel(), yy.ravel()])).reshape(g, g)
''',
  ),
];

