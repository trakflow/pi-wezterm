import test from "node:test";
import assert from "node:assert/strict";
import { cpSync, mkdtempSync, mkdirSync, rmSync, writeFileSync, readFileSync, readdirSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { EventEmitter } from "node:events";
import { execFile, execFileSync } from "node:child_process";
import { promisify } from "node:util";
import tintin, { configure, installed, trackWorkers } from "../guest/tintin.mjs";

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), "piw-tintin-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test("Tintin requires a Pi package record, installed package and entry point", t => {
  const dir = fixture(t);
  const path = join(dir, "npm/node_modules/@tintinweb/pi-subagents");
  const save = packages => writeFileSync(join(dir, "settings.json"), JSON.stringify({ packages }));
  assert.equal(installed(dir), false);
  save(["npm:pi-subagents"]);
  assert.throws(() => installed(dir), /conflict/);
  save([{ source: "npm:@tintinweb/pi-subagents@0.27.0" }]);
  mkdirSync(join(path, "src"), { recursive: true });
  writeFileSync(join(path, "package.json"), JSON.stringify({ name: "@tintinweb/pi-subagents", version: "0.27.0" }));
  assert.equal(installed(dir), false);
  writeFileSync(join(path, "src/index.ts"), "");
  assert.equal(installed(dir), "0.27.0");
  save(["npm:@tintinweb/pi-subagents"]);
  assert.equal(installed(dir), "0.27.0");
});

test("fresh roles use Jev and separate conversations, preserving user choices on refresh", t => {
  const dir = fixture(t);
  const read = file => readFileSync(join(dir, file), "utf8");
  const cfg = configure(dir);
  assert.deepEqual([cfg.maxConcurrent, cfg.maxConcurrentForeground, cfg.sessionLayout], [3, 2, "per-parent"]);
  for (const agent of ["reviewer", "implementer"]) {
    const role = read("agents/piw-" + agent + ".md");
    if (agent === "implementer") assert.match(role, /commit.*coordinating session.*merging and pushing/);
    assert.match(role, /model: jev\/auto\ninherit_context: false\nskills: true\nextensions: true/);
    assert.match(role, agent === "reviewer" ? /^isolation: off$/m : /^isolation: worktree$/m);
    if (agent === "reviewer") assert.doesNotMatch(role, /^run_in_background:/m);
  }
  const loader = "extensions/piw-tintin.js";
  assert.match(read(loader), /export \{ default \} from .*tintin\.mjs/);
  assert.deepEqual(configure(dir), cfg);
  writeFileSync(join(dir, "subagents.json"), '{"maxConcurrent":1,"custom":true}');
  writeFileSync(join(dir, "agents/piw-reviewer.md"), "edited");
  assert.deepEqual(configure(dir), { ...cfg, maxConcurrent: 1, custom: true });
  assert.equal(read("agents/piw-reviewer.md"), "edited");
  writeFileSync(join(dir, loader), "// personal");
  assert.throws(() => configure(dir), /preserved/);
  assert.equal(read(loader), "// personal");
});

test("both unmodified roles gain independent guidance for testing competing rules", t => {
  const dir = fixture(t);
  configure(dir);
  for (const [role, addition, expected] of [
    ["reviewer", /For requirements review, .*?specification\. /, /flag missing acceptance rules.*priority reversed.*no assertion would fail/],
    ["implementer", /Where rules compete, .*?alternative\. /, /hold higher-priority conditions equal.*reversing.*exact result.*assertion would fail/],
  ]) {
    const file = join(dir, "agents/piw-" + role + ".md");
    const current = readFileSync(file, "utf8");
    assert.match(current, expected);
    assert.match(current, /each final output independently.*groups combine.*fallback favours the opposite outcome.*boundary values/);
    assert.match(current, /group order.*overall order.*both outcomes.*same answer.*individually valid.*formatting limit/);
    const foreground = current.replace(/^isolation: off$/m, "run_in_background: false\nisolation: off");
    const v016 = foreground.replace("exclude_extensions: builtin:mcp\n", "");
    const v015 = v016
      .replace("ext:piw-tintin/piw_diff", "bash")
      .replace(/Use piw_diff .*?pending edits only\. /, "Use bash only for read-only file and Git inspection. ")
      .replace(/Verify each path:line .*?as predictions\. /, "");
    const lastRelease = v015
      .replace(/Make group order .*?formatting limit\. /, "");
    const previous = lastRelease
      .replace(/Check each final output independently, .*?output formatting\. /, "")
      .replace("Report which assertion distinguishes the outcomes or, if no assertion would fail,", "If no assertion would fail,");
    const original = previous.replace(addition, "");
    const releases = [original, previous, lastRelease];
    if (role === "reviewer") releases.push(v015, v016, foreground);
    assert.equal(new Set([...releases, current]).size, releases.length + 1);
    for (const stock of releases) {
      writeFileSync(file, stock + "Personal instructions");
      configure(dir);
      assert.equal(readFileSync(file, "utf8"), stock + "Personal instructions");
      writeFileSync(file, stock);
      configure(dir);
      assert.equal(readFileSync(file, "utf8"), current);
    }
  }
});

