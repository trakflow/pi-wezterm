import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";

const root = new URL("../", import.meta.url);
const read = file => readFileSync(new URL(file, root), "utf8").replaceAll("\r", "");
const readme = read("README.md");

test("the release notes identify the packaged launcher and its Windows ZIP", () => {
  const version = read("VERSION").trim();
  assert.match(version, /^\d+\.\d+\.\d+$/);
  const notes = read("CHANGELOG.md");
  assert.ok(notes.includes("## v" + version + " "));
  assert.ok(notes.includes("/releases/download/v" + version + "/Pi-WezTerm-Windows.zip"));
  assert.ok(readme.includes("/releases/latest/download/Pi-WezTerm-Windows.zip"));
});

test("the README and coding examples each cover the offline skill catalogue exactly once", () => {
  const keys = Object.keys(JSON.parse(read("guest/daily-skills.json")));
  const skills = keys.filter(key => /^skills\/[^/]+\/SKILL\.md$/.test(key)).map(key => key.split("/")[1]).sort();
  const rows = readme.split("\n").filter(row => row.startsWith("| ") && row.includes(" · "));
  const names = rows.flatMap(row => [...row.matchAll(/`([a-z-]+)`/g)].map(match => match[1]));
  assert.deepEqual(names.sort(), skills);
  const prompts = [...read("docs/coding-examples.md").matchAll(/^\| `\/skill:([a-z-]+)` \| \S/gm)];
  assert.deepEqual(prompts.map(match => match[1]).sort(), skills);
});

test("the Code Mode example checks the full TAP report before returning totals", async () => {
  const blocks = [...read("docs/coding-examples.md").matchAll(/^```text\n([\s\S]*?)\n```/gm)];
  const prompt = blocks.find(([, body]) => body.includes('const path = "/tmp/harness.tap"'))[1];
  const script = prompt.slice(prompt.indexOf("const path ="));
  const summarize = runInNewContext("(async tools => {\n" + script + "\n})");
  const report = [
    "TAP version 13", "ok 1 - first", "not ok 2 - second",
    "  ---", "  duration_ms: 1.2", "  location: '/tmp/page.test.mjs:5:1'",
    "  stack: |-", "    TestContext.<anonymous> (file:///tmp/page.test.mjs:6:10)", "  ...",
    "1..2", "# tests 2", "# pass 1", "# fail 1", "# duration_ms 15.2", ""
  ];
  const readReport = (rows, split = 7) => summarize({
    async read({ path, offset }) {
      assert.equal(path, "/tmp/harness.tap");
      if (offset === 1) {
        const notice = `[More lines. Use offset=${split + 1} to continue.]`;
        return rows.slice(0, split).join("\n") + "\n\n" + notice;
      }
      assert.equal(offset, split + 1);
      return rows.slice(split).join("\n");
    }
  });
  const result = await readReport(report);
  assert.equal(result.status, "Complete");
  assert.equal(result.pass, 1);
  assert.equal(result.fail, 1);
  assert.equal(result.failures[0].frame, "/tmp/page.test.mjs:6");
  const grouped = report.map(line => line.replace("/tmp/page.test.mjs", "/tmp/src/(orders)/page.test.mjs"));
  assert.equal((await readReport(grouped)).failures[0].frame, "/tmp/src/(orders)/page.test.mjs:6");
  const noStack = report.filter(line => !line.includes("stack:") && !line.includes("TestContext"));
  assert.equal((await readReport(noStack)).failures[0].frame, null);
  const windows = report.join("\r\n").split("\n");
  assert.equal((await readReport(windows, report.indexOf("1..2") + 1)).status, "Complete");
  for (const [fault, broken] of [
    ["cut before counts", [...report.slice(0, report.indexOf("# pass 1")), ""]],
    ["cut before duration", [...report.slice(0, -2), ""]],
    ["cut inside duration", [...report.slice(0, -2), "# duration_ms 1"]],
    ["conflicting pass counts", report.flatMap(line => line === "# pass 1" ? [line, "# pass 2"] : [line])],
    ["duplicate plan", report.flatMap(line => line === "1..2" ? [line, line] : [line])],
    ["inconsistent pass count", report.map(line => line === "# pass 1" ? "# pass 2" : line)],
    ["missing result", report.filter(line => line !== "ok 1 - first")]
  ]) {
    const summary = await readReport(broken);
    assert.equal(summary.status, "Incomplete report", fault);
    assert.ok(summary.reason);
    assert.ok(!("pass" in summary || "fail" in summary));
  }
});

test("links in the README, examples, field guide and release notes resolve inside the package", () => {
  for (const doc of ["README.md", "docs/coding-examples.md", "docs/guide.md", "docs/windows-terminal.md", "CHANGELOG.md"]) {
    const source = read(doc).replace(/^```[\s\S]*?^```/gm, "");
    for (const [, href] of source.matchAll(/\]\(([^)]+)\)/g)) {
      if (/^https?:\/\//.test(href)) continue;
      const url = new URL(href, new URL(doc, root));
      const id = url.hash.slice(1);
      url.hash = "";
      assert.ok(url.href.startsWith(root.href) && existsSync(url), doc + " → " + href);
      if (!id) continue;
      const headings = [...read(url).matchAll(/^#{1,6} (.+)$/gm)].map(match =>
        match[1].toLowerCase().replace(/[^a-z0-9 -]/g, "").replaceAll(" ", "-"));
      assert.ok(headings.includes(id), doc + " → " + href);
    }
  }
});
