const chartInstances = {};

export const createChartImpl = (canvasId) => (label) => (color) => () => {
  const canvas = document.getElementById(canvasId);
  if (!canvas) return;
  if (chartInstances[canvasId]) {
    chartInstances[canvasId].destroy();
  }
  const ctx = canvas.getContext("2d");
  chartInstances[canvasId] = new Chart(ctx, {
    type: "line",
    data: {
      labels: [],
      datasets: [
        {
          label: label,
          data: [],
          borderColor: color,
          backgroundColor: color + "33",
          borderWidth: 1.5,
          pointRadius: 0,
          fill: true,
          tension: 0.3,
        },
      ],
    },
    options: {
      responsive: true,
      maintainAspectRatio: false,
      animation: { duration: 300 },
      plugins: {
        legend: { display: false },
      },
      scales: {
        x: {
          display: false,
        },
        y: {
          ticks: {
            color: "#888",
            font: { size: 10 },
          },
          grid: { color: "#0f3460" },
          beginAtZero: true,
        },
      },
    },
  });
};

export const updateChartImpl = (canvasId) => (values) => () => {
  const chart = chartInstances[canvasId];
  if (!chart) return;
  const labels = values.map((_, i) => i.toString());
  chart.data.labels = labels;
  chart.data.datasets[0].data = values;
  chart.update("none");
};
