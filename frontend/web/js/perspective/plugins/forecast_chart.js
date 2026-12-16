import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

function toNullableNumber(val) {
  if (val === null || val === undefined || val === "") return null;
  const n = Number(val);
  return Number.isFinite(n) ? n : null;
}

function findCol(cols, candidates) {
  const lowerMap = new Map(cols.map((c) => [c.toLowerCase(), c]));
  for (const cand of candidates) {
    if (lowerMap.has(cand)) return lowerMap.get(cand);
  }
  return null;
}

function isLikelyDateValue(val) {
  if (val === null || val === undefined || val === "") return false;
  if (typeof val === "number") {
    // Epoch ms between 1990 and 2100
    return val > 631152000000 && val < 4102444800000;
  }
  if (typeof val === "string") {
    return /^\d{4}-\d{2}(-\d{2})?/.test(val.trim());
  }
  return false;
}

function formatAxisDate(val, dateFormat = "auto") {
  if (val === null || val === undefined || val === "") return "";
  let d = null;
  if (typeof val === "number" && val > 631152000000 && val < 4102444800000) {
    d = new Date(val);
  } else if (typeof val === "string" && /^\d{4}-\d{2}(-\d{2})?/.test(val.trim())) {
    const raw = val.trim();
    const parts = raw.split(/[-T :]/);
    const y = Number(parts[0]);
    const m = Number(parts[1] || 1);
    const day = Number(parts[2] || 1);
    if (Number.isFinite(y) && Number.isFinite(m)) {
      d = new Date(y, m - 1, day);
    }
  }
  if (!d || Number.isNaN(d.getTime())) return String(val);

  const dd = String(d.getDate()).padStart(2, "0");
  const mm = String(d.getMonth() + 1).padStart(2, "0");
  const yyyy = d.getFullYear();

  if (dateFormat === "MM/YYYY") return `${mm}/${yyyy}`;
  if (dateFormat === "YYYY-MM-DD") return `${yyyy}-${mm}-${dd}`;
  if (dateFormat === "YYYY-MM") return `${yyyy}-${mm}`;
  return `${dd}/${mm}/${yyyy}`;
}

