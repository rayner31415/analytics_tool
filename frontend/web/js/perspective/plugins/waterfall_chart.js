import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Cascata (Waterfall)",
  configColumnNames: ["Valor"],
  buildOption({ categories, seriesColumns, rows }) {
    const col = seriesColumns[0];
    const values = rows.map((r) => Number(r[col] ?? 0));
    const base = [];
    const positive = [];
    const negative = [];
    let running = 0;

    for (const v of values) {
      if (v >= 0) {
        base.push(running);
        positive.push(v);
        negative.push("-");
      } else {
        base.push(running + v);
        positive.push("-");
        negative.push(Math.abs(v));
      }
      running += v;
    }

    return {
      tooltip: { trigger: "axis", axisPointer: { type: "shadow" } },
      legend: { top: 4, data: ["Aumento", "Redução"] },
      grid: { left: 16, right: 16, top: 38, bottom: 24, containLabel: true },
      xAxis: {
        type: "category",
        data: categories,
        axisLabel: { rotate: categories.length > 8 ? 30 : 0 },
      },
      yAxis: { type: "value" },
      series: [
        {
          name: "Base",
          type: "bar",
          stack: "Total",
          silent: true,
          itemStyle: { borderColor: "transparent", color: "transparent" },
          emphasis: { itemStyle: { borderColor: "transparent", color: "transparent" } },
          tooltip: { show: false },
          data: base,
        },
        {
          name: "Aumento",
          type: "bar",
          stack: "Total",
          label: { show: true, position: "top" },
          itemStyle: { color: "#1E8E3E", borderRadius: [4, 4, 0, 0] },
          data: positive,
        },
        {
          name: "Redução",
          type: "bar",
          stack: "Total",
          label: { show: true, position: "bottom" },
          itemStyle: { color: "#D93025", borderRadius: [0, 0, 4, 4] },
          data: negative,
        },
      ],
    };
  },
});
