import { readdir } from "node:fs/promises";
import path from "node:path";
import { pipeline } from "node:stream/promises";
import { run } from "node:test";
import { tap } from "node:test/reporters";

const requiredFiles = ["catalog.test.js", "result.test.js"];
const discovered = (await readdir("test")).filter((name) => name.endsWith(".test.js")).sort();
const missing = requiredFiles.filter((name) => !discovered.includes(name));
if (missing.length) {
  throw new Error("Missing required catalog validator test files: " + missing.join(", "));
}

const files = discovered.map((name) => path.resolve("test", name));
const passingFiles = new Set();
const tests = run({ files, isolation: "none" });
let incomplete = false;
tests.on("test:fail", () => {
  incomplete = true;
});
tests.on("test:pass", (test) => {
  if (test.skip || test.todo) {
    incomplete = true;
  } else if (test.file && test.details.type === "test" && test.name !== test.file) {
    // Node can report a file with no tests as a passing test named after the file.
    passingFiles.add(path.resolve(test.file));
  }
});

await pipeline(tests.compose(tap), process.stdout, { end: false });
const empty = files.filter((file) => !passingFiles.has(file));
if (empty.length) {
  console.error("No passing catalog validator cases in: " + empty.map((file) => path.basename(file)).join(", "));
}
if (incomplete || empty.length) {
  console.error("All catalog validator test files must execute passing cases without skips or todos.");
  process.exitCode = 1;
}
