export const fetchChartsImpl = (host) => (onError) => (onSuccess) => () => {
  fetch(host + "/api/v1/charts")
    .then((r) => {
      if (!r.ok) throw new Error("HTTP " + r.status);
      return r.json();
    })
    .then((data) => {
      const charts = data.charts || {};
      const containers = [];
      const seen = new Set();
      for (const key of Object.keys(charts)) {
        const m = key.match(/^cgroup_([^.]+)\.cpu$/);
        if (m && !seen.has(m[1])) {
          seen.add(m[1]);
          containers.push(m[1]);
        }
      }
      onSuccess(containers)();
    })
    .catch((err) => onError(err)());
};

export const fetchMetricImpl =
  (host) => (container) => (metric) => (points) =>
  (onError) => (onSuccess) => () => {
    const chart = "cgroup_" + container + "." + metric;
    const url =
      host +
      "/api/v1/data?chart=" +
      encodeURIComponent(chart) +
      "&points=" +
      points +
      "&format=json&group=average&gtime=0&options=absolute";
    fetch(url)
      .then((r) => {
        if (!r.ok) throw new Error("HTTP " + r.status);
        return r.json();
      })
      .then((data) => {
        const rows = data.data || [];
        const values = rows.map((row) => {
          let sum = 0;
          for (let i = 1; i < row.length; i++) {
            sum += row[i] || 0;
          }
          return sum;
        });
        onSuccess(values)();
      })
      .catch((err) => onError(err)());
  };