test("a stock reviewer upgrades to evidence-based review and custom reviewers stay untouched", t => {
  const dir = fixture(t);
  configure(dir);
  const file = join(dir, "agents/piw-reviewer.md");
  const current = readFileSync(file, "utf8");
  assert.match(current, /Do not run project code, tests, probes, setup or installs/);
  assert.match(current, /test command, revision and result.*missing or stale results.*writer any checks/);
  assert.match(current, /^tools: read, grep, find, ls, ext:piw-tintin\/piw_diff$/m);
  assert.match(current, /^exclude_extensions: builtin:mcp$/m);
  assert.doesNotMatch(readFileSync(join(dir, "agents/piw-implementer.md"), "utf8"), /exclude_extensions:.*builtin:mcp/);
  assert.match(current, /Use piw_diff.*base commit ID.*verify HEAD/);
  assert.match(current, /Verify each path:line.*numbered grep.*exact assertion.*earlier assertions.*predicted failures/);
  const stock = [
    "---", "name: piw-reviewer",
    'description: "Review one axis of a diff, such as standards or specification. Return findings without editing files."',
    "model: jev/auto", "inherit_context: false", "skills: true", "extensions: true",
    "run_in_background: false", "isolation: off", "tools: read, grep, find, ls, bash", "---", "",
    "Review only the requested axis. Use bash only for read-only inspection. Report file and line references. Do not make changes.", "",
  ].join("\n");
  writeFileSync(file, stock);
  configure(dir);
  assert.equal(readFileSync(file, "utf8"), current);
  for (const original of [stock, current]) {
    writeFileSync(file, original + "Personal instructions");
    configure(dir);
    assert.equal(readFileSync(file, "utf8"), original + "Personal instructions");
  }
});

test("upgrade the previous stock implementer only, retaining personal edits", t => {
  const dir = fixture(t);
  configure(dir);
  const file = join(dir, "agents/piw-implementer.md");
  const current = readFileSync(file, "utf8");
  assert.match(current, /independent feature.*tests and documentation/);
  assert.match(current, /isolation: worktree\ndisallowed_tools: Agent, SubagentWorkflow, piw_claim, piw_integrate/);
  assert.doesNotMatch(current, /^allowed_subagents:/m);
  assert.match(current, /Do not delegate, merge, push or publish.*full commit ID/);
  const stock = [
    "---", "name: piw-implementer",
    'description: "Implement a ticket in an isolated Git worktree. Use for delegated code changes."',
    "model: jev/auto", "inherit_context: false", "skills: true", "extensions: true", "isolation: worktree", "---", "",
    "Work only in your assigned Git worktree. Follow the ticket and the repository conventions. Test and commit the scoped changes. Return the branch, commit and results to the coordinating session, which handles merging and pushing.", "",
  ].join("\n");
  writeFileSync(file, stock);
  configure(dir);
  assert.equal(readFileSync(file, "utf8"), current);
  for (const original of [stock, current]) {
    writeFileSync(file, original + "Personal instructions");
    configure(dir);
    assert.equal(readFileSync(file, "utf8"), original + "Personal instructions");
  }
});

