const { readFileSync } = require("node:fs");
const assert = require("node:assert/strict");
const { renderCostPilot } = require("./cost-view.js");

const result = JSON.parse(readFileSync(0, "utf8"));
const html = renderCostPilot(result);
const row = (label, { low, base, high }) =>
  `<th scope="row">${label}</th><td>${low}</td><td>${base}</td><td>${high}</td>`;
const scenario = process.argv[2] ?? "baseline";
assert.ok(["baseline", "options-off", "stale", "missing", "measured"].includes(scenario));
assert.ok(html.includes(row("Known total", result.portfolio.knownTotal)));
for (const profile of result.profiles) {
  const start = html.indexOf(`<h2>${profile.id}`);
  const end = html.indexOf("</section>", start);
  assert.ok(start >= 0 && end > start);
  const section = html.slice(start, end);
  assert.ok(section.includes(row("Known total", profile.standalone.knownTotal)));
  assert.ok(section.includes(row("Known total", profile.incremental.knownTotal)));
}

switch (scenario) {
  case "baseline": {
    assert.ok(html.includes("Sentinel analytics · priced"));
    assert.ok(html.includes("Unallocated shared costs"));
    assert.ok(html.includes(result.unallocated[0].label));
    result.profiles[0].lines[0].reason = "<img src=x onerror=alert(1)>";
    const escaped = renderCostPilot(result);
    assert.ok(escaped.includes("&lt;img"));
    assert.ok(!escaped.includes("<img"));
    break;
  }
  case "options-off":
    assert.ok(html.includes("auth-notifications · collection-off"));
    assert.ok(html.includes("collection=false"));
    assert.ok(html.includes("maester-functionapp · fc1-no-portal"));
    assert.ok(html.includes("portal=false"));
    break;
  case "missing":
  case "stale": {
    assert.ok(html.includes("Partial estimate"));
    const analyticsRow = html.match(/<tr><th scope="row">Sentinel analytics · [^<]+<small>[^<]+<\/small><\/th>.*?<\/tr>/)?.[0];
    assert.ok(analyticsRow?.includes(`Sentinel analytics · ${scenario}`));
    assert.ok(analyticsRow.endsWith("<td>—</td><td>—</td><td>—</td></tr>"));
    if (scenario === "stale") {
      assert.ok(analyticsRow.includes("price observed"));
    }
    break;
  }
  case "measured": {
    const ingestion = result.profiles.find(({ id }) => id === "sysmon").lines.find(({ id }) => id === "ingestion");
    const measuredUsage = "<small>Measured partial usage: 12 gb</small>";
    const { low, base, high } = ingestion.incremental;
    assert.ok(html.includes(`${measuredUsage}</th><td>${low}</td><td>${base}</td><td>${high}</td>`));
    assert.equal(html.split("Measured partial usage").length, 2);
    break;
  }
}
