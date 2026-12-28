import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";
import { COLOR_PALETTES, formatStyledNumber } from "./echarts_style_panel.js";

function quantile(sorted, p) {
  const n = sorted.length;
  if (n === 0) return 0;
  if (n === 1) return sorted[0];
  const idx = (n - 1) * p;
  const lo = Math.floor(idx);
  const hi = Math.ceil(idx);
  const frac = idx - lo;
  return sorted[lo] + (sorted[hi] - sorted[lo]) * frac;
}

/**
 * Computes Tukey 5-number summary [whiskerLow, Q1, median, Q3, whiskerHigh]
 * plus outliers outside [Q1 - 1.5*IQR, Q3 + 1.5*IQR].
 */
function computeBoxplot(values) {
  if (!values || values.length === 0) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const q1 = quantile(sorted, 0.25);
  const median = quantile(sorted, 0.5);
  const q3 = quantile(sorted, 0.75);
  const iqr = q3 - q1;
  const lowerFence = q1 - 1.5 * iqr;
  const upperFence = q3 + 1.5 * iqr;

  const inliers = [];
  const outliers = [];
  for (const v of sorted) {
    if (v < lowerFence || v > upperFence) {
      outliers.push(v);
    } else {
      inliers.push(v);
    }
  }

  const whiskerLow = inliers.length > 0 ? inliers[0] : sorted[0];
  const whiskerHigh = inliers.length > 0 ? inliers[inliers.length - 1] : sorted[sorted.length - 1];

  return {
    box: [whiskerLow, q1, median, q3, whiskerHigh],
    outliers,
    count: sorted.length,
  };
}

