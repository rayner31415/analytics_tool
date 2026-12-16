import {
  buildHierarchicalData,
  registerEChartsPerspectivePlugin,
} from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Treemap Hierárquico",
  buildOption({ seriesColumns, rows }) {
    const col = seriesColumns[0];
    const data = buildHierarchicalData(rows, { columns: seriesColumns });

    return {
      tooltip: {
        formatter: (info) => `${info.name}: ${info.value}`,
      },
      series: [
        {
          name: col,
          type: "treemap",
          visibleMin: 1,
          label: { show: true, formatter: "{b}" },
          upperLabel: { show: true, height: 24 },
          itemStyle: { borderColor: "#fff", borderWidth: 1, gapWidth: 1 },
          data,
        },
      ],
    };
  },
});
