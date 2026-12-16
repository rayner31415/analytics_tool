import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Barras Empilhadas + Variação",
  configColumnNames: ["metrics"],
  icon: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" height="24px" width="24px" fill="#e3e3e3"><path d="M4,20V9H8V20H4ZM4,8V4H8V8H4Zm6,12V12h4v8H10Zm0-9V7h4v4H10Zm6,9V15h4v5H16Zm0-6V10h4v4H16Z"/></svg>`,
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
        barWidth: "55%",
        label: { show: true, formatter: "{c}%" },
        data: rows.map((r, i) =>
          +((Number(r[col] ?? 0) / totals[i]) * 100).toFixed(1)
        ),
      })),
    };
  },
});

