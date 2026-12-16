import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Área (Linha do Tempo)",
  configColumnNames: ["values"],
  icon: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" height="24px" width="24px" fill="#e3e3e3"><path d="M3,20V7l4,3l5-7l5,4h4V20H3Zm5-3l4-5.5l7,5.45V9H16.3L12.4,5.88L7.45,12.83L5,11v3.6L8,17Z"/></svg>`,
  buildOption({ categories, chartData }) {
    return {
      tooltip: { trigger: "axis" },
      legend: {
        show: chartData.series.length > 1,
        orient: 'vertical',
        right: 10,
        top: 'center'
      },
      dataZoom: [{ type: "inside" }, { type: "slider" }],
      xAxis: { type: "category", boundaryGap: false, data: categories },
      yAxis: { type: "value", boundaryGap: [0, "100%"] },
      series: chartData.series.map((s) => ({
        name: s.name,
        type: "line",
        symbol: "none",
        sampling: "lttb",
        areaStyle: { opacity: 0.35 },
        data: s.data,
      })),
    };
  },
});