registerEChartsPerspectivePlugin({
  name: "Boxplot (ECharts)",
  configColumnNames: ["values"],
  unaggregated: true,
  buildOption({ rows, seriesColumns, viewConfig = {}, pluginConfig = {}, isDark = false }) {
    const sample = rows[0] || {};
    const keys = Object.keys(sample);
    const mutedColor = isDark ? "#94a3b8" : "#64748b";
    const textColor = isDark ? "#e2e8f0" : "#1e293b";
    const palette = COLOR_PALETTES[pluginConfig.palette] || COLOR_PALETTES.default;

    const groupByCols = Array.isArray(viewConfig.group_by)
      ? viewConfig.group_by.filter((c) => keys.includes(c))
      : [];
    const splitByCols = Array.isArray(viewConfig.split_by)
      ? viewConfig.split_by.filter((c) => keys.includes(c))
      : [];
    const labelCols = new Set([...groupByCols, ...splitByCols]);

    const configuredNumeric = Array.isArray(viewConfig.columns)
      ? viewConfig.columns.filter(
          (c) =>
            keys.includes(c) &&
            !labelCols.has(c) &&
            rows.some((r) => typeof r[c] === "number" && Number.isFinite(r[c]))
        )
      : [];

    const metricCols = configuredNumeric.length > 0
      ? configuredNumeric
      : seriesColumns.filter((c) => !String(c).includes("|") && !labelCols.has(c));

    if (metricCols.length === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Selecione ao menos 1 coluna numérica (e opcionalmente Group By / Split By).",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    const rowLabel = (row, cols) => {
      const parts = cols
        .map((c) => row[c])
        .filter((v) => v != null && v !== "")
        .map(String);
      return parts.length > 0 ? parts.join(" / ") : "Outros";
    };

    // Determine X-axis categories and series (split) names
    const hasGroup = groupByCols.length > 0;
    const hasSplit = splitByCols.length > 0;

    // buckets: Map<seriesName, Map<categoryName, number[]>>
    const buckets = new Map();
    const categoriesSet = new Set();

    const pushVal = (sName, catName, val) => {
      categoriesSet.add(catName);
      if (!buckets.has(sName)) buckets.set(sName, new Map());
      const catMap = buckets.get(sName);
      if (!catMap.has(catName)) catMap.set(catName, []);
      catMap.get(catName).push(val);
    };

    for (const row of rows) {
      const groupName = hasGroup ? rowLabel(row, groupByCols) : null;
      const splitName = hasSplit ? rowLabel(row, splitByCols) : null;

      for (const mCol of metricCols) {
        const raw = row[mCol];
        if (raw == null || raw === "") continue;
        const val = Number(raw);
        if (!Number.isFinite(val)) continue;

        let catName;
        let sName;
        if (hasGroup && hasSplit) {
          catName = groupName;
          sName = metricCols.length > 1 ? `${splitName} (${mCol})` : splitName;
        } else if (hasGroup) {
          catName = groupName;
          sName = mCol;
        } else if (hasSplit) {
          catName = splitName;
          sName = mCol;
        } else {
          catName = mCol;
          sName = "Distribuição";
        }
        pushVal(sName, catName, val);
      }
    }

    const categories = Array.from(categoriesSet).sort((a, b) =>
      String(a).localeCompare(String(b))
    );

    if (categories.length === 0 || buckets.size === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Nenhum valor numérico válido encontrado para calcular o boxplot.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    const countsBySeries = new Map();
    const series = [];
    const seriesEntries = Array.from(buckets.entries());

    seriesEntries.forEach(([sName, catMap], sIdx) => {
      const color = palette[sIdx % palette.length];
      const boxData = [];
      const outlierPoints = [];
      const counts = [];

      categories.forEach((cat, cIdx) => {
        const vals = catMap.get(cat);
        if (!vals || vals.length === 0) {
          boxData.push(null);
          counts.push(0);
          return;
        }
        const res = computeBoxplot(vals);
        boxData.push(res.box);
        counts.push(res.count);
        for (const outVal of res.outliers) {
          outlierPoints.push([cIdx, outVal]);
        }
      });

      countsBySeries.set(sName, counts);

      series.push({
        name: sName,
        type: "boxplot",
        data: boxData,
        itemStyle: {
          color: isDark ? "rgba(148,163,184,0.16)" : "rgba(15,23,42,0.08)",
          borderColor: color,
          borderWidth: 2,
        },
        emphasis: {
          itemStyle: {
            borderWidth: 2.5,
          },
        },
      });

      if (outlierPoints.length > 0) {
        series.push({
          name: `${sName} (Outliers)`,
          type: "scatter",
          data: outlierPoints,
          symbolSize: 6,
          itemStyle: {
            color,
            opacity: 0.72,
          },
        });
      }
    });

    const fmt = (v) => formatStyledNumber(v, pluginConfig);

    return {
      tooltip: {
        trigger: "item",
        axisPointer: { type: "shadow" },
        formatter: (params) => {
          if (params.seriesType === "scatter") {
            const val = Array.isArray(params.value) ? params.value[1] : params.value;
            const cat = Array.isArray(params.value) ? categories[params.value[0]] : params.name;
            return `<strong>${cat}</strong><br/>${params.seriesName}: <strong>${fmt(val)}</strong>`;
          }
          const d = Array.isArray(params.value) ? params.value : [];
          // ECharts boxplot value array is [index, min, Q1, median, Q3, max]
          const offset = d.length >= 6 ? 1 : 0;
          const counts = countsBySeries.get(params.seriesName) || [];
          const n = counts[params.dataIndex] ?? "";
          return [
            `<strong>${params.name}</strong>`,
            `<span>${params.seriesName}${n !== "" ? ` (n=${n})` : ""}</span>`,
            `Máx: <strong>${fmt(d[offset + 4])}</strong>`,
            `Q3: <strong>${fmt(d[offset + 3])}</strong>`,
            `Mediana: <strong>${fmt(d[offset + 2])}</strong>`,
            `Q1: <strong>${fmt(d[offset + 1])}</strong>`,
            `Mín: <strong>${fmt(d[offset + 0])}</strong>`,
          ].join("<br/>");
        },
      },
      legend: {
        show: pluginConfig.showLegend !== false,
        top: 4,
        textStyle: { color: textColor },
      },
      dataZoom: [
        { type: "inside", xAxisIndex: 0, filterMode: "none" },
        ...(pluginConfig.showDataZoom
          ? [{ type: "slider", xAxisIndex: 0, height: 18, bottom: 4 }]
          : []),
      ],
      grid: {
        left: 60,
        right: 24,
        top: 44,
        bottom: pluginConfig.showDataZoom ? 64 : 46,
        containLabel: false,
      },
      xAxis: {
        type: "category",
        data: categories,
        boundaryGap: true,
        splitLine: { show: false },
        axisLabel: { color: mutedColor },
      },
      yAxis: {
        type: "value",
        splitLine: { show: pluginConfig.showGrid !== false },
        axisLabel: {
          color: mutedColor,
          formatter: (v) => fmt(v),
        },
      },
      series,
    };
  },
});