test("linked workers import their own packages even from test scripts, without changing the parent",
  { skip: process.platform !== "linux" }, async t => {
    const dir = fixture(t), handlers = {};
    const app = join(dir, "Pi's app");
    cpSync(new URL("../guest/", import.meta.url), app, {recursive:true});
    execFileSync("python3", ["-B", join(app,"coordination.py"), "install"]);
    const {default:workerExtension} = await import(pathToFileURL(join(app,"tintin.mjs")).href);
    workerExtension({ events: new EventEmitter(), on: (event, handler) => handlers[event] = handler });
    const git = (...args) => execFileSync("git", ["-C", dir, ...args], {stdio:"pipe"});
    git("init", "-q", "-b", "main");
    git("-c", "user.email=test@example.invalid", "-c", "user.name=test", "commit", "--allow-empty", "-qm", "base");
    writeFileSync(join(dir,"version_test.py"), "value='parent'");
    const before = process.env.PYTHONPATH;
    const invoke = (cwd, command, toolName = "bash") => {
      const event = { toolName, input:{command} };
      handlers.tool_call(event, {cwd});
      return event.input.command;
    };
    assert.equal(invoke(dir,"pwd"),"pwd");
    const children = ["worker one's","worker two"].map((name,i) => {
      const root = join(dir, name);
      git("worktree","add","--detach",root,"HEAD");
      mkdirSync(join(root,"tests"));
      if (i) mkdirSync(join(root,"src"));
      writeFileSync(join(root,i ? "src" : "", "version_test.py"), "value=" + JSON.stringify(name));
      writeFileSync(join(root,"tests","run.py"), "import version_test; print(version_test.value)");
      return root;
    });
    await Promise.all(children.map(async (root,i) => {
      const cwd = join(root,"tests");
      assert.equal(invoke(cwd,"pwd","read"),"pwd");
      const command = invoke(cwd,"python3 run.py");
      assert.equal(invoke(cwd,command),command);
      const {stdout} = await promisify(execFile)("bash", ["-c", command], {cwd,env:{...process.env,PYTHONPATH:dir}});
      assert.equal(stdout.trim(), i ? "worker two" : "worker one's");
      // The root's parent contains a different package. Reproduce an agent
      // overriding the default from the wrong directory, with and without env.
      const explicit = invoke(root, [
        "set -eu",
        "PYTHONPATH=.. python3 tests/run.py",
        "env PYTHONPATH=.. python3 tests/run.py",
        "env -u PYTHONPATH python3 tests/run.py",
        "cd tests && PYTHONPATH=../.. python3 run.py",
      ].join("\n"));
      const overridden = await promisify(execFile)("bash", ["-c", explicit], {cwd:root,timeout:6000});
      assert.deepEqual(overridden.stdout.trim().split("\n"),Array(4).fill(i ? "worker two" : "worker one's"));
    }));
    assert.equal(invoke(dir,"pwd"),"pwd");
    assert.equal(process.env.PYTHONPATH, before);
  });

