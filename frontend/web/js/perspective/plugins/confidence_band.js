import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Linha com Banda de Confiança",
  buildOption({ categories, seriesColumns, rows }) {
    const col = seriesColumns[0];
    const values = rows.map((r) => Number(r[col] ?? 0));
    const lower = values.map((v) => +(v * 0.85).toFixed(2));
    const band = values.map((v, i) => +(v * 1.15 - lower[i]).toFixed(2));

    return {
      tooltip: { trigger: "axis" },
      xAxis: { type: "category", data: categories, boundaryGap: false },
      yAxis: { type: "value" },
      series: [
        {
          name: "Lower",
          type: "line",
          data: lower,
          lineStyle: { opacity: 0 },
          stack: "confidence-band",
          symbol: "none",
        },
        {
          name: "Upper",
          type: "line",
          data: band,
          lineStyle: { opacity: 0 },
          areaStyle: { color: "rgba(128, 128, 128, 0.25)" },
          stack: "confidence-band",
          symbol: "none",
        },
        {
          name: col,
          type: "line",
          data: values,
          showSymbol: false,
        },
      ],
    };
  },
});