registerEChartsPerspectivePlugin({
  name: "Forecast (Real / Ajustado / Previsão)",
  configColumnNames: ["Valores"],
  buildOption({ categories, seriesColumns, rows, pluginConfig, isDark }) {
    const allCols =
      rows && rows.length > 0
        ? Object.keys(rows[0]).filter((k) => k !== "__ROW_PATH__")
        : seriesColumns || [];
    const activeCols =
      seriesColumns && seriesColumns.length > 0 ? seriesColumns : allCols;

    // Respect Perspective Group By (__ROW_PATH__) for X axis when present
    const hasGroupBy =
      rows &&
      rows.some(
        (r) => Array.isArray(r.__ROW_PATH__) && r.__ROW_PATH__.length > 0
      );

    // Prefer explicit date/time columns before step/index so time axis works
    // WITHOUT forcing a Group By (which collapses & sums rows).
    const dateCol =
      findCol(allCols, [
        "date",
        "data",
        "month_year",
        "ano_mes",
        "year_month",
        "period",
        "periodo",
        "competencia",
        "timestamp",
        "datetime",
        "mes",
      ]) ||
      allCols.find(
        (c) =>
          rows &&
          rows.length > 0 &&
          rows.some((r) => isLikelyDateValue(r[c]))
      ) ||
      null;

    const xCol =
      dateCol || findCol(allCols, ["step", "row_index", "x"]);
    const actualCol = findCol(activeCols, ["actual", "real", "observed", "valor_atual"]);
    const fittedCol = findCol(activeCols, ["fitted", "predicted", "pred", "estimado"]);
    const forecastCol = findCol(activeCols, ["forecast", "previsao", "projecao"]);
    const ciLowerCol = findCol(activeCols, ["ci_lower", "lower", "ic_inf"]);
    const ciUpperCol = findCol(activeCols, ["ci_upper", "upper", "ic_sup"]);

    const dateFmt = pluginConfig?.dateFormat || "auto";
    const xLabels = hasGroupBy
      ? categories
      : xCol && rows.some((r) => r[xCol] !== undefined && r[xCol] !== null)
        ? rows.map((r, i) => {
            const raw = r[xCol];
            if (raw === undefined || raw === null || raw === "") {
              return categories[i] ?? String(i + 1);
            }
            return dateCol ? formatAxisDate(raw, dateFmt) : String(raw);
          })
        : categories;

    const actualData = actualCol
      ? rows.map((r) => toNullableNumber(r[actualCol]))
      : null;
    const fittedData = fittedCol
      ? rows.map((r) => toNullableNumber(r[fittedCol]))
      : null;
    const forecastData = forecastCol
      ? rows.map((r) => toNullableNumber(r[forecastCol]))
      : null;
    const lowerData = ciLowerCol
      ? rows.map((r) => toNullableNumber(r[ciLowerCol]))
      : null;
    const upperData = ciUpperCol
      ? rows.map((r) => toNullableNumber(r[ciUpperCol]))
      : null;

    // Bridge Fitted -> Forecast & Confidence Band continuously
    if (fittedData && forecastData) {
      let lastFitted = -1;
      for (let i = fittedData.length - 1; i >= 0; i--) {
        if (fittedData[i] !== null) {
          lastFitted = i;
          break;
        }
      }
      let firstForecast = -1;
      for (let i = 0; i < forecastData.length; i++) {
        if (forecastData[i] !== null) {
          firstForecast = i;
          break;
        }
      }
      if (lastFitted >= 0 && firstForecast > lastFitted && forecastData[lastFitted] === null) {
        const bridgeVal = fittedData[lastFitted];
        forecastData[lastFitted] = bridgeVal;
        if (lowerData && upperData && lowerData[lastFitted] === null && upperData[lastFitted] === null) {
          lowerData[lastFitted] = bridgeVal;
          upperData[lastFitted] = bridgeVal;
        }
      }
    }

    // Official ECharts Confidence Band offset so stacked band works with negative values AND dataZoom
    let minVal = 0;
    for (const arr of [actualData, fittedData, forecastData, lowerData, upperData]) {
      if (!arr) continue;
      for (const v of arr) {
        if (v !== null && v < minVal) minVal = v;
      }
    }
    const baseOffset = minVal < 0 ? Math.ceil(Math.abs(minVal)) + 1 : 0;
    const shift = (arr) =>
      arr ? arr.map((v) => (v === null ? null : v + baseOffset)) : null;

    const series = [];
    const usedCols = new Set();

    // 1. Confidence Band (official ECharts L + U-L stacked ribbon)
    if (lowerData && upperData) {
      usedCols.add(ciLowerCol);
      usedCols.add(ciUpperCol);
      const bandColor = isDark
        ? "rgba(180, 180, 210, 0.24)"
        : "rgba(130, 130, 150, 0.24)";
      const lowerShifted = lowerData.map((lo, i) =>
        lo !== null && upperData[i] !== null ? lo + baseOffset : null
      );
      const bandHeight = lowerData.map((lo, i) => {
        const hi = upperData[i];
        if (lo === null || hi === null) return null;
        return Math.max(0, hi - lo);
      });

      series.push({
        name: "IC Inferior",
        type: "line",
        data: lowerShifted,
        lineStyle: { opacity: 0 },
        stack: "confidence-band",
        symbol: "none",
        showSymbol: false,
        silent: true,
        tooltip: { show: false },
      });
      series.push({
        name: "Intervalo de Confiança",
        type: "line",
        data: bandHeight,
        lineStyle: { opacity: 0 },
        areaStyle: { color: bandColor },
        stack: "confidence-band",
        symbol: "none",
        showSymbol: false,
        silent: true,
        tooltip: { show: false },
      });
    }

    // Subtle smoothing tension (0.15) avoids exaggerated spline overshoots
    // when fewer points are plotted (e.g. grouped by date).
    const smoothTension = pluginConfig?.smooth === false ? false : 0.15;

    // 2. Actual (Real) — Scatter or Line (configurable in ⚙️ Customização)
    if (actualData) {
      usedCols.add(actualCol);
      const isLine = pluginConfig?.actualMode === "line";
      series.push(
        isLine
          ? {
              name: "Actual (Real)",
              type: "line",
              smooth: smoothTension,
              showSymbol: false,
              symbol: "none",
              z: 5,
              lineStyle: { width: 2 },
              data: shift(actualData),
            }
          : {
              name: "Actual (Real)",
              type: "scatter",
              symbolSize: 6,
              z: 5,
              itemStyle: { opacity: 0.85 },
              data: shift(actualData),
            }
      );
    }

    // 3. Fitted (Ajustado) — Continuous Line
    if (fittedData) {
      usedCols.add(fittedCol);
      series.push({
        name: "Fitted (Ajustado)",
        type: "line",
        smooth: smoothTension,
        showSymbol: false,
        symbol: "none",
        z: 4,
        lineStyle: { width: 2.2 },
        data: shift(fittedData),
      });
    }

    // 4. Forecast (Previsão) — Continuous from Fitted
    if (forecastData) {
      usedCols.add(forecastCol);
      series.push({
        name: "Forecast (Previsão)",
        type: "line",
        smooth: smoothTension,
        showSymbol: false,
        symbol: "none",
        z: 4,
        lineStyle: { width: 2.5, type: "dashed" },
        data: shift(forecastData),
      });
    }

    // Fallback when table has custom column names
    if (series.length === 0) {
      for (const col of activeCols) {
        if (usedCols.has(col) || (!hasGroupBy && col === xCol)) continue;
        series.push({
          name: col,
          type: "line",
          smooth: true,
          showSymbol: false,
          symbol: "none",
          data: rows.map((r) => {
            const v = toNullableNumber(r[col]);
            return v === null ? null : v + baseOffset;
          }),
        });
      }
    }

    const legendData = series
      .map((s) => s.name)
      .filter((n) => n !== "IC Inferior");

    return {
      tooltip: {
        trigger: "axis",
        axisPointer: { type: "cross" },
        formatter(params) {
          if (!Array.isArray(params) || params.length === 0) return "";
          const idx = params[0].dataIndex;
          const lines = [`<strong>${params[0].axisValueLabel}</strong>`];
          for (const p of params) {
            if (
              p.seriesName === "IC Inferior" ||
              p.seriesName === "Intervalo de Confiança" ||
              p.value === null ||
              p.value === undefined
            ) {
              continue;
            }
            const realVal =
              typeof p.value === "number" ? p.value - baseOffset : p.value;
            const formatted =
              typeof realVal === "number" ? realVal.toFixed(3) : realVal;
            lines.push(`${p.marker} ${p.seriesName}: <strong>${formatted}</strong>`);
          }
          if (
            lowerData &&
            upperData &&
            lowerData[idx] !== null &&
            upperData[idx] !== null
          ) {
            lines.push(
              `IC 95%: <strong>[${lowerData[idx].toFixed(3)}, ${upperData[idx].toFixed(3)}]</strong>`
            );
          }
          return lines.join("<br/>");
        },
      },
      legend: {
        top: 6,
        type: "scroll",
        data: legendData,
      },
      grid: {
        left: 56,
        right: 24,
        top: 42,
        bottom: 58,
      },
      xAxis: {
        type: "category",
        boundaryGap: false,
        data: xLabels,
      },
      yAxis: {
        type: "value",
        scale: true,
        axisLabel: {
          formatter(val) {
            const realVal = Number(val) - baseOffset;
            return Number.isInteger(realVal)
              ? String(realVal)
              : realVal.toFixed(2);
          },
        },
      },
      dataZoom: [
        { type: "inside", start: 0, end: 100 },
        { type: "slider", height: 20, bottom: 8 },
      ],
      series,
    };
  },
});
