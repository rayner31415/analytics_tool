from collections import deque
import re
from typing import Any

import httpx

from config import settings
from data_lake.factory import repository


def _sql_references_table(sql: str, table_name: str) -> bool:
    if not sql or not table_name:
        return False
    pattern = rf"\b{re.escape(table_name)}\b"
    return bool(re.search(pattern, sql, re.IGNORECASE))


def run_cascade_refresh(
    *,
    root_table: str,
    cascade_views: bool = True,
    cascade_analyses: bool = True,
    auth_token: str | None = None,
) -> dict[str, Any]:
    """Cascades a base table update across dependent DuckDB Materialized Views,
    SQL Views, Inflation Analyses, and Saved Statistical Analyses in topological order.
    """
    cascaded_mvs: list[str] = []
    cascaded_views: list[str] = []
    cascaded_analyses: list[str] = []
    errors: list[str] = []

    refreshed_tables: set[str] = {root_table.lower()}
    queue: deque[str] = deque([root_table.lower()])

    # 1. Materialized Views (topological BFS over _mv_metadata)
    if cascade_views:
        try:
            mv_rows = repository.conn.execute(
                "SELECT table_name, sql_definition FROM _mv_metadata"
            ).fetchall()
        except Exception:
            mv_rows = []

        mv_map = {str(t).lower(): (str(t), str(sql)) for t, sql in mv_rows}
        visited_mvs: set[str] = set()

        while queue:
            current = queue.popleft()
            for mv_lower, (mv_name, sql_def) in mv_map.items():
                if mv_lower in visited_mvs or mv_lower == current:
                    continue
                if _sql_references_table(sql_def, current):
                    visited_mvs.add(mv_lower)
                    try:
                        repository.conn.execute(sql_def)
                        cascaded_mvs.append(mv_name)
                        refreshed_tables.add(mv_lower)
                        queue.append(mv_lower)
                    except Exception as exc:
                        errors.append(f"MV {mv_name}: {exc}")

        # 2. Regular DuckDB SQL Views referencing any refreshed table/MV
        try:
            view_rows = repository.conn.execute(
                "SELECT view_name, sql FROM duckdb_views() WHERE internal = false"
            ).fetchall()
            for vname, vsql in view_rows:
                if any(_sql_references_table(str(vsql or ""), t) for t in refreshed_tables):
                    try:
                        repository.conn.execute(f"SELECT COUNT(*) FROM {vname}").fetchone()
                        cascaded_views.append(str(vname))
                    except Exception as exc:
                        errors.append(f"View {vname}: {exc}")
        except Exception:
            pass

    # 3. Saved Inflation & Statistical Analyses in core_django
    if cascade_analyses and auth_token:
        headers = {"Authorization": f"Bearer {auth_token}"}
        try:
            with httpx.Client(timeout=10.0) as client:
                # 3a. Inflation Analyses
                inf_resp = client.get(
                    f"{settings.core_django_url}/inflation-analyses/",
                    headers=headers,
                )
                if inf_resp.status_code == 200:
                    payload = inf_resp.json()
                    items = (
                        payload.get("results", payload)
                        if isinstance(payload, dict)
                        else payload
                    )
                    for item in items:
                        src_tbl = str(item.get("table_name") or "").lower()
                        mv_name = str(item.get("mv_name") or "")
                        sql_def = str(item.get("sql_definition") or "")
                        if src_tbl in refreshed_tables and sql_def and mv_name not in cascaded_mvs:
                            try:
                                repository.conn.execute(sql_def)
                                cascaded_analyses.append(f"Inflação: {item.get('name') or mv_name}")
                            except Exception as exc:
                                errors.append(f"Inflação {mv_name}: {exc}")

                # 3b. Statistical Analyses (re-run built-in analyses whose table was updated)
                stat_resp = client.get(
                    f"{settings.core_django_url}/statistical-analyses/",
                    headers=headers,
                )
                if stat_resp.status_code == 200:
                    from views.statistics.router import (
                        StatisticalAnalysisRequest,
                        _execute_analysis,
                    )

                    payload = stat_resp.json()
                    items = (
                        payload.get("results", payload)
                        if isinstance(payload, dict)
                        else payload
                    )
                    for item in items:
                        src_tbl = str(item.get("table_name") or "").lower()
                        a_type = str(item.get("analysis_type") or "")
                        if src_tbl in refreshed_tables and a_type in {
                            "sarima",
                            "sarimax",
                            "pca",
                            "correlation",
                            "kde_pdf",
                            "kde_2d",
                        }:
                            try:
                                req = StatisticalAnalysisRequest(
                                    table_name=item["table_name"],
                                    analysis_type=a_type,
                                    target_column=item.get("target_column") or None,
                                    feature_columns=item.get("feature_columns") or [],
                                    descriptive_columns=item.get("descriptive_columns") or [],
                                    order_column=item.get("order_column") or None,
                                    params=item.get("params") or {},
                                    save_as_table=item.get("output_table") or None,
                                )
                                _execute_analysis(req)
                                cascaded_analyses.append(
                                    f"Estatística: {item.get('name') or a_type}"
                                )
                            except Exception as exc:
                                errors.append(f"Estatística {item.get('name')}: {exc}")
        except Exception as exc:
            errors.append(f"Sync análises: {exc}")

    return {
        "cascaded_mvs": cascaded_mvs,
        "cascaded_views": cascaded_views,
        "cascaded_analyses": cascaded_analyses,
        "cascade_errors": errors,
    }

