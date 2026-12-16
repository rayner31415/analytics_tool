import {
  buildHierarchicalData,
  registerEChartsPerspectivePlugin,
} from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Sunburst (Explosão Solar)",
  buildOption({ seriesColumns, rows }) {
    const data = buildHierarchicalData(rows, { columns: seriesColumns });

    return {
      tooltip: { trigger: "item" },
      series: {
        type: "sunburst",
        data,
        radius: [0, "90%"],
        itemStyle: {
          borderRadius: 7,
          borderWidth: 2,
        },
        label: { show: true, rotate: "radial" },
      },
    };
  },
});

