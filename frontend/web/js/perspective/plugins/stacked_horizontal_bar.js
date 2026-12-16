import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Barras Horizontais Empilhadas",
  configColumnNames: ["Valores"],
  buildOption({ categories, chartData }) {
    const seriesList = chartData?.series || [];
    return {
      tooltip: { trigger: "axis", axisPointer: { type: "shadow" } },
      legend: { top: 4, type: "scroll" },
      grid: { left: 16, right: 20, top: 38, bottom: 16, containLabel: true },
      xAxis: { type: "value" },
      yAxis: { type: "category", data: categories },
      series: seriesList.map((s) => ({
        name: s.name,
        type: "bar",
        stack: "total",
        label: { show: categories.length <= 15 },
        emphasis: { focus: "series" },
        data: s.data,
      })),
    };
  },
});
