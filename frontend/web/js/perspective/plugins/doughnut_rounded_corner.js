import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

registerEChartsPerspectivePlugin({
  name: "Rosca (Doughnut)",
  configColumnNames: ["Valores"],
  buildOption({ categories, chartData }) {
    const seriesList = chartData?.series || [];
    const count = Math.max(1, seriesList.length);
    const cols = count === 1 ? 1 : count <= 4 ? 2 : 3;
    const gridRows = Math.ceil(count / cols);

    const titles = [];
    const series = seriesList.map((s, idx) => {
      const colIdx = idx % cols;
      const rowIdx = Math.floor(idx / cols);
      const cx = `${Math.round(((colIdx + 0.5) / cols) * 100)}%`;
      const cy = `${Math.round(((rowIdx + 0.54) / gridRows) * 100)}%`;
      const outerR = count === 1 ? "72%" : count <= 2 ? "54%" : "40%";
      const innerR = count === 1 ? "42%" : count <= 2 ? "30%" : "22%";

      if (count > 1) {
        titles.push({
          text: s.name,
          left: cx,
          top: `${Math.round((rowIdx / gridRows) * 100) + 4}%`,
          textAlign: "center",
          textStyle: { fontSize: 12, fontWeight: 600 },
        });
      }

      return {
        name: s.name,
        type: "pie",
        radius: [innerR, outerR],
        center: [cx, cy],
        avoidLabelOverlap: true,
        itemStyle: {
          borderRadius: 8,
          borderWidth: 2,
        },
        label: {
          show: count <= 2,
          formatter: "{b}: {d}%",
        },
        emphasis: {
          label: { show: true, fontSize: 13, fontWeight: "bold" },
        },
        data: categories.map((cat, i) => ({
          name: cat || `Item ${i + 1}`,
          value: Math.abs(Number(s.data[i] ?? 0)),
        })),
      };
    });

    return {
      title: titles,
      tooltip: {
        trigger: "item",
        formatter: "{a}<br/>{b}: {c} ({d}%)",
      },
      legend: {
        bottom: 4,
        type: "scroll",
      },
      series,
    };
  },
});

