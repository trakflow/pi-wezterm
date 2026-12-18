import test from "node:test";
import assert from "node:assert/strict";
import { linkSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { syncInstructions } from "../guest/instructions.mjs";

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), "piw-instructions-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return { dir, file: join(dir, "AGENTS.md") };
}

test("new sandboxes get guidance once and doctor checks without modifying it", t => {
  const { dir, file } = fixture(t);
  assert.throws(() => syncInstructions(dir, true), /Missing or outdated/);
  assert.deepEqual(readdirSync(dir), []);
  assert.deepEqual(syncInstructions(dir), { file, changed: true });
  const text = readFileSync(file, "utf8");
  for (const word of ["piw_claim", "piw_diff", "Daily Skills", "SKILL.md", "daily-skills", "tdd", "spec", "tickets",
    "grill", "build", "team", "review", "prove", "handoff", "survey", "compare", "Tintin", "piw-implementer", "piw-reviewer", "Jev", "push and merge", "standing permission"]) {
    assert.ok(text.includes(word), word);
  }
  assert.match(text, /Choose relevant skills independently.*limits on delegation/);
  assert.match(text, /Before reporting Git state.*git status --short --branch.*earlier turn/);
  assert.match(text, /configured Git hooks.*--no-verify.*core\.hooksPath.*fix the cause.*retry/i);
  assert.match(text, /Before citing.*numbered source.*after the last edit.*omit.*unverified/i);
  assert.match(text, /With `improve`.*arithmetic mean.*sum of all runs divided by their count.*candidate mean from the baseline mean before rounding.*median separately/);
  assert.match(text, /With `solve`.*small, reversible trial.*disprove.*ambiguous/);
  assert.match(text, /With `guide`.*wait.*choice.*`challenge`.*same example/);
  assert.match(text, /mise trust --show.*Workers must verify.*Reviewers must not grant trust/);
  assert.match(text, /Read the status before running .mise current.*untrusted/);
  assert.match(text, /coordinating checkout.*git show --stat <commit>.*git diff <base> <commit>/);
  assert.match(text, /mise exec -- <command>.*mise install --locked.*mise current/);
  assert.match(text, /Without a mise config.*version files.*compatible.*mise exec <tool>@<version> -- <command>/);
  assert.match(text, /Writers and implementers.*sandbox.*exact command.*own checkout/);
  assert.match(text, /new project or a requested toolchain change.*mise\.toml.*mise lock.*mise\.lock/);
  assert.match(text, /new project in an empty directory.*git init.*parent repo/);
  assert.match(text, /mise lock --check.*mise install --locked.*initial commit.*before delegating/);
  assert.match(text, /Workers.*own checkout.*both files.*base commit/);
  assert.match(text, /Workers verify.*git rev-parse HEAD.*before editing.*report both IDs/);
  assert.match(text, /queued worktree from HEAD.*until those worktrees exist.*cross-feature tests/);
  assert.match(text, /full expected commit ID.*repository lock.*git rev-parse HEAD.*abbreviated ID.*unique commit.*pending edits/);
  assert.match(text, /README.*mise trust --show.*inspect.*mise trust .*mise lock --check.*mise install --locked/);
  assert.match(text, /After the initial commit.*reassess.*file ownership.*shared interface/);
  assert.match(text, /existing repo.*global defaults.*invent.*pin/);
  assert.match(text, /at least two substantial parts.*independently.*piw-implementer.*before your first implementation edit.*separate Git worktree/);
  assert.match(text, /Work alone on a small fix.*tightly coupled.*coordination time and model cost/);
  assert.match(text, /working alone.*reversing their priority.*higher-priority conditions equal.*exact result/);
  assert.match(text, /fallback favour the opposite outcome/);
  assert.match(text, /each final output independently.*across groups.*within each group.*boundary values.*output formatting/);
  assert.match(text, /After integration or a solo build.*public interface.*valid inputs.*combined result.*formatting limit.*type and exact value.*no partial result/);
  assert.match(text, /assertion that would fail.*both behaviours pass.*add the missing case.*Reviewers trace/);
  assert.match(text, /acceptance rules in full.*original specification/);
  assert.match(text, /distinct files.*Keep working on an independent part/);
  assert.match(text, /Inspect returned commits.*dependency order.*combined change.*original acceptance criteria/);
  assert.match(text, /new Python project.*_\.python\.venv.*\.venv\/.*Each checkout/);
  assert.match(text, /reviewer starts.*tested revision.*pending edits.*exact check command.*counts or failures.*untested.*missing or stale evidence/);
  assert.match(text, /assigned worker.*Do not delegate further, merge or publish/);
  assert.match(text, /piw_recovery.*saved branches.*Reuse verified results.*remaining authorised work.*original worker is inactive/);
  assert.doesNotMatch(text, /For requested teamwork|go straight to/);
  assert.equal(syncInstructions(dir).changed, false);
  assert.equal(syncInstructions(dir, true).changed, false);
  assert.deepEqual(readdirSync(dir), ["AGENTS.md"]);
});

test("upgrade replaces only the managed block and preserves personal text on both sides", t => {
  const { dir, file } = fixture(t);
  const prefix = "\uFEFF# Personal\r\nKeep naïve café names — exactly.";
  const suffix = "\r\n## Local rules\r\nKeep trailing whitespace.  ";
  writeFileSync(file, prefix);
  syncInstructions(dir);
  const fresh = readFileSync(file, "utf8");
  assert.ok(fresh.startsWith(prefix + "\r\n\r\n"));
  assert.doesNotMatch(fresh, /(?<!\r)\n/);
  const stale = fresh.replace("Daily Skills", "older version") + suffix;
  writeFileSync(file, stale);
  assert.throws(() => syncInstructions(dir, true), /Missing or outdated/);
  assert.equal(readFileSync(file, "utf8"), stale);
  assert.equal(syncInstructions(dir).changed, true);
  assert.equal(readFileSync(file, "utf8"), fresh + suffix);
  assert.equal(syncInstructions(dir).changed, false);
});

test("use the active global instructions without shadowing other context files", t => {
  const { dir, file } = fixture(t);
  const alt = join(dir, "CLAUDE.md");
  const override = join(dir, "AGENTS.override.md");
  writeFileSync(alt, "Personal");
  assert.equal(syncInstructions(dir).file, alt);
  assert.deepEqual(readdirSync(dir), ["CLAUDE.md"]);
  assert.ok(readFileSync(alt, "utf8").startsWith("Personal\n\n"));
  writeFileSync(file, "Default");
  writeFileSync(override, "Personal override");
  assert.equal(syncInstructions(dir).file, override);
  assert.equal(readFileSync(file, "utf8"), "Default");
  assert.ok(readFileSync(override, "utf8").startsWith("Personal override\n\n"));
});

test("damaged, repeated or linked instructions cannot cause unrelated content loss", t => {
  const { dir, file } = fixture(t);
  syncInstructions(dir);
  const text = readFileSync(file, "utf8");
  for (const input of [text.split("\n")[0], text + text, "<!-- pi-wezterm:end -->", "prefix" + text, Buffer.from([255])]) {
    writeFileSync(file, input);
    assert.throws(() => syncInstructions(dir));
    assert.deepEqual(readFileSync(file), Buffer.from(input));
  }
  writeFileSync(file, "Linked file");
  linkSync(file, join(dir, "linked"));
  assert.throws(() => syncInstructions(dir), /linked/);
  assert.equal(readFileSync(file, "utf8"), "Linked file");
});
