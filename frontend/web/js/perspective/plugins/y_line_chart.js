import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";
import { COLOR_PALETTES, formatStyledNumber } from "./echarts_style_panel.js";

function formatSplitName(col) {
  const parts = String(col).split("|");
  if (parts.length <= 1) return col;
  const metric = parts[parts.length - 1];
  const split = parts.slice(0, -1).join(" | ");
  return `${split} (${metric})`;
}

registerEChartsPerspectivePlugin({
  name: "Y Line (ECharts)",
  configColumnNames: ["values"],
  buildOption({ categories, seriesColumns, rows, pluginConfig = {}, isDark = false }) {
    const textColor = isDark ? "#e2e8f0" : "#1e293b";
    const mutedColor = isDark ? "#94a3b8" : "#64748b";
    const palette = COLOR_PALETTES[pluginConfig.palette] || COLOR_PALETTES.default;

    // Default to line; allow global switch between line / scatter via Estilo panel
    const defaultType = pluginConfig.seriesType === "scatter" ? "scatter" : "line";

    const series = seriesColumns.map((col, idx) => {
      const name = formatSplitName(col);
      return {
        name,
        type: defaultType,
        smooth: defaultType === "line" ? Boolean(pluginConfig.smooth) : false,
        showSymbol: defaultType === "scatter" || rows.length <= 60,
        symbolSize: defaultType === "scatter" ? 8 : 5,
        data: rows.map((r) => {
          const raw = r[col];
          if (raw == null || raw === "") return null;
          const n = Number(raw);
          return Number.isFinite(n) ? n : null;
        }),
        itemStyle: {
          color: palette[idx % palette.length],
        },
        lineStyle: {
          width: 2,
          color: palette[idx % palette.length],
        },
      };
    });

    return {
      tooltip: {
        trigger: defaultType === "scatter" ? "item" : "axis",
        formatter: (params) => {
          const list = Array.isArray(params) ? params : [params];
          if (list.length === 0) return "";
          const header = list[0].axisValueLabel || list[0].name || "";
          const lines = list.map(
            (p) =>
              `${p.marker} ${p.seriesName}: <strong>${formatStyledNumber(p.value, pluginConfig)}</strong>`
          );
          return `<strong>${header}</strong><br/>${lines.join("<br/>")}`;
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
        left: 56,
        right: 24,
        top: 42,
        bottom: pluginConfig.showDataZoom ? 56 : 40,
        containLabel: false,
      },
      xAxis: {
        type: "category",
        boundaryGap: defaultType === "scatter",
        data: categories,
        axisLabel: { color: mutedColor },
        splitLine: { show: false },
      },
      yAxis: {
        type: "value",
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

