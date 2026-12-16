import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Mapa de Calor (Matriz)",
  buildOption({ categories, seriesColumns, rows }) {
    const xCats = categories.slice(0, 15);
    const data = [];
    let maxVal = 0;

    xCats.forEach((_, xIdx) => {
      seriesColumns.forEach((col, yIdx) => {
        const val = Number(rows[xIdx]?.[col] ?? 0);
        if (val > maxVal) maxVal = val;
        data.push([xIdx, yIdx, val]);
      });
    });

    return {
      tooltip: { position: "top" },
      grid: { height: "65%", top: "10%" },
      xAxis: { type: "category", data: xCats, splitArea: { show: true } },
      yAxis: { type: "category", data: seriesColumns, splitArea: { show: true } },
      visualMap: {
        min: 0,
        max: maxVal || 100,
        calculable: true,
        orient: "horizontal",
        left: "center",
        bottom: "5%",
      },
      series: [
        {
          name: "Cartesian Heatmap",
          type: "heatmap",
          data,
          label: { show: true },
          emphasis: {
            itemStyle: { shadowBlur: 10, shadowColor: "rgba(0, 0, 0, 0.5)" },
          },
        },
      ],
    };
  },
});

