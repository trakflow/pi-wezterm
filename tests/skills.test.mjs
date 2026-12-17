import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, readlinkSync, renameSync, rmSync,
  existsSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { pathToFileURL } from "node:url";
import { refresh, skillContext, snapshot, timingEvidence, validate } from "../guest/skills.mjs";

const files = JSON.parse(readFileSync(new URL("../guest/daily-skills.json", import.meta.url), "utf8"));
const linux = { skip: process.platform !== "linux" && "Guest filesystem test" };

const daily = (name, brief = "") => ({
  role: "user", content: [{ type: "text", text:
    '<skill name="' + name + '" location="/root/.pi/agent/skills/daily-skills/' + name + '/SKILL.md">' +
    "Baseline 10/20 ms. Demo: 2/4 ms.</skill>\n\n" + brief }, { type: "image" }]
});
const readCall = (id, path, offset) => ({ type: "toolCall", name: "read", id, arguments: { path, offset } });
const readResult = (id, text) => ({ role: "toolResult", toolName: "read", toolCallId: id,
  content: [{ type: "text", text }] });

test("improve computes savings from unrounded means, including different sample sizes and slowdowns", () => {
  const brief = "Measure throughput. Baseline 100/104/98 ms. A: 60/58/62 ms, 99 rows. B: 96/100/98 ms, 100 rows.";
  const user = daily("improve", brief);
  const { messages } = skillContext({ messages: [user] });
  const answer = messages[0].content[0].text;
  assert.match(answer, /Baseline \(3 runs\) mean 100\.67 ms/);
  assert.match(answer, /A \(3 runs\) mean 60\.00 ms, time saved 40\.67 ms/);
  assert.match(answer, /B \(3 runs\) mean 98\.00 ms, time saved 2\.67 ms/);
  assert.equal(messages[0].content[1], user.content[1]);
  assert.deepEqual(user, daily("improve", brief));
  assert.equal(skillContext({ messages }), undefined);
  const delta = timingEvidence("Baseline: 1.005 / 1.005 s\nTrial: 1.004/1.004/1.004 s; Slow: 2/2 s");
  assert.match(delta, /mean 1\.01 s/);
  assert.match(delta, /mean 1\.00 s, time saved 0\.00 s/);
  assert.match(delta, /mean 2\.00 s, time saved -1\.00 s/);
});

test("improve skips ambiguous series, mixed units, examples in skill text and unrelated requests", () => {
  for (const brief of ["Baseline: 2/3 s", "Baseline 2/4 s. A: 2/3 ms", "Old: 2/4 ms. A: 2/3 ms",
    "Baseline 2/4 us. A: 2/3 us. a: 1/1 us", "Baseline 1/2 ns. Baseline 3/4 ns. A: 1/2 ns"]) {
    assert.equal(timingEvidence(brief), undefined);
  }
  const user = daily("improve");
  assert.equal(skillContext({ messages: [user] }), undefined);
  const other = { role: "user", content: [{ type: "text", text: "Baseline 8/6 us. A: 4/2 us" }] };
  assert.equal(skillContext({ messages: [user, other] }), undefined);
  const opened = {role: "assistant", content: [readCall("s", "~/.pi/agent/skills/daily-skills/improve/SKILL.md")]};
  const read = readResult("s", "skill");
  assert.equal(skillContext({ messages: [other, opened, { ...read, isError: true }] }), undefined);
  const result = skillContext({ messages: [other, opened, read] });
  assert.match(result.messages[0].content[0].text, /time saved 4\.00 us/);
});

test("team numbers each parallel read at its own offset without changing saved results", () => {
  const calls = { role: "assistant", content: [readCall("a", "src/logic.js"), readCall("b", "notes.md", 42)] };
  const history = [daily("team"), calls, readResult("b", "example\n\n[3 more lines in file. Use offset=43 to continue.]"),
    readResult("a", "begin\r\n\r\noperation\r\n")];
  const original = structuredClone(history);
  const { messages } = skillContext({ messages: history });
  assert.match(messages[2].content[0].text, /"notes.md"\n42 \| example\n\[3 more lines/);
  assert.match(messages[3].content[0].text, /"src\/logic.js"\n1 \| begin\r?\n2 \| \r?\n3 \| operation/);
  assert.deepEqual(history, original);
  assert.equal(skillContext({ messages }), undefined);
  assert.equal(skillContext({ messages: [...history, daily("build")] }), undefined);
});

test("review ignores images, failed or unmatched reads, bad offsets and personal skill files", () => {
  const calls = { role: "assistant", content: [readCall("a", "img"), readCall("b", "missing"),
    readCall("c", "file", 0), readCall("d", "/personal/SKILL.md")] };
  const history = [daily("review"), calls, { ...readResult("a", ""), content: [{ type: "image" }] },
    { ...readResult("b", "error"), isError: true }, readResult("c", "data"), readResult("d", "instructions"),
    readResult("x", "unknown")];
  assert.equal(skillContext({ messages: history }), undefined);
  const unowned = daily("team");
  unowned.content[0].text = unowned.content[0].text.replace("daily-skills", "personal");
  assert.equal(skillContext({ messages: [unowned, calls, readResult("b", "text")] }), undefined);
});

function fixture(t) {
  const base = mkdtempSync(join(tmpdir(), "piw-daily-"));
  t.after(() => rmSync(base, { recursive: true, force: true }));
  const agentDir = join(base, "agent"), root = join(agentDir, "skills"), repo = join(base, "repo");
  mkdirSync(root, { recursive: true });
  mkdirSync(repo);
  const save = (name, text) => {
    const path = join(repo, name);
    mkdirSync(join(path, ".."), { recursive: true });
    writeFileSync(path, text);
  };
  for (const [name, body] of Object.entries(files)) save(name, body);
  const git = (...args) => execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.invalid",
    "-c", "core.hooksPath=/dev/null", ...args], { cwd: repo, stdio: "pipe", encoding: "utf8" });
  const commit = () => { git("add", "--all"); git("commit", "-qm", "Daily revision"); };
  const link = join(root, "daily-skills"), old = join(root, "mattpocock");
  const run = (mode = "manual", now = 100000000) => refresh({ agentDir, base, repo: pathToFileURL(repo).href, mode, now });
  return { base, root, repo, git, commit, save, link, old, run };
}

