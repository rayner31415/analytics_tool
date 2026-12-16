import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Barras com Rótulos",
  configColumnNames: ["Valores"],
  buildOption({ categories, chartData }) {
    const seriesList = chartData?.series || [];
    return {
      tooltip: { trigger: "axis", axisPointer: { type: "shadow" } },
      legend: { top: 4, type: "scroll" },
      grid: { left: 16, right: 16, top: 38, bottom: 24, containLabel: true },
      xAxis: {
        type: "category",
        axisTick: { show: false },
        data: categories,
        axisLabel: { rotate: categories.length > 8 ? 30 : 0 },
      },
      yAxis: { type: "value" },
      series: seriesList.map((s) => ({
        name: s.name,
        type: "bar",
        barMaxWidth: 38,
        itemStyle: { borderRadius: [4, 4, 0, 0] },
        label: {
          show: true,
          position: "top",
          fontSize: 11,
        },
        emphasis: { focus: "series" },
        data: s.data,
      })),
    };
  },
});
