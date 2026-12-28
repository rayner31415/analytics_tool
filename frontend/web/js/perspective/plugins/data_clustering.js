import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";
import { COLOR_PALETTES, formatStyledNumber } from "./echarts_style_panel.js";

/**
 * Lightweight client-side K-Means clustering on normalized (x, y) coordinates.
 * Used automatically when no explicit cluster/split column is provided.
 */
function runKMeans(points, k, maxIter = 25) {
  const n = points.length;
  if (n === 0) return [];
  const clusters = Math.max(1, Math.min(k, n));

  let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
  for (const p of points) {
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }
  const spanX = maxX - minX || 1;
  const spanY = maxY - minY || 1;

  const norm = points.map((p) => [(p.x - minX) / spanX, (p.y - minY) / spanY]);

  // Deterministic spread initialization (evenly spaced indices)
  const centroids = [];
  for (let i = 0; i < clusters; i++) {
    const idx = Math.floor((i * (n - 1)) / Math.max(1, clusters - 1));
    centroids.push([norm[idx][0], norm[idx][1]]);
  }

  const assignments = new Array(n).fill(0);
  for (let iter = 0; iter < maxIter; iter++) {
    let changed = false;
    for (let i = 0; i < n; i++) {
      const [px, py] = norm[i];
      let best = 0;
      let bestDist = Infinity;
      for (let c = 0; c < clusters; c++) {
        const dx = px - centroids[c][0];
        const dy = py - centroids[c][1];
        const d = dx * dx + dy * dy;
        if (d < bestDist) {
          bestDist = d;
          best = c;
        }
      }
      if (assignments[i] !== best) {
        assignments[i] = best;
        changed = true;
      }
    }
    if (!changed) break;

    const sumX = new Array(clusters).fill(0);
    const sumY = new Array(clusters).fill(0);
    const count = new Array(clusters).fill(0);
    for (let i = 0; i < n; i++) {
      const c = assignments[i];
      sumX[c] += norm[i][0];
      sumY[c] += norm[i][1];
      count[c] += 1;
    }
    for (let c = 0; c < clusters; c++) {
      if (count[c] > 0) {
        centroids[c][0] = sumX[c] / count[c];
        centroids[c][1] = sumY[c] / count[c];
      }
    }
  }

  return assignments;
}