test("bundled Daily Skills are complete and contain only standalone Markdown and notices", t => {
  const { repo } = fixture(t);
  assert.equal(validate(files), 25);
  assert.deepEqual(snapshot(repo), files);
  for (const [name, body] of Object.entries(files)) {
    if (name.startsWith("skills/")) assert.match(body, /^---\nname: [a-z-]+\ndescription: .+\n---\n/);
  }
  for (const path of Object.keys(files).filter(p => p.startsWith("skills/") || p === "NOTICE.md")) {
    const incomplete = { ...files };
    delete incomplete[path];
    assert.throws(() => validate(incomplete), /missing/i);
  }
  for (const path of ["../escape", "skills/build/SKILL.md", "skills/bad/index.js"]) {
    assert.throws(() => validate({ ...files, [path]: files["skills/tdd/SKILL.md"] }), /Invalid skill/);
  }
});

test("a damaged stage is detected and repaired even at the same revision", linux, t => {
  const { git, commit, run, link, repo, save } = fixture(t);
  git("init", "-qb", "main");
  commit();
  run();
  const original = readlinkSync(link);
  rmSync(join(link, "tdd/SKILL.md"));
  writeFileSync(join(link, "handoff/SKILL.md"), "changed");
  assert.throws(() => run("check"), /missing: tdd.*handoff/);
  assert.match(run("status"), /missing: tdd.*handoff/);
  assert.equal(readlinkSync(link), original);
  assert.match(run("auto"), /25 skills/);
  assert.notEqual(readlinkSync(link), original);
  assert.equal(readFileSync(join(link, "handoff/SKILL.md"), "utf8"), files["skills/handoff/SKILL.md"]);
  assert.match(run("status"), /Integrity: verified[\s\S]*1970-[\s\S]*Upstream: Current/);
  rmSync(join(repo, "skills/handoff/SKILL.md"));
  commit();
  assert.match(run("status"), /Update available/);
  assert.throws(() => run(), /missing handoff/);
  assert.match(run("check"), /25 skills/);
  save("skills/handoff/SKILL.md", files["skills/handoff/SKILL.md"]);
  commit();
  run();
  rmSync(join(link, "review/SKILL.md"));
  assert.match(run("manual"), /25 skills/);
  renameSync(repo, repo + "-offline");
  assert.match(run("status"), /Unknown \(upstream unavailable\)/);
});

test("personal installations are never replaced", t => {
  const { run, link } = fixture(t);
  mkdirSync(link);
  writeFileSync(join(link, "keep"), "personal");
  assert.throws(() => run(), /Keeping personal installation/);
  assert.equal(readFileSync(join(link, "keep"), "utf8"), "personal");
});

test("new offline install replaces only the old managed link and upgrades when Git returns", linux, t => {
  const { base, run, old, link, git, commit, save, repo } = fixture(t);
  const stage = join(base, "skills-oldstage");
  mkdirSync(join(stage, "skills"), { recursive: true });
  writeFileSync(join(stage, ".piw-stage"), "");
  symlinkSync(join(stage, "skills"), old);
  assert.match(run(), /25 skills \(bundled-/);
  assert.equal(existsSync(old), false);
  assert.ok(existsSync(join(stage, "skills")));
  const bundled = readlinkSync(link);
  git("init", "-qb", "published");
  save("skills/build/extra.js", "throw Error('never copy code')");
  save("skills/extra/SKILL.md", "---\nname: extra\ndescription: Extra skill\n---\n# EXTRA\n");
  commit();
  assert.equal(run("auto"), "");
  assert.equal(readlinkSync(link), bundled);
  assert.match(run("manual"), /26 skills/);
  assert.notEqual(readlinkSync(link), bundled);
  assert.ok(!existsSync(join(link, "build/extra.js")));
  assert.match(run("check"), /26 skills/);
  assert.match(run(), /Already current/);
  const active = readlinkSync(link);
  save("skills/build/SKILL.md", "invalid");
  commit();
  assert.throws(() => run("auto", 190000000), /Invalid skill/);
  assert.equal(readlinkSync(link), active);
  rmSync(join(repo, "skills/build/SKILL.md"));
  symlinkSync("../../NOTICE.md", join(repo, "skills/build/SKILL.md"));
  commit();
  assert.throws(() => run(), /Unsafe skill entry/);
  renameSync(repo, repo + "-offline");
  assert.throws(() => run(), /ls-remote/);
  assert.equal(readlinkSync(link), active);
  assert.equal(readFileSync(join(link, "build/SKILL.md"), "utf8"), files["skills/build/SKILL.md"]);
});

test("personal links and folders unrelated to the new installation survive migration", linux, t => {
  const { old, root, run, git, commit } = fixture(t);
  const personal = join(root, "personal");
  mkdirSync(personal);
  symlinkSync(personal, old);
  git("init", "-qb", "main");
  commit();
  run();
  assert.equal(readlinkSync(old), personal);
  rmSync(old);
  mkdirSync(old);
  writeFileSync(join(old, "keep"), "personal");
  run();
  assert.equal(readFileSync(join(old, "keep"), "utf8"), "personal");
});