test("mise guidance uses the current checkout for Pi and fresh Tintin workers without running a project", t => {
  const dir = fixture(t), handlers = {}, active = [];
  tintin({ events: new EventEmitter(), on: (event, handler) => handlers[event] = handler,
    getActiveTools: () => active });
  const nested = join(dir, "sub");
  mkdirSync(nested);
  mkdirSync(join(dir, ".git"));
  const prompt = () => handlers.before_agent_start({ systemPrompt:"base" }, {cwd:nested})?.systemPrompt;
  assert.equal(prompt(), undefined);
  writeFileSync(join(dir, ".mise.toml"), "this is never executed");
  assert.match(prompt(), /\.mise\.toml.*mise trust --show.*Reviewers must not install.*mise exec --/);
  assert.match(prompt(), /mise trust \.\/\.mise\.toml after checking its sources and hooks/);
  assert.match(prompt(), /Reviewers inspect the writer's test evidence.*leave execution to the writer.*Never substitute a system runtime/);
  assert.doesNotMatch(prompt(), /--locked|piw-implementer/);
  writeFileSync(join(dir, "mise.lock"), "");
  assert.match(prompt(), /mise lock --check, mise install --locked and MISE_LOCKED=1/);
  active.push("Agent");
  assert.match(prompt(), /MISE_LOCKED=1 mise exec --.*\nDaily Skills.*piw-implementer/);
  mkdirSync(join(nested, ".git"));
  assert.doesNotMatch(prompt(), /mise exec/);
});

test("a queued assignment is acknowledged once and preserves the worker ID and result", () => {
  const hooks = {};
  tintin({ events: new EventEmitter(), on: (name, fn) => hooks[name] = fn });
  const details = { status: "background", agentId: "agent-1" };
  const message = "Agent queued in background.\nAgent ID: agent-1\nType: Explore\nDescription: Check setup";
  const part = { type: "text", text: message, annotations: { priority: 1 } };
  const event = { toolName: "Agent", details, content: [part], isError: false };
  const change = hooks.tool_result(event);
  assert.deepEqual(Object.keys(change), ["content"]);
  assert.ok(change.content[0].text.startsWith(message + "\n"));
  assert.match(change.content[0].text, /get_subagent_result.*Do not duplicate/);
  assert.deepEqual(change.content[0].annotations, part.annotations);
  assert.equal(part.text, message);
  for (const override of [change, { isError: true }, { toolName: "read" }, { details: undefined },
    { details: { ...details, agentId: "another" } }, { details: { ...details, status: "completed" } },
    { content: [{ ...part, text: message.replace("queued", "started") }] }, { content: [part, part] }]) {
    assert.equal(hooks.tool_result({ ...event, ...override }), undefined);
  }
});

test("a refused queued steer is an error while accepted pending and sent messages stay intact", () => {
  const handlers = {};
  tintin({ events: new EventEmitter(), on: (name, fn) => handlers[name] = fn });
  const result = (text, overrides = {}) => handlers.tool_result({
    toolName: "steer_subagent", input: { agent_id: "agent-1" },
    content: [{ type: "text", text }], isError: false, ...overrides,
  });
  const refusal = 'Agent "agent-1" is not running (status: queued). Cannot steer a non-running agent.';
  assert.deepEqual(result(refusal), { isError: true });
  assert.equal(result("Steering message queued for agent agent-1. It will be delivered once the session initializes."), undefined);
  assert.equal(result("Steering message sent to agent agent-1. The agent will process it after its current tool execution."), undefined);
  assert.equal(result(refusal, { isError: true }), undefined);
  assert.equal(result(refusal, { toolName: "read" }), undefined);
  assert.equal(result(refusal, { input: { agent_id: "agent-2" } }), undefined);
  assert.equal(result(refusal, { content: [] }), undefined);
});

test("worker count is scoped, handles duplicate messages, failure and shutdown", () => {
  const events = new EventEmitter();
  const marks = [];
  trackWorkers({ events }, (name, value) => {
    assert.equal(name, "PIW_AGENTS");
    marks.push(value);
  });
  for (const [event, id] of [["ready"], ["started", "A"], ["started", "A"], ["started", "B"],
    ["failed", "C"], ["completed", "B"], ["failed", "A"], ["started", "C"], ["disposed"]]) {
    events.emit("subagents:" + event, { id });
  }
  assert.deepEqual(marks, ["0", "1", "2", "1", "0", "1", "0"]);
});

test("worker recovery retains failures and interruptions without storing assignments", t => {
  const events = new EventEmitter();
  const home = fixture(t), dir = join(home, ".piw-recovery");
  trackWorkers({ events }, () => {}, { PIW_HISTORY_DIR: home, PIW_RUN_ID: "run-1" });
  const records = () => readdirSync(dir).map(file => JSON.parse(readFileSync(join(dir, file))));
  for (const id of ["A", "B", "C", "C"]) {
    events.emit("subagents:started", { id, type: "piw-reviewer", description: "private assignment" });
  }
  assert.equal(records().length, 3);
  assert.doesNotMatch(JSON.stringify(records()), /private assignment/);
  events.emit("subagents:completed", { id: "A" });
  events.emit("subagents:failed", { id: "B" });
  events.emit("subagents:disposed");
  events.emit("subagents:ready");
  assert.deepEqual(records().map(r => r.workerId + ":" + r.state).sort(), ["B:failed", "C:interrupted"]);
});

test("delegation guidance requires Agent and the parent keeps its existing search tool", () => {
  const handlers = {};
  const active = [];
  tintin({ events: new EventEmitter(), on: (event, handler) => handlers[event] = handler,
    getActiveTools: () => active, getAllTools: () => [{ name: "web_search" }] });
  handlers.session_start();
  const event = { systemPrompt: "Original" };
  assert.equal(handlers.before_agent_start(event), undefined);
  for (const name of ["tickets", "spec"]) {
    const prompt = '<skill name="' + name + '" location="/root/.pi/agent/skills/daily-skills/' + name + '/SKILL.md">Instructions</skill>\n\nExample brief';
    const result = handlers.before_agent_start({ ...event, prompt }).systemPrompt;
    assert.match(result, /current feature brief.*requirements to document.*unnamed feature.*undecided cases/);
    assert.doesNotMatch(result, /Example brief/);
    const history = [{role: "user", content:[{type: "text", text:"Previous topic"}]},
      {role: "user", content:[{type:"text", text:prompt}, { type:"image" }]}, {role:"assistant"}];
    const { messages } = handlers.context({messages: history});
    assert.equal(messages[0], history[0]);
    assert.equal(messages[1].content[1], history[1].content[1]);
    assert.equal(history[1].content[0].text, prompt);
    assert.match(messages[1].content[0].text, /Current request for this skill:\nExample brief/);
    assert.equal(handlers.context({ messages }), undefined);
    assert.equal(handlers.context({ messages: [...history, history[0]] }), undefined);
    assert.equal(handlers.before_agent_start({ ...event, prompt: prompt.replace("daily-skills", "personal") }), undefined);
  }
  const improve = '<skill name="improve" location="/root/.pi/agent/skills/daily-skills/improve/SKILL.md">Info</skill>\nBaseline 6/4 ms. Batch: 2/2 ms';
  const result = handlers.context({ messages: [{ role: "user", content: [{ type: "text", text: improve }] }] });
  assert.match(result.messages[0].content[0].text, /time saved 3\.00 ms/);
  active.push("Agent");
  const prompt = handlers.before_agent_start(event).systemPrompt;
  assert.match(prompt, /^Original\n.*piw-implementer.*piw-reviewer.*Jev/);
  assert.match(prompt, /Daily Skills and Tintin are available without a special request/);
  assert.match(prompt, /combining reviews.*numbered source.*correct inaccurate references.*predicted failures.*command and result/);
  assert.doesNotMatch(prompt, /requested coordination|Use build|Use Daily Skills team/);
  assert.match(prompt, /two or more substantial.*piw-implementer.*background worktrees before you start coding/);
  assert.match(prompt, /new project.*shared setup.*initial commit.*before dispatch/i);
  assert.match(prompt, /review and trust.*mise lock .*mise lock --check.*initial commit/i);
  assert.match(prompt, /working alone.*reviewer's examples.*both outcomes.*public interface/i);
  assert.match(prompt, /worktrees inherit.*committed files/);
  assert.match(prompt, /new Python projects.*checkout-relative \.venv in mise\.toml/);
  assert.match(prompt, /review assignment.*base and tested commit IDs from Git.*pending edits.*exact locked check command and result.*not run.*Omit secrets/);
  assert.match(prompt, /reviewers read-only source and Git inspection only.*writer runs.*mutations in temporary copies/);
  assert.match(prompt, /cannot see the original request.*acceptance rules in full.*source in the checkout/);
  assert.match(prompt, /After the first commit.*reassess.*before writing.*tests/);
  assert.match(prompt, /small fixes and tightly coupled work local.*explicit instructions.*capacity/);
  assert.match(prompt, /Respect turn budgets.*omit max_turns for implementers.*commit and report.*saved branch and test evidence/);
  assert.match(prompt, /Before sending.*Agent calls.*requested worker count.*one call per assignment.*same batch/);
  assert.match(prompt, /parallel reviews.*run_in_background.*same batch.*piw_diff.*HEAD/);
  assert.match(prompt, /Queued workers start from HEAD.*promised base.*dispatch in batches/);
  assert.match(prompt, /steer_subagent only once a worker is running.*Never repeat an accepted message/);
  assert.match(prompt, /repository instructions, skill paths, owned files and acceptance checks.*comparison base/);
  assert.match(prompt, /integrates sequentially with piw_integrate.*Workers do not delegate further/);
  assert.match(prompt, /early reviewers.*other worktrees.*combined behaviour after integration/);
  assert.match(prompt, /Test the integrated public interface.*scope of grouped results.*representation limit.*after parsing/);
});
