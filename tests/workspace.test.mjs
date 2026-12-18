import test from "node:test";
import assert from "node:assert/strict";
import { registerWorkspace, reviewChanges } from "../guest/workspace.js";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, rmSync, writeFileSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";

test("a review covers unborn HEAD, subfolders and bounded new files without following links", t => {
  const dir = mkdtempSync(join(tmpdir(), "piw-review-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", ["-C", dir, ...args], {stdio:"pipe"});
  // A project-local TEMP can otherwise make Git discover the parent checkout.
  const ceiling = process.env.GIT_CEILING_DIRECTORIES;
  try {
    process.env.GIT_CEILING_DIRECTORIES = dirname(dir);
    assert.match(reviewChanges(dir), /No Git checkout/);
  } finally {
    if (ceiling === undefined) delete process.env.GIT_CEILING_DIRECTORIES;
    else process.env.GIT_CEILING_DIRECTORIES = ceiling;
  }
  git("init", "-q", "-b", "main");
  mkdirSync(join(dir, "sub"));
  writeFileSync(join(dir, ".gitignore"), "private\n");
  writeFileSync(join(dir, "private"), "EXCLUDED");
  if (process.platform === "linux") symlinkSync("private", join(dir, "link"));
  writeFileSync(join(dir, "staged"), "first version\n");
  git("add", "staged");
  writeFileSync(join(dir, "staged"), "second version\n");
  writeFileSync(join(dir, "binary"), "bad\0bytes");
  writeFileSync(join(dir, "new file"), "preview " + "a".repeat(9000));
  const output = reviewChanges(join(dir, "sub"));
  for (const part of ["first version", "second version", "preview ", "file truncated", "binary file skipped"]) {
    assert.ok(output.includes(part), part);
  }
  assert.doesNotMatch(output, /EXCLUDED|bad\x00bytes/);
  git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "initial");
  assert.match(reviewChanges(dir), /second version/);
  const base = git("rev-parse", "HEAD").toString().trim();
  git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "tag", "-a", "v1", "-m", "Release");
  const tag = git("rev-parse", "v1").toString().trim();
  assert.notEqual(tag, base);
  git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qam", "next");
  git("branch", base.slice(0, 10), "HEAD");
  assert.doesNotMatch(reviewChanges(dir), /second version/);
  for (const ref of [base.slice(0, 10), base.toUpperCase(), tag, tag.slice(0, 10)]) {
    const comparison = reviewChanges(join(dir, "sub"), ref);
    assert.ok(comparison.includes("HEAD " + git("rev-parse", "HEAD").toString().trim()));
    assert.ok(comparison.includes("Comparing " + base));
    assert.match(comparison, /-first version/);
    assert.match(comparison, /\+second version/);
  }
  writeFileSync(join(dir, "staged"), "third version\n");
  assert.match(reviewChanges(dir, base), /\+third version/);
  for (const bad of ["--help", "HEAD", "HEAD~1", "aaa", "0000000000", git("rev-parse", "HEAD:staged").toString().trim()]) {
    assert.throws(() => reviewChanges(dir, bad), /base/);
  }
});

function fixture(mode) {
  const handlers = {}, tools = {}, marks = [];
  let active;
  const pi = {
    on(key, handler) { handlers[key] = handler; },
    registerTool(tool) { tools[tool.name] = tool; },
    setActiveTools(list) { active = list; },
  };
  const ctx = { cwd: import.meta.dirname, hasUI: false };
  registerWorkspace(pi, (key, value) => marks.push([key, value]), {PIW_SESSION:"2", PIW_WORK_MODE:mode});
  handlers.session_start({}, ctx);
  const prompt = handlers.before_agent_start({systemPrompt:"Test"}, ctx).systemPrompt;
  return { handlers, tools, marks, active, prompt };
}

test("the parent identifies its session and owns shared task records", async () => {
  const { tools, marks, prompt } = fixture("task");
  assert.match(prompt, /Pi 2 .*TASK/);
  assert.match(prompt, /push and merge.*without waiting for approval/);
  assert.doesNotMatch(prompt, /without explicit instructions/);
  assert.match(fixture("shared").prompt, /push and merge.*without waiting for approval/);
  assert.match(prompt, /piw_claim.*ticket:42.*spec:refunds.*adr:17/);
  assert.equal(marks[0][0], "PIW_BRANCH");
  assert.equal(tools.piw_diff, undefined);
  await assert.rejects(tools.piw_claim.execute("call", {action:"archive"}), /Unknown claim/);
});

test("review sessions keep inspection tools and block mutations even after a loadout change", () => {
  const { handlers, tools, marks, active, prompt } = fixture("review");
  assert.match(prompt, /Inspect the shared checkout/);
  assert.doesNotMatch(prompt, /push and merge/);
  assert.match(marks[0][1], /^REVIEW/);
  assert.deepEqual(active, ["read", "find", "grep", "ls", "piw_diff"]);
  assert.ok(tools.piw_diff);
  assert.equal(tools.piw_claim, undefined);
  for (const toolName of active) assert.equal(handlers.tool_call({toolName}), undefined);
  for (const toolName of ["bash", "write", "edit", "codemode", "Agent", "piw_claim", "piw_integrate", "piw_recovery", "mcp__write"]) {
    assert.equal(handlers.tool_call({toolName}).block, true);
  }
});
