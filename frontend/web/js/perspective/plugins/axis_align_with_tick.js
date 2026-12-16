import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Barras Verticais",
  configColumnNames: ["Valores"],
  buildOption({ categories, chartData }) {
    const seriesList = chartData?.series || [];
    const rotate = categories.length > 8 ? 30 : 0;

    return {
      tooltip: { trigger: "axis", axisPointer: { type: "shadow" } },
      legend: { top: 4, type: "scroll" },
      grid: { left: 16, right: 16, top: 38, bottom: 42, containLabel: true },
      xAxis: {
        type: "category",
        data: categories,
        axisTick: { alignWithLabel: true },
        axisLabel: { rotate },
      },
      yAxis: { type: "value" },
      dataZoom:
        categories.length > 20
          ? [
              { type: "inside" },
              { type: "slider", height: 18, bottom: 6 },
            ]
          : undefined,
      series: seriesList.map((s) => ({
        name: s.name,
        type: "bar",
        barMaxWidth: 42,
        itemStyle: { borderRadius: [4, 4, 0, 0] },
        emphasis: { focus: "series" },
        data: s.data,
      })),
    };
  },
});
