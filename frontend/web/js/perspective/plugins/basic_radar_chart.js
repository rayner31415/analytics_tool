import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Radar",
  buildOption({ categories, seriesColumns, rows }) {
    const maxVal = Math.max(
      1,
      ...rows.flatMap((r) => seriesColumns.map((c) => Number(r[c] ?? 0)))
    );

    return {
      tooltip: {},
      legend: { data: seriesColumns },
      radar: {
        indicator: categories.slice(0, 8).map((name) => ({ name, max: maxVal })),
      },
      series: [
        {
          type: "radar",
          data: seriesColumns.map((col) => ({
            value: rows.slice(0, 8).map((r) => Number(r[col] ?? 0)),
            name: col,
          })),
        },
      ],
    };
  },
});

