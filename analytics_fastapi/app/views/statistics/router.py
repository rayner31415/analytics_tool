import asyncio
import math
import re
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from data_lake.factory import repository

router = APIRouter(prefix="/api/statistics", tags=["statistics"])

_IDENT_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def _safe_ident(name: str, label: str) -> str:
    cleaned = name.strip()
    if not _IDENT_RE.match(cleaned):
        raise HTTPException(status_code=400, detail=f"{label} inválido: {name}")
    return cleaned


class StatisticalAnalysisRequest(BaseModel):
    analysis_type: str = Field(pattern="^(sarimax|pca|correlation|kde_pdf|kde_2d)$")
    table_name: str
    target_column: str | None = None
    feature_columns: list[str] = Field(default_factory=list)
    order_column: str | None = None
    # SARIMA/SARIMAX params
    p: int = Field(default=1, ge=0, le=5)
    d: int = Field(default=1, ge=0, le=2)
    q: int = Field(default=1, ge=0, le=5)
    seasonal_period: int = Field(default=12, ge=0, le=52)
    forecast_steps: int = Field(default=12, ge=1, le=120)
    # PCA / KDE params
    n_components: int = Field(default=2, ge=1, le=10)
    grid_points: int = Field(default=80, ge=20, le=300)
    # Descriptive-only columns carried into the result without affecting calculations
    descriptive_columns: list[str] = Field(default_factory=list)
    # Optional persistence to DuckDB table
    save_as_table: str | None = None


def _to_json_scalar(val: Any) -> Any:
    if val is None:
        return None
    try:
        import pandas as pd

        if pd.isna(val):
            return None
    except Exception:
        pass
    if hasattr(val, "isoformat"):
        return val.isoformat()
    if hasattr(val, "item"):
        return val.item()
    return val


