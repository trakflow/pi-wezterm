import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";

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

test("links in the README, examples, field guide and release notes resolve inside the package", () => {
  for (const doc of ["README.md", "docs/coding-examples.md", "docs/guide.md", "CHANGELOG.md"]) {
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
