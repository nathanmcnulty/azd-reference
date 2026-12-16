const { readFileSync } = require("node:fs");
const assert = require("node:assert/strict");
const { renderCostPilot } = require("./cost-view.js");

const result = JSON.parse(readFileSync(0, "utf8"));
const html = renderCostPilot(result);
const row = (label, { low, base, high }) =>
  `<th scope="row">${label}</th><td>${low}</td><td>${base}</td><td>${high}</td>`;

function assertKnownTotal(scope, caption, total, context) {
  const tableStart = scope.indexOf(`<table><caption>${caption}</caption>`);
  assert.ok(tableStart >= 0, `${context}: missing "${caption}" table`);
  const tableEnd = scope.indexOf("</table>", tableStart);
  assert.ok(tableEnd > tableStart, `${context}: unclosed "${caption}" table`);
  const table = scope.slice(tableStart, tableEnd);
  assert.ok(table.includes(`<tr>${row("Known total", total)}</tr>`),
    `${context}: incorrect Known total in "${caption}" table`);
}

function assertTotals(markup, expected) {
  assertKnownTotal(markup, "Portfolio incremental estimate", expected.portfolio.knownTotal, "portfolio");
  for (const profile of expected.profiles) {
    const start = markup.indexOf(`<section><h2>${profile.id} · `);
    const end = markup.indexOf("</section>", start);
    assert.ok(start >= 0 && end > start, `Missing section for ${profile.id}`);
    const section = markup.slice(start, end);
    assertKnownTotal(section, "Standalone estimate", profile.standalone.knownTotal, profile.id);
    assertKnownTotal(section, "Incremental estimate", profile.incremental.knownTotal, profile.id);
  }
}

const scenario = process.argv[2] ?? "baseline";
assert.ok(["baseline", "options-off", "stale", "missing", "measured"].includes(scenario));
assertTotals(html, result);

switch (scenario) {
  case "baseline": {
    const [profile] = result.profiles;
    const standalone = { ...profile.standalone, knownTotal: { low: "1.10", base: "2.20", high: "3.30" } };
    const incremental = { ...profile.incremental, knownTotal: { low: "4.40", base: "5.50", high: "6.60" } };
    const synthetic = { ...result, profiles: [{ ...profile, standalone, incremental }] };
    const exchanged = {
      ...synthetic,
      profiles: [{
        ...profile,
        standalone: { ...standalone, knownTotal: incremental.knownTotal },
        incremental: { ...incremental, knownTotal: standalone.knownTotal },
      }],
    };
    assertTotals(renderCostPilot(synthetic), synthetic);
    assert.throws(() => assertTotals(renderCostPilot(exchanged), synthetic), {
      code: "ERR_ASSERTION",
      message: `${profile.id}: incorrect Known total in "Standalone estimate" table`,
    });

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
