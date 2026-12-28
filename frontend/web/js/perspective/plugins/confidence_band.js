import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Linha com Banda de Confiança",
  // `low` (slot 0), `high` (slot 1), and `values` (slot 2+: accepts multiple columns in Perspective)
  configColumnNames: ["low", "high", "values"],
  buildOption({ categories, seriesColumns, rows, formatNumber }) {
    const fmt = (v) =>
      typeof formatNumber === "function"
        ? formatNumber(v)
        : Number(v).toLocaleString("pt-BR");

    const toNum = (raw) => {
      if (raw == null || raw === "") return null;
      const n = Number(raw);
      return Number.isFinite(n) ? n : null;
    };

    const hasBand = seriesColumns.length >= 3;
    const lowCol = hasBand ? seriesColumns[0] : null;
    const highCol = hasBand ? seriesColumns[1] : null;
    const valueCols = hasBand ? seriesColumns.slice(2) : seriesColumns;

    const lows = lowCol ? rows.map((r) => toNum(r[lowCol])) : [];
    const highs = highCol ? rows.map((r) => toNum(r[highCol])) : [];
    const valuesByCol = valueCols.map((col) => ({
      col,
      data: rows.map((r) => toNum(r[col])),
    }));

    // Handle negative values cleanly so ECharts stacked area band never inverts
    let minFinite = Infinity;
    for (let i = 0; i < rows.length; i++) {
      if (hasBand) {
        if (lows[i] !== null && lows[i] < minFinite) minFinite = lows[i];
        if (highs[i] !== null && highs[i] < minFinite) minFinite = highs[i];
      }
      for (const s of valuesByCol) {
        if (s.data[i] !== null && s.data[i] < minFinite) minFinite = s.data[i];
      }
    }
    const base = Number.isFinite(minFinite) && minFinite < 0 ? -minFinite : 0;

    const lowerSeries = hasBand
      ? lows.map((l) => (l !== null ? l + base : null))
      : [];
    const bandSeries = hasBand
      ? rows.map((_, i) => {
          const l = lows[i];
          const h = highs[i];
          if (l === null || h === null) return null;
          return Math.max(0, h - l);
        })
      : [];

    return {
      tooltip: {
        trigger: "axis",
        formatter: (params) => {
          const list = Array.isArray(params) ? params : [params];
          const idx = list[0]?.dataIndex ?? 0;
          const label = categories[idx] ?? "";
          const lines = [`<strong>${label}</strong>`];
          for (const s of valuesByCol) {
            if (s.data[idx] !== null) {
              lines.push(`${s.col}: <b>${fmt(s.data[idx])}</b>`);
            }
          }
          if (hasBand) {
            if (lows[idx] !== null) lines.push(`${lowCol}: ${fmt(lows[idx])}`);
            if (highs[idx] !== null) lines.push(`${highCol}: ${fmt(highs[idx])}`);
          }
          return lines.join("<br/>");
        },
      },
      legend: {
        show: valueCols.length > 0,
        data: valueCols,
      },
      dataZoom: [{ type: "inside" }],
      xAxis: { type: "category", data: categories, boundaryGap: false },
      yAxis: {
        type: "value",
        scale: true,
        axisLabel: {
          formatter: (val) => fmt(val - base),
        },
        splitLine: { show: true },
      },
      series: [
        ...(hasBand
          ? [
              {
                name: "_cb_lower",
                type: "line",
                data: lowerSeries,
                lineStyle: { opacity: 0 },
                stack: "confidence-band",
                symbol: "none",
                silent: true,
                tooltip: { show: false },
              },
              {
                name: "_cb_upper",
                type: "line",
                data: bandSeries,
                lineStyle: { opacity: 0 },
                areaStyle: { color: "rgba(99, 102, 241, 0.22)" },
                stack: "confidence-band",
                symbol: "none",
                silent: true,
                tooltip: { show: false },
              },
            ]
          : []),
        ...valuesByCol.map((s) => ({
          name: s.col,
          type: "line",
          data: s.data.map((v) => (v !== null ? v + base : null)),
          showSymbol: false,
          lineStyle: { width: 2 },
        })),
      ],
    };
  },
});