registerEChartsPerspectivePlugin({
  name: "Data Clustering (Scatter)",
  configColumnNames: ["x", "y", "size"],
  unaggregated: true,
  buildOption({ rows, seriesColumns, viewConfig = {}, pluginConfig = {}, isDark = false }) {
    const sample = rows[0] || {};
    const keys = Object.keys(sample);
    const mutedColor = isDark ? "#94a3b8" : "#64748b";
    const textColor = isDark ? "#e2e8f0" : "#1e293b";

    const groupByCols = Array.isArray(viewConfig.group_by) ? viewConfig.group_by : [];
    const splitByCols = Array.isArray(viewConfig.split_by) ? viewConfig.split_by : [];
    const labelCols = [...groupByCols, ...splitByCols].filter((c) => keys.includes(c));
    const configuredCols = Array.isArray(viewConfig.columns)
      ? viewConfig.columns.filter((c) => keys.includes(c) && !labelCols.includes(c))
      : [];

    // Use the exact slot order (x, y, size) without aggregating coordinates
    const baseNumeric = configuredCols.length > 0
      ? configuredCols
      : seriesColumns.filter((c) => !String(c).includes("|") && !labelCols.includes(c));
    const xCol = baseNumeric[0] || seriesColumns[0] || null;
    const yCol = baseNumeric[1] || seriesColumns[1] || null;
    const sizeCol = baseNumeric[2] || seriesColumns[2] || null;

    if (!xCol || !yCol) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Selecione ao menos 2 colunas numéricas (X, Y) e opcionalmente uma 3ª para o tamanho.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    // Prefer Perspective's explicit Group By / Split By columns directly on raw rows,
    // then __ROW_PATH__, then known label column names.
    const hasRowPath = keys.includes("__ROW_PATH__");
    const hasNonEmptyRowPath =
      hasRowPath &&
      rows.some(
        (r) => Array.isArray(r.__ROW_PATH__) && r.__ROW_PATH__.length > 0
      );
    const hasExplicitGroupCols = labelCols.length > 0;
    const fallbackLabelCol = hasNonEmptyRowPath
      ? "__ROW_PATH__"
      : keys.find(
          (k) =>
            k !== "__ROW_PATH__" &&
            k !== xCol &&
            k !== yCol &&
            k !== sizeCol &&
            /cluster|group|grupo|class|classe|label|segment|category|categoria|kind|tipo/i.test(k)
        ) || null;

    // Extract raw, unaggregated points
    const points = [];
    for (const row of rows) {
      if (
        !hasExplicitGroupCols &&
        hasNonEmptyRowPath &&
        (!Array.isArray(row.__ROW_PATH__) || row.__ROW_PATH__.length === 0)
      ) {
        continue;
      }
      const x = Number(row[xCol]);
      const y = Number(row[yCol]);
      if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
      const rawSize = sizeCol ? Number(row[sizeCol]) : NaN;
      const sizeVal = Number.isFinite(rawSize) ? rawSize : null;
      let label = null;
      if (hasExplicitGroupCols) {
        const parts = labelCols
          .map((c) => row[c])
          .filter((v) => v != null && v !== "")
          .map(String);
        label = parts.length > 0 ? parts.join(" / ") : null;
      } else if (fallbackLabelCol) {
        const rawLbl = row[fallbackLabelCol];
        label = Array.isArray(rawLbl)
          ? rawLbl.filter((v) => v != null && v !== "").join(" / ")
          : rawLbl != null && rawLbl !== ""
            ? String(rawLbl)
            : null;
      }
      points.push({ x, y, size: sizeVal, label });
    }

    if (points.length === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Nenhum ponto numérico válido encontrado para X e Y.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    // Use explicit Group By / label column whenever present; otherwise run K-Means
    const distinctLabels = new Set(points.map((p) => p.label).filter(Boolean));
    const useExplicit = hasExplicitGroupCols || hasNonEmptyRowPath
      ? distinctLabels.size >= 1
      : distinctLabels.size >= 2 && distinctLabels.size <= 60;

    const groups = new Map();
    if (useExplicit) {
      for (const p of points) {
        const k = p.label || "Outros";
        if (!groups.has(k)) groups.set(k, []);
        groups.get(k).push(p);
      }
    } else {
      const k = Math.max(2, Math.min(5, Math.round(Math.sqrt(points.length / 12))));
      const assignments = runKMeans(points, k);
      points.forEach((p, idx) => {
        const name = `Cluster ${assignments[idx] + 1}`;
        if (!groups.has(name)) groups.set(name, []);
        groups.get(name).push(p);
      });
    }

    // Size scaling: bubble area proportional to |value| (8px .. 44px diameter)
    const sizeValues = points
      .map((p) => (p.size != null ? Math.abs(p.size) : NaN))
      .filter((v) => Number.isFinite(v));
    const hasSize = sizeValues.length > 0;
    const minS = hasSize ? Math.min(...sizeValues) : 0;
    const maxS = hasSize ? Math.max(...sizeValues) : 1;
    const spanS = maxS - minS || 1;

    const scaleSize = (val) => {
      if (!hasSize || val == null || !Number.isFinite(Number(val))) return 12;
      const t = Math.max(0, Math.min(1, (Math.abs(Number(val)) - minS) / spanS));
      return 8 + Math.sqrt(t) * 36;
    };

    // Compute plot center for quadrant (North/South, Left/Right) reference lines
    let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
    for (const p of points) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    const xCenter = (minX + maxX) / 2;
    const yCenter = (minY + maxY) / 2;
    const quadrantLineColor = isDark ? "rgba(226,232,240,0.45)" : "rgba(30,41,59,0.4)";

    const palette = COLOR_PALETTES[pluginConfig.palette] || COLOR_PALETTES.default;
    const series = Array.from(groups.entries()).map(([clusterName, pts], idx) => ({
      name: clusterName,
      type: "scatter",
      symbolSize: (data) => scaleSize(data[2]),
      data: pts.map((p) => [p.x, p.y, p.size, p.label || clusterName]),
      itemStyle: {
        color: palette[idx % palette.length],
        opacity: 0.78,
        borderColor: isDark ? "rgba(255,255,255,0.28)" : "rgba(15,23,42,0.22)",
        borderWidth: 1,
      },
      emphasis: {
        focus: "series",
        scale: 1.18,
        itemStyle: {
          opacity: 0.96,
          borderColor: textColor,
          borderWidth: 1.6,
        },
      },
      ...(idx === 0
        ? {
            markLine: {
              silent: true,
              symbol: ["none", "none"],
              animation: false,
              lineStyle: {
                type: "dashed",
                width: 1.4,
                color: quadrantLineColor,
              },
              label: {
                show: true,
                color: mutedColor,
                fontSize: 10,
                formatter: (p) => formatStyledNumber(p.value, pluginConfig),
              },
              data: [
                { xAxis: xCenter },
                { yAxis: yCenter },
              ],
            },
          }
        : {}),
    }));

    return {
      tooltip: {
        trigger: "item",
        formatter: (params) => {
          const d = Array.isArray(params.value) ? params.value : [];
          const lines = [
            `<strong>${params.seriesName}</strong>`,
            `${xCol}: <strong>${formatStyledNumber(d[0], pluginConfig)}</strong>`,
            `${yCol}: <strong>${formatStyledNumber(d[1], pluginConfig)}</strong>`,
          ];
          if (hasSize && d[2] != null) {
            lines.push(
              `${sizeCol}: <strong>${formatStyledNumber(d[2], pluginConfig)}</strong>`
            );
          }
          return lines.join("<br/>");
        },
      },
      legend: {
        show: pluginConfig.showLegend !== false,
        top: 4,
        textStyle: { color: textColor },
      },
      dataZoom: [
        { type: "inside", xAxisIndex: 0, filterMode: "none" },
        { type: "inside", yAxisIndex: 0, filterMode: "none" },
        ...(pluginConfig.showDataZoom
          ? [{ type: "slider", xAxisIndex: 0, height: 18, bottom: 4 }]
          : []),
      ],
      grid: {
        left: 56,
        right: 28,
        top: 44,
        bottom: pluginConfig.showDataZoom ? 68 : 48,
        containLabel: false,
      },
      xAxis: {
        type: "value",
        name: xCol,
        nameLocation: "middle",
        nameGap: 26,
        nameTextStyle: { color: mutedColor, fontSize: 11 },
        splitLine: { show: pluginConfig.showGrid !== false },
        axisLabel: {
          color: mutedColor,
          formatter: (v) => formatStyledNumber(v, pluginConfig),
        },
      },
      yAxis: {
        type: "value",
        name: yCol,
        nameTextStyle: { color: mutedColor, fontSize: 11 },
        splitLine: { show: pluginConfig.showGrid !== false },
        axisLabel: {
          color: mutedColor,
          formatter: (v) => formatStyledNumber(v, pluginConfig),
        },
      },
      series,
    };
  },
});

