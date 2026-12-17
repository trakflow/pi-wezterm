import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync, rmSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { configure } from "../guest/mcp.mjs";

const box = "piw-demo-123456789abc";
function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), "piw-mcp-"));
  t.after(() => rmSync(dir, { recursive: true }));
  const path = join(dir, "mcp.json");
  return { dir, path, read: () => JSON.parse(readFileSync(path, "utf8")) };
}

test("new projects expose Learn and just Radius search through Code Mode", t => {
  const {dir, path, read} = fixture(t);
  configure(dir, box, "github", true);
  assert.equal(existsSync(path), false);
  configure(dir, box);
  const {learn,radius,github,brave} = read().mcpServers;
  assert.equal(learn.url, "https://learn.microsoft.com/api/mcp");
  assert.equal(radius.headers.Authorization, "Bearer ${RADIUS_API_KEY}");
  assert.equal(radius.exposure, "hidden");
  assert.deepEqual(radius.toolExposure, { tools_webSearch_run:"codemode" });
  assert.equal(github.enabled, false);
  assert.equal(brave.enabled, false);
});

test("optional services enable independently, using scoped placeholders and restricted tools", t => {
  const {dir,read} = fixture(t);
  configure(dir, box, "github");
  assert.equal(read().mcpServers.brave.enabled, false);
  configure(dir, box, "brave");
  const before = read();
  configure(dir, box);
  assert.deepEqual(read(), before);
  const {github,brave} = before.mcpServers;
  assert.equal(github.enabled && brave.enabled, true);
  assert.equal(github.url, "https://api.githubcopilot.com/mcp/readonly");
  assert.equal(github.headers.Authorization, "Bearer piw-github-" + box);
  assert.equal(brave.env.BRAVE_API_KEY, "piw-brave-" + box);
  assert.equal(brave.env.BRAVE_MCP_ENABLED_TOOLS, "brave_web_search");
});

test("custom servers, disabled definitions and unrelated settings survive upgrades", t => {
  const {dir,path,read} = fixture(t);
  const original = { other: 42, mcpServers: {learn:{enabled:false}, github:{url:"https://example.org"}, custom:{command:"custom"}} };
  writeFileSync(path, JSON.stringify(original));
  configure(dir, box);
  const after = read();
  assert.equal(after.other, 42);
  for (const [name,entry] of Object.entries(original.mcpServers)) assert.deepEqual(after.mcpServers[name],entry);
  assert.throws(() => configure(dir, box, "github", true), /Custom/);
  assert.throws(() => configure(dir, box, "github"), /Custom/);
  assert.deepEqual(read(),after);
});

test("malformed configuration and unknown selectors fail without overwriting the file", t => {
  const {dir,path} = fixture(t);
  for (const content of ["{", "null", "[]", '{"mcpServers":null}']) {
    writeFileSync(path,content);
    assert.throws(() => configure(dir, box));
    assert.equal(readFileSync(path,"utf8"),content);
  }
  assert.throws(() => configure(dir, "../invalid"), /Invalid project/);
  assert.throws(() => configure(dir, box, "other"), /Invalid MCP service/);
});
