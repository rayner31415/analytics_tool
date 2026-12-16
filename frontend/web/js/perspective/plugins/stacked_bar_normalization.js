import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Barras Empilhadas 100%",
  buildOption({ categories, seriesColumns, rows }) {
    const totals = rows.map((r) =>
      seriesColumns.reduce((acc, col) => acc + Math.abs(Number(r[col] ?? 0)), 0) || 1
    );

    return {
      tooltip: { trigger: "axis", axisPointer: { type: "shadow" } },
      legend: { data: seriesColumns },
      grid: { left: "3%", right: "4%", bottom: "3%", containLabel: true },
      xAxis: { type: "category", data: categories },
      yAxis: { type: "value", max: 100, axisLabel: { formatter: "{value}%" } },
      series: seriesColumns.map((col) => ({
        name: col,
        type: "bar",
        stack: "total",
        data: rows.map((r, i) =>
          +((Number(r[col] ?? 0) / totals[i]) * 100).toFixed(2)
        ),
      })),
    };
  },
});