def _summarize_desc_cols(df: Any, desc_cols: list[str]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for col in desc_cols:
        if col not in df.columns:
            out[col] = None
            continue
        non_null = df[col].dropna()
        if len(non_null) == 0:
            out[col] = None
            continue
        uniques = non_null.unique()
        first_val = _to_json_scalar(uniques[0])
        if len(uniques) == 1:
            out[col] = first_val
        else:
            out[col] = f"{first_val} (+{len(uniques) - 1})"
    return out


def _run_sarimax(
    df: Any,
    target_col: str,
    exog_cols: list[str],
    desc_cols: list[str],
    p: int,
    d: int,
    q: int,
    seasonal_period: int,
    steps: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    import numpy as np

    valid_df = df.dropna(subset=[target_col]).reset_index(drop=True)
    y = valid_df[target_col].astype(float).to_numpy()
    if len(y) < 6:
        raise ValueError("São necessários ao menos 6 registros numéricos para SARIMA/SARIMAX.")

    exog = valid_df[exog_cols].astype(float).fillna(0.0).to_numpy() if exog_cols else None
    fitted_vals: list[float | None]
    forecast_vals: list[float]
    ci_low: list[float | None]
    ci_high: list[float | None]
    summary: dict[str, Any] = {"model": "SARIMAX" if exog_cols else "SARIMA", "n_obs": int(len(y))}

    try:
        from statsmodels.tsa.statespace.sarimax import SARIMAX  # type: ignore

        s_order = (1, 0, 1, seasonal_period) if seasonal_period >= 2 and len(y) >= seasonal_period * 2 else (0, 0, 0, 0)
        model = SARIMAX(
            y,
            exog=exog,
            order=(p, d, q),
            seasonal_order=s_order,
            enforce_stationarity=False,
            enforce_invertibility=False,
        )
        res = model.fit(disp=False, maxiter=50)
        fitted_vals = [float(v) for v in res.fittedvalues]
        future_exog = np.tile(exog[-1], (steps, 1)) if exog is not None else None
        fc = res.get_forecast(steps=steps, exog=future_exog)
        forecast_vals = [float(v) for v in fc.predicted_mean]
        conf = fc.conf_int()
        ci_low = [float(r[0]) for r in conf]
        ci_high = [float(r[1]) for r in conf]
        summary["aic"] = round(float(res.aic), 2)
        summary["bic"] = round(float(res.bic), 2)
        rmse = float(np.sqrt(np.mean((y - np.array(fitted_vals)) ** 2)))
        summary["rmse"] = round(rmse, 4)
    except Exception:
        # Lightweight NumPy linear-trend + AR(1) fallback when statsmodels is unavailable
        x_idx = np.arange(len(y), dtype=float)
        coef = np.polyfit(x_idx, y, 1)
        fitted_arr = np.polyval(coef, x_idx)
        resid_std = float(np.std(y - fitted_arr))
        fitted_vals = [float(v) for v in fitted_arr]
        future_x = np.arange(len(y), len(y) + steps, dtype=float)
        fc_arr = np.polyval(coef, future_x)
        forecast_vals = [float(v) for v in fc_arr]
        ci_low = [float(v - 1.96 * resid_std) for v in fc_arr]
        ci_high = [float(v + 1.96 * resid_std) for v in fc_arr]
        summary["engine"] = "numpy_fallback"
        summary["rmse"] = round(resid_std, 4)

    reserved = {"step", "kind", "actual", "fitted", "forecast", "ci_lower", "ci_upper"}
    safe_desc = [c for c in desc_cols if c not in reserved and c in valid_df.columns]
    future_desc = _extrapolate_desc_for_forecast(valid_df, safe_desc, steps)

    rows: list[dict[str, Any]] = []
    for i, actual in enumerate(y):
        row: dict[str, Any] = {
            "step": i + 1,
            "kind": "historical",
            "actual": round(float(actual), 4),
            "fitted": round(float(fitted_vals[i]), 4) if fitted_vals[i] is not None else None,
            "forecast": None,
            "ci_lower": None,
            "ci_upper": None,
        }
        for dc in safe_desc:
            row[dc] = _to_json_scalar(valid_df.iloc[i][dc])
        rows.append(row)
    for j in range(steps):
        row = {
            "step": len(y) + j + 1,
            "kind": "forecast",
            "actual": None,
            "fitted": None,
            "forecast": round(forecast_vals[j], 4),
            "ci_lower": round(ci_low[j], 4) if ci_low[j] is not None else None,
            "ci_upper": round(ci_high[j], 4) if ci_high[j] is not None else None,
        }
        for dc in safe_desc:
            vals_list = future_desc.get(dc)
            row[dc] = vals_list[j] if vals_list and j < len(vals_list) else None
        rows.append(row)
    return rows, summary


def _extrapolate_desc_for_forecast(
    valid_df: Any,
    safe_desc: list[str],
    steps: int,
) -> dict[str, list[Any]]:
    """Infers future date/year/month values for forecast rows from descriptive columns."""
    import pandas as pd

    out: dict[str, list[Any]] = {c: [None] * steps for c in safe_desc}
    if not safe_desc or len(valid_df) == 0 or steps <= 0:
        return out

    def is_year_name(name: str) -> bool:
        lo = name.lower()
        return lo in {"ano", "year", "co_ano", "yr"} or (
            ("ano" in lo or "year" in lo)
            and "mes" not in lo
            and "month" not in lo
            and "date" not in lo
            and "data" not in lo
        )

    def is_month_name(name: str) -> bool:
        lo = name.lower()
        return lo in {"mes", "month", "co_mes", "mês"} or (
            ("mes" in lo or "month" in lo or "mês" in lo)
            and "ano" not in lo
            and "year" not in lo
            and "date" not in lo
            and "data" not in lo
        )

    def is_date_like_name(name: str) -> bool:
        lo = name.lower()
        return any(
            k in lo
            for k in (
                "date",
                "data",
                "month_year",
                "year_month",
                "ano_mes",
                "mes_ano",
                "dt_",
                "timestamp",
                "periodo",
                "period",
            )
        )

    handled: set[str] = set()

    # 1. Paired (year_col, month_col) -> roll forward month by month across year boundaries
    year_col = next((c for c in safe_desc if is_year_name(c)), None)
    month_col = next((c for c in safe_desc if is_month_name(c)), None)
    if year_col and month_col:
        try:
            y_series = pd.to_numeric(valid_df[year_col], errors="coerce").dropna()
            m_series = pd.to_numeric(valid_df[month_col], errors="coerce").dropna()
            if len(y_series) > 0 and len(m_series) > 0:
                last_y = int(y_series.iloc[-1])
                last_m = int(m_series.iloc[-1])
                if 1 <= last_m <= 12:
                    fut_y: list[int] = []
                    fut_m: list[int] = []
                    for j in range(1, steps + 1):
                        total = last_y * 12 + (last_m - 1) + j
                        fut_y.append(total // 12)
                        fut_m.append((total % 12) + 1)
                    out[year_col] = fut_y
                    out[month_col] = fut_m
                    handled.add(year_col)
                    handled.add(month_col)
        except Exception:
            pass

    # 2. Standalone date / datetime / month_year / ano_mes columns
    for col in safe_desc:
        if col in handled:
            continue
        series = valid_df[col].dropna()
        if len(series) == 0:
            continue

        is_dt_dtype = pd.api.types.is_datetime64_any_dtype(series)
        sample_str = str(series.iloc[-1]).strip()

        if is_dt_dtype or is_date_like_name(col):
            fmt: str | None = None
            parsed = None
            if not is_dt_dtype:
                if re.match(r"^\d{4}-\d{2}$", sample_str):
                    fmt = "%Y-%m"
                    parsed = pd.to_datetime(series.astype(str), format="%Y-%m", errors="coerce")
                elif re.match(r"^\d{2}/\d{4}$", sample_str):
                    fmt = "%m/%Y"
                    parsed = pd.to_datetime(series.astype(str), format="%m/%Y", errors="coerce")
                elif re.match(r"^\d{2}/\d{2}/\d{4}$", sample_str):
                    fmt = "%d/%m/%Y"
                    parsed = pd.to_datetime(series.astype(str), format="%d/%m/%Y", errors="coerce")
                elif re.match(r"^\d{2}-\d{2}-\d{4}$", sample_str):
                    fmt = "%d-%m-%Y"
                    parsed = pd.to_datetime(series.astype(str), format="%d-%m-%Y", errors="coerce")
                elif re.match(r"^\d{4}-\d{2}-\d{2}$", sample_str):
                    fmt = "%Y-%m-%d"
                    parsed = pd.to_datetime(series.astype(str), format="%Y-%m-%d", errors="coerce")
                else:
                    parsed = pd.to_datetime(series, errors="coerce")
            else:
                parsed = pd.to_datetime(series, errors="coerce")

            parsed = parsed.dropna()
            if len(parsed) >= 1:
                last_dt = parsed.iloc[-1]
                diffs = parsed.diff().dropna()
                diffs = diffs[diffs > pd.Timedelta(0)]
                med_delta = diffs.median() if len(diffs) > 0 else pd.Timedelta(days=30)
                med_days = med_delta.total_seconds() / 86400.0

                fut_dates: list[Any] = []
                for j in range(1, steps + 1):
                    if 27.0 <= med_days <= 32.0:
                        next_dt = last_dt + pd.DateOffset(months=j)
                    elif 360.0 <= med_days <= 370.0:
                        next_dt = last_dt + pd.DateOffset(years=j)
                    else:
                        next_dt = last_dt + (med_delta * j)

                    if fmt:
                        fut_dates.append(next_dt.strftime(fmt))
                    else:
                        fut_dates.append(next_dt.isoformat())

                out[col] = fut_dates
                handled.add(col)
                continue

        # 3. Standalone month column (1..12)
        if is_month_name(col):
            num = pd.to_numeric(series, errors="coerce").dropna()
            if len(num) > 0:
                last_m = int(num.iloc[-1])
                if 1 <= last_m <= 12:
                    out[col] = [((last_m - 1 + j) % 12) + 1 for j in range(1, steps + 1)]
                    handled.add(col)
                    continue

        # 4. Standalone year column
        if is_year_name(col):
            num = pd.to_numeric(series, errors="coerce").dropna()
            if len(num) > 0:
                last_y = int(num.iloc[-1])
                diffs = num.diff().dropna()
                pos_diffs = diffs[diffs > 0]
                step_y = int(round(float(pos_diffs.median()))) if len(pos_diffs) > 0 else 1
                out[col] = [last_y + step_y * j for j in range(1, steps + 1)]
                handled.add(col)
                continue

        # 5. Constant descriptive column (e.g. single category/product slice)
        uniques = series.unique()
        if len(uniques) == 1:
            val = _to_json_scalar(uniques[0])
            out[col] = [val] * steps
            handled.add(col)

    return out


def _run_pca(
    df: Any,
    cols: list[str],
    desc_cols: list[str],
    n_components: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    import numpy as np

    if len(cols) < 2:
        raise ValueError("Selecione ao menos 2 colunas numéricas para PCA.")
    clean = df[cols].astype(float).dropna()
    if len(clean) < 3:
        raise ValueError("Registros insuficientes após remover nulos para PCA.")

    valid_desc_df = df.loc[clean.index]
    X = clean.to_numpy()
    mean = X.mean(axis=0)
    std = X.std(axis=0)
    std[std == 0] = 1.0
    Z = (X - mean) / std

    u, s, _ = np.linalg.svd(Z, full_matrices=False)
    k = min(n_components, len(cols), len(s))
    total_var = float(np.sum(s**2)) or 1.0
    explained = [round(float((s[i] ** 2) / total_var) * 100.0, 2) for i in range(k)]
    projected = u[:, :k] * s[:k]

    reserved = {"row_index"} | {f"PC{c_idx + 1}" for c_idx in range(k)}
    safe_desc = [c for c in desc_cols if c not in reserved and c in valid_desc_df.columns]

    rows: list[dict[str, Any]] = []
    for i in range(len(projected)):
        row: dict[str, Any] = {"row_index": i + 1}
        for dc in safe_desc:
            row[dc] = _to_json_scalar(valid_desc_df.iloc[i][dc])
        for c_idx in range(k):
            row[f"PC{c_idx + 1}"] = round(float(projected[i, c_idx]), 4)
        rows.append(row)

    summary = {
        "n_obs": int(len(clean)),
        "n_components": k,
        "explained_variance_pct": explained,
        "total_explained_pct": round(sum(explained), 2),
    }
    return rows, summary


def _run_correlation(
    df: Any,
    cols: list[str],
    desc_cols: list[str],
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    if len(cols) < 2:
        raise ValueError("Selecione ao menos 2 colunas numéricas para Correlação.")
    corr = df[cols].astype(float).corr()
    reserved = {"feature_x", "feature_y", "correlation"}
    desc_summary = _summarize_desc_cols(
        df, [c for c in desc_cols if c not in reserved]
    )
    rows: list[dict[str, Any]] = []
    max_pair = ("", "", 0.0)
    for c1 in cols:
        for c2 in cols:
            val = float(corr.loc[c1, c2])
            if math.isnan(val):
                val = 0.0
            row: dict[str, Any] = {
                "feature_x": c1,
                "feature_y": c2,
                "correlation": round(val, 4),
            }
            row.update(desc_summary)
            rows.append(row)
            if c1 != c2 and abs(val) > abs(max_pair[2]):
                max_pair = (c1, c2, round(val, 4))

    summary = {
        "features_count": len(cols),
        "strongest_pair": f"{max_pair[0]} x {max_pair[1]} ({max_pair[2]})",
    }
    return rows, summary


def _run_kde_pdf(
    df: Any,
    target_col: str,
    desc_cols: list[str],
    grid_points: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    import numpy as np

    vals = df[target_col].astype(float).dropna().to_numpy()
    if len(vals) < 3:
        raise ValueError("Registros insuficientes para calcular KDE/PDF.")

    mean = float(np.mean(vals))
    std = float(np.std(vals, ddof=1)) or 1.0
    n = len(vals)
    # Silverman's rule of thumb bandwidth
    bw = max(1e-6, 1.06 * std * (n ** (-1.0 / 5.0)))

    x_min = float(np.min(vals)) - 2 * bw
    x_max = float(np.max(vals)) + 2 * bw
    grid = np.linspace(x_min, x_max, grid_points)

    # Gaussian KDE + Normal PDF
    diffs = (grid[:, None] - vals[None, :]) / bw
    kde_vals = np.mean(np.exp(-0.5 * diffs**2), axis=1) / (bw * math.sqrt(2.0 * math.pi))
    pdf_vals = np.exp(-0.5 * ((grid - mean) / std) ** 2) / (std * math.sqrt(2.0 * math.pi))

    reserved = {"x", "kde_density", "normal_pdf"}
    desc_summary = _summarize_desc_cols(
        df, [c for c in desc_cols if c not in reserved]
    )
    rows = []
    for i in range(grid_points):
        row: dict[str, Any] = {
            "x": round(float(grid[i]), 4),
            "kde_density": round(float(kde_vals[i]), 6),
            "normal_pdf": round(float(pdf_vals[i]), 6),
        }
        row.update(desc_summary)
        rows.append(row)
    summary = {
        "n_obs": int(n),
        "mean": round(mean, 4),
        "std": round(std, 4),
        "bandwidth": round(bw, 4),
    }
    return rows, summary


def _run_kde_2d(
    df: Any,
    x_col: str,
    y_col: str,
    desc_cols: list[str],
    grid_points: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    import numpy as np

    clean = df[[x_col, y_col]].astype(float).dropna()
    if len(clean) < 5:
        raise ValueError("São necessários ao menos 5 registros numéricos para KDE 2D.")

    x = clean[x_col].to_numpy()
    y = clean[y_col].to_numpy()
    n = len(x)
    g = min(max(int(grid_points), 15), 45)

    sx = float(np.std(x, ddof=1)) or 1.0
    sy = float(np.std(y, ddof=1)) or 1.0
    pad_x = 0.5 * sx * (n ** (-1.0 / 6.0))
    pad_y = 0.5 * sy * (n ** (-1.0 / 6.0))

    xi = np.linspace(float(np.min(x)) - pad_x, float(np.max(x)) + pad_x, g)
    yi = np.linspace(float(np.min(y)) - pad_y, float(np.max(y)) + pad_y, g)
    xx, yy = np.meshgrid(xi, yi)
    positions = np.vstack([xx.ravel(), yy.ravel()])

    try:
        from scipy.stats import gaussian_kde

        kernel = gaussian_kde(np.vstack([x, y]))
        z = kernel(positions).reshape(g, g)
    except Exception:
        # Pure NumPy Scott's rule 2D Gaussian KDE fallback
        hx = max(1e-6, sx * (n ** (-1.0 / 6.0)))
        hy = max(1e-6, sy * (n ** (-1.0 / 6.0)))
        dx = (positions[0, :, None] - x[None, :]) / hx
        dy = (positions[1, :, None] - y[None, :]) / hy
        z = (
            np.mean(np.exp(-0.5 * (dx**2 + dy**2)), axis=1)
            / (2.0 * math.pi * hx * hy)
        ).reshape(g, g)

    z_max = float(np.max(z)) or 1.0
    n_levels = 8
    reserved = {"x", "y", "density", "contour_level"}
    desc_summary = _summarize_desc_cols(
        df, [c for c in desc_cols if c not in reserved]
    )

    rows: list[dict[str, Any]] = []
    for row_idx in range(g):
        for col_idx in range(g):
            d_val = float(z[row_idx, col_idx])
            lvl = min(n_levels - 1, int((d_val / z_max) * n_levels))
            rec: dict[str, Any] = {
                "x": round(float(xi[col_idx]), 4),
                "y": round(float(yi[row_idx]), 4),
                "density": round(d_val, 8),
                "contour_level": lvl,
            }
            rec.update(desc_summary)
            rows.append(rec)

    corr_xy = float(np.corrcoef(x, y)[0, 1]) if sx > 0 and sy > 0 else 0.0
    if math.isnan(corr_xy):
        corr_xy = 0.0

    summary = {
        "n_obs": int(n),
        "x_col": x_col,
        "y_col": y_col,
        "grid_size": f"{g}x{g}",
        "max_density": round(z_max, 6),
        "corr_xy": round(corr_xy, 4),
    }
    return rows, summary


def _execute_analysis(req: StatisticalAnalysisRequest) -> dict[str, Any]:
    import pandas as pd

    table = _safe_ident(req.table_name, "Tabela")
    selected_cols: list[str] = []
    if req.target_column:
        selected_cols.append(_safe_ident(req.target_column, "Coluna alvo"))
    for c in req.feature_columns:
        sc = _safe_ident(c, "Coluna")
        if sc not in selected_cols:
            selected_cols.append(sc)
    if not selected_cols:
        raise HTTPException(status_code=400, detail="Selecione ao menos uma coluna.")

    desc_cols: list[str] = []
    for c in req.descriptive_columns:
        dc = _safe_ident(c, "Coluna descritiva")
        if dc not in desc_cols:
            desc_cols.append(dc)

    query_cols = list(selected_cols)
    for dc in desc_cols:
        if dc not in query_cols:
            query_cols.append(dc)

    order_clause = ""
    if req.order_column:
        oc = _safe_ident(req.order_column, "Coluna de ordenação")
        order_clause = f" ORDER BY {oc}"

    sql = f"SELECT {', '.join(query_cols)} FROM {table}{order_clause} LIMIT 50000"
    df = repository.conn.execute(sql).df()

    if req.analysis_type == "sarimax":
        if not req.target_column:
            raise ValueError("Informe a coluna alvo para SARIMA/SARIMAX.")
        exog = [c for c in req.feature_columns if c != req.target_column]
        rows, summary = _run_sarimax(
            df,
            req.target_column,
            exog,
            desc_cols,
            req.p,
            req.d,
            req.q,
            req.seasonal_period,
            req.forecast_steps,
        )
    elif req.analysis_type == "pca":
        rows, summary = _run_pca(df, selected_cols, desc_cols, req.n_components)
    elif req.analysis_type == "correlation":
        rows, summary = _run_correlation(df, selected_cols, desc_cols)
    elif req.analysis_type == "kde_2d":
        x_col = req.target_column or (selected_cols[0] if selected_cols else None)
        y_candidates = [c for c in selected_cols if c != x_col]
        if not x_col or not y_candidates:
            raise ValueError("Selecione duas colunas numéricas distintas (Eixo X e Eixo Y) para KDE 2D.")
        rows, summary = _run_kde_2d(df, x_col, y_candidates[0], desc_cols, req.grid_points)
    else:
        target = req.target_column or selected_cols[0]
        rows, summary = _run_kde_pdf(df, target, desc_cols, req.grid_points)

    saved_table: str | None = None
    if req.save_as_table and req.save_as_table.strip():
        raw_t = re.sub(r"[^a-zA-Z0-9_]", "_", req.save_as_table.strip()).lower().strip("_")
        if raw_t:
            saved_table = raw_t if raw_t.startswith("stat_") else f"stat_{raw_t}"
            out_df = pd.DataFrame(rows)
            repository.conn.register("_tmp_stat_df", out_df)
            repository.conn.execute(
                f"CREATE OR REPLACE TABLE {saved_table} AS SELECT * FROM _tmp_stat_df"
            )
            repository.conn.unregister("_tmp_stat_df")

    return {
        "analysis_type": req.analysis_type,
        "summary": summary,
        "saved_table": saved_table,
        "row_count": len(rows),
        "rows": rows,
    }


@router.post("/run")
async def run_statistical_analysis(
    payload: StatisticalAnalysisRequest,
    user: UserContext = Depends(get_current_user),
) -> dict[str, Any]:
    if not repository.is_table_allowed(payload.table_name.strip(), user):
        raise HTTPException(
            status_code=403,
            detail=f"Acesso negado à tabela '{payload.table_name}'.",
        )
    try:
        return await asyncio.to_thread(_execute_analysis, payload)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc



class CustomMethodologyRequest(BaseModel):
    engine: str = Field(pattern="^(python|r|sql)$")
    code_template: str
    table_name: str
    target_column: str | None = None
    feature_columns: list[str] = Field(default_factory=list)
    descriptive_columns: list[str] = Field(default_factory=list)
    order_column: str | None = None
    params: dict[str, Any] = Field(default_factory=dict)
    save_as_table: str | None = None


_ALLOWED_IMPORT_ROOTS = {
    "math",
    "statistics",
    "numpy",
    "pandas",
    "scipy",
    "statsmodels",
}


def _safe_import(name: str, globals=None, locals=None, fromlist=(), level: int = 0):
    root = name.split(".", 1)[0]
    if level != 0 or root not in _ALLOWED_IMPORT_ROOTS:
        raise ValueError(
            f"Import '{name}' não permitido. Bibliotecas liberadas: "
            f"{', '.join(sorted(_ALLOWED_IMPORT_ROOTS))}."
        )
    return __import__(name, globals, locals, fromlist, level)


_SAFE_BUILTINS: dict[str, Any] = {
    "__import__": _safe_import,
    "abs": abs,
    "all": all,
    "any": any,
    "bool": bool,
    "dict": dict,
    "enumerate": enumerate,
    "float": float,
    "int": int,
    "len": len,
    "list": list,
    "max": max,
    "min": min,
    "pow": pow,
    "range": range,
    "round": round,
    "set": set,
    "sorted": sorted,
    "str": str,
    "sum": sum,
    "tuple": tuple,
    "zip": zip,
    "ValueError": ValueError,
}

_FORBIDDEN_PYTHON_TOKENS = (
    "__subclasses__",
    "__globals__",
    "__builtins__",
    "open(",
    "eval(",
    "exec(",
    "subprocess",
    "os.system",
    "shutil",
    "pathlib",
)

_FORBIDDEN_R_TOKENS = (
    "system(",
    "system2(",
    "shell(",
    "unlink(",
    "file.remove(",
    "download.file(",
    "pipe(",
    "socketConnection(",
    "Sys.setenv(",
)


def _r_str(val: str) -> str:
    escaped = val.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def _r_vec(items: list[str]) -> str:
    if not items:
        return "character(0)"
    return "c(" + ", ".join(_r_str(x) for x in items) + ")"


def _r_scalar(val: Any) -> str:
    if val is None:
        return "NULL"
    if isinstance(val, bool):
        return "TRUE" if val else "FALSE"
    if isinstance(val, (int, float)):
        return str(val)
    return _r_str(str(val))


def _run_r_methodology(
    df: Any,
    code: str,
    target: str | None,
    features: list[str],
    desc_cols: list[str],
    params: dict[str, Any],
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    import os
    import shutil
    import subprocess
    import tempfile
    import pandas as pd

    from views.notebooks.kernel_manager import resolve_rscript_bin

    rscript_bin = resolve_rscript_bin()
    if not rscript_bin:
        raise ValueError("Rscript não encontrado no servidor. Instale o R para executar metodologias em R.")

    lowered = code.lower()
    for tok in _FORBIDDEN_R_TOKENS:
        if tok.lower() in lowered:
            raise ValueError(f"Instrução não permitida na metodologia R: {tok}")

    params_items = ", ".join(
        f"{re.sub(r'[^a-zA-Z0-9_.]', '_', str(k))} = {_r_scalar(v)}"
        for k, v in params.items()
    )
    r_preamble = f"""
df <- read.csv("input.csv", stringsAsFactors = FALSE, check.names = FALSE)
target_col <- {_r_str(target) if target else "NULL"}
feature_cols <- {_r_vec(features)}
desc_cols <- {_r_vec(desc_cols)}
params <- list({params_items})
result_df <- NULL
summary <- list()
"""
    r_epilogue = """
if (is.null(result_df)) {
  stop("A metodologia R deve atribuir um data.frame a `result_df`.")
}
if (!is.data.frame(result_df)) {
  result_df <- as.data.frame(result_df)
}
write.csv(result_df, "output.csv", row.names = FALSE)
if (is.list(summary) && length(summary) > 0) {
  s_names <- names(summary)
  if (is.null(s_names)) s_names <- paste0("metric_", seq_along(summary))
  s_vals <- vapply(summary, function(x) paste(as.character(x), collapse = ", "), character(1))
  write.csv(data.frame(key = s_names, value = s_vals, stringsAsFactors = FALSE), "summary.csv", row.names = FALSE)
}
"""

    with tempfile.TemporaryDirectory(prefix="stat_r_") as tmpdir:
        input_csv = os.path.join(tmpdir, "input.csv")
        output_csv = os.path.join(tmpdir, "output.csv")
        summary_csv = os.path.join(tmpdir, "summary.csv")
        script_path = os.path.join(tmpdir, "methodology.R")

        df.to_csv(input_csv, index=False)
        with open(script_path, "w", encoding="utf-8") as f:
            f.write(r_preamble + "\n# --- User Methodology ---\n" + code + "\n" + r_epilogue)

        proc = subprocess.run(
            [rscript_bin, "--vanilla", script_path],
            cwd=tmpdir,
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
        if proc.returncode != 0:
            err_msg = (proc.stderr or proc.stdout or "Erro ao executar Rscript.").strip()
            raise ValueError(f"Erro R: {err_msg[-800:]}")

        if not os.path.exists(output_csv):
            raise ValueError("A metodologia R não gerou `result_df`.")

        out_df = pd.read_csv(output_csv)
        rows = [
            {str(k): _to_json_scalar(v) for k, v in rec.items()}
            for rec in out_df.head(50000).to_dict(orient="records")
        ]

        summary_out: dict[str, Any] = {"engine": "r", "n_rows": len(rows)}
        if os.path.exists(summary_csv):
            s_df = pd.read_csv(summary_csv)
            for rec in s_df.to_dict(orient="records"):
                k = str(rec.get("key", "")).strip()
                if k:
                    summary_out[k] = _to_json_scalar(rec.get("value"))
        return rows, summary_out


def _execute_custom_methodology(req: CustomMethodologyRequest) -> dict[str, Any]:
    import numpy as np
    import pandas as pd

    table = _safe_ident(req.table_name, "Tabela")
    target = _safe_ident(req.target_column, "Coluna alvo") if req.target_column else None
    features = [_safe_ident(c, "Coluna") for c in req.feature_columns]
    desc_cols = [_safe_ident(c, "Coluna descritiva") for c in req.descriptive_columns]
    order_col = _safe_ident(req.order_column, "Coluna de ordenação") if req.order_column else None

    code = (req.code_template or "").strip()
    if not code:
        raise ValueError("O código da metodologia está vazio.")

    rows: list[dict[str, Any]] = []
    summary: dict[str, Any] = {"engine": req.engine}

    if req.engine == "sql":
        lowered = code.lower()
        if any(
            kw in lowered
            for kw in ("drop ", "delete ", "truncate ", "alter ", "insert ", "update ", "copy ", "attach ")
        ):
            raise ValueError("Apenas consultas SELECT/WITH são permitidas em metodologias SQL.")
        rendered_sql = (
            code.replace("{table}", table)
            .replace("{target}", target or "")
            .replace("{features}", ", ".join(features))
            .replace("{desc_cols}", ", ".join(desc_cols))
            .replace("{order}", order_col or "")
        )
        for p_key, p_val in req.params.items():
            if p_key == "input_schema" or p_val is None:
                continue
            val_str = ", ".join(str(x) for x in p_val) if isinstance(p_val, list) else str(p_val)
            rendered_sql = rendered_sql.replace(f"{{{p_key}}}", val_str)
        out_df = repository.conn.execute(rendered_sql).df()
        rows = [
            {k: _to_json_scalar(v) for k, v in rec.items()}
            for rec in out_df.head(50000).to_dict(orient="records")
        ]
        summary["n_rows"] = len(rows)
        summary["n_cols"] = len(out_df.columns)
    elif req.engine == "r":
        order_clause = f" ORDER BY {order_col}" if order_col else ""
        df = repository.conn.execute(
            f"SELECT * FROM {table}{order_clause} LIMIT 50000"
        ).df()
        rows, r_summary = _run_r_methodology(
            df=df,
            code=code,
            target=target,
            features=features,
            desc_cols=desc_cols,
            params={k: v for k, v in req.params.items() if k != "input_schema"},
        )
        summary.update(r_summary)
    else:
        for tok in _FORBIDDEN_PYTHON_TOKENS:
            if tok in code:
                raise ValueError(f"Instrução não permitida na metodologia Python: {tok}")

        order_clause = f" ORDER BY {order_col}" if order_col else ""
        df = repository.conn.execute(
            f"SELECT * FROM {table}{order_clause} LIMIT 50000"
        ).df()

        env: dict[str, Any] = {
            "__builtins__": _SAFE_BUILTINS,
            "np": np,
            "pd": pd,
            "math": math,
            "df": df,
            "target_col": target,
            "feature_cols": features,
            "desc_cols": desc_cols,
            "params": {k: v for k, v in req.params.items() if k != "input_schema"},
            "result_df": None,
            "rows": None,
            "summary": {},
        }
        try:
            import scipy
            from scipy import stats as scipy_stats

            env["scipy"] = scipy
            env["stats"] = scipy_stats
        except Exception:
            pass
        try:
            import statsmodels
            import statsmodels.api as sm

            env["statsmodels"] = statsmodels
            env["sm"] = sm
            try:
                import statsmodels.formula.api as smf

                env["smf"] = smf
            except Exception:
                pass
        except Exception:
            pass
        exec(compile(code, "<methodology>", "exec"), env, env)

        raw_result_df = env.get("result_df")
        raw_rows = env.get("rows")
        raw_summary = env.get("summary")
        if isinstance(raw_summary, dict):
            summary.update({str(k): _to_json_scalar(v) for k, v in raw_summary.items()})

        if raw_result_df is not None and hasattr(raw_result_df, "to_dict"):
            rows = [
                {str(k): _to_json_scalar(v) for k, v in rec.items()}
                for rec in raw_result_df.head(50000).to_dict(orient="records")
            ]
        elif isinstance(raw_rows, list):
            rows = [
                {str(k): _to_json_scalar(v) for k, v in rec.items()}
                for rec in raw_rows[:50000]
                if isinstance(rec, dict)
            ]
        else:
            raise ValueError(
                "A metodologia Python deve atribuir um DataFrame a `result_df` ou uma lista de dicionários a `rows`."
            )
        summary.setdefault("n_rows", len(rows))

    saved_table: str | None = None
    if req.save_as_table and req.save_as_table.strip() and rows:
        raw_t = re.sub(r"[^a-zA-Z0-9_]", "_", req.save_as_table.strip()).lower().strip("_")
        if raw_t:
            saved_table = raw_t if raw_t.startswith("stat_") else f"stat_{raw_t}"
            out_df = pd.DataFrame(rows)
            repository.conn.register("_tmp_custom_stat_df", out_df)
            repository.conn.execute(
                f"CREATE OR REPLACE TABLE {saved_table} AS SELECT * FROM _tmp_custom_stat_df"
            )
            repository.conn.unregister("_tmp_custom_stat_df")

    return {
        "analysis_type": "custom",
        "summary": summary,
        "saved_table": saved_table,
        "row_count": len(rows),
        "rows": rows,
    }


@router.post("/run-custom")
async def run_custom_methodology(
    payload: CustomMethodologyRequest,
    user: UserContext = Depends(get_current_user),
) -> dict[str, Any]:
    if not repository.is_table_allowed(payload.table_name.strip(), user):
        raise HTTPException(
            status_code=403,
            detail=f"Acesso negado à tabela '{payload.table_name}'.",
        )
    try:
        return await asyncio.to_thread(_execute_custom_methodology, payload)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
