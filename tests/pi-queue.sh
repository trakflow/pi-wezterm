#!/usr/bin/env bash
# Run in a fresh sandbox with stock roles. Real Pi and Tintin tools, scripted local model.
set -euo pipefail
pi=/opt/piw/current/node_modules/.bin/pi
installed=/root/.pi/agent
test -x "$pi"
test -f "$installed/npm/node_modules/@tintinweb/pi-subagents/src/index.ts"
tmp=$(mktemp -d /tmp/piw-queue-XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp" PI_CODING_AGENT_DIR="$tmp/profile" PATH="/opt/piw/runtime/bin:$PATH"
unset RADIUS_API_KEY PIW_HISTORY_DIR PIW_RUN_ID PIW_SESSION PIW_WORK_MODE TMUX
mkdir -p profile/{agents,extensions} sessions
printf '%s\n' '{"maxConcurrent":1,"worktreeIsolation":false,"sessionLayout":"per-parent"}' >profile/subagents.json
printf '%s\n' '{"packages":["/root/.pi/agent/npm/node_modules/@tintinweb/pi-subagents"]}' >profile/settings.json
# Exercise first-turn tool discovery. With --no-mcp the reviewer can appear
# restricted even when a configured server would activate Code Mode on startup.
cat >profile/mcp.json <<'JSON'
{"mcpServers":{"fixture":{"command":"python3","args":["-u","fixture.py"],"exposure":"codemode"}}}
JSON
cat >fixture.py <<'PY'
import json, sys
for line in sys.stdin:
    request = json.loads(line)
    if "id" not in request:
        continue
    result = {}
    if request["method"] == "initialize":
        result = {"protocolVersion": request["params"]["protocolVersion"], "capabilities": {"tools": {}},
                  "serverInfo": {"name": "fixture", "version": "1"}}
    elif request["method"] == "tools/list":
        result = {"tools": [{"name": "echo", "description": "Test fixture", "inputSchema": {"type": "object"}}]}
    print(json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}))
PY
cp "$installed/extensions/piw-tintin.js" profile/extensions/
app=$(dirname "$(readlink -f /opt/piw/check.sh)")
cp "$app/pi-instructions.md" profile/AGENTS.md
# Keep the installed role text. Use the offline provider and run both jobs
# in this temporary directory so the test never touches a project checkout.
for role in piw-implementer piw-reviewer; do
    sed -e 's|^model: .*|model: localqueue/fixture|' -e 's|^isolation: .*|isolation: off|' \
        -e 's|^run_in_background: .*|run_in_background: true|' \
        "$installed/agents/$role.md" > "profile/agents/$role.md"
    grep -qx 'model: localqueue/fixture' "profile/agents/$role.md"
done
cat >profile/extensions/localqueue.js <<'JS'
import { createAssistantMessageEventStream } from "@earendil-works/pi-ai";
import { existsSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";

const mark = name => writeFileSync(name, "1");
const text = m => Array.isArray(m.content) ? m.content.map(c => c.text).join("") : m.content;
const say = text => ({ type: "text", text });
const call = (n, name, args) => ({ type: "toolCall", id: "action" + n, name, arguments: args });
async function wait(name) {
  for (let i = 0; i < 500; i++) {
    if (existsSync(name)) return;
    await new Promise(resolve => setTimeout(resolve, 40));
  }
  throw Error("Timeout waiting for " + name);
}

async function next(messages, system) {
  const users = messages.filter(m => m.role === "user").map(text);
  if (users[0].includes("RUN_ALPHA")) {
    if (hasOutputChecks(system) && system.includes("hold higher-priority conditions equal")) mark("implementer-guidance");
    mark("alpha-active");
    await wait("release-alpha");
    return say("Alpha finished");
  }
  if (users[0].includes("RUN_BRAVO")) {
    if (hasOutputChecks(system) && system.includes("flag missing acceptance rules") &&
        system.includes("Report which assertion distinguishes")) mark("reviewer-guidance");
    mark("bravo-active");
    if (users.includes("RETRY")) {
      mark("received");
      return say("Bravo finished");
    }
    await wait("release-bravo");
    return say("Bravo ready");
  }
  const results = messages.filter(m => m.role === "toolResult");
  const n = results.length, last = results.at(-1);
  if (n < 2) {
    if (n === 1) await wait("alpha-active");
    const name = n ? "bravo" : "alpha";
    return call(n, "Agent", { subagent_type: n ? "piw-reviewer" : "piw-implementer", name, run_in_background: true,
      prompt: "RUN_" + name.toUpperCase(), description: "Hold worker " + name });
  }
  if (n === 2) {
    assert.equal(existsSync("bravo-active"), false);
    if (!last.isError && text(last).includes("Agent queued in background.") &&
        text(last).includes("get_subagent_result. Do not duplicate")) mark("accepted-job");
    return call(n, "steer_subagent", { agent_id: "bravo", message: "EARLY" });
  }
  if (n === 3) {
    assert.equal(last.isError, true);
    assert.match(text(last), /status: queued/);
    mark("release-alpha");
    await wait("bravo-active");
    return call(n, "steer_subagent", { agent_id: "bravo", message: "RETRY" });
  }
  assert.equal(last.isError, false);
  mark("release-bravo");
  await wait("received");
  return say("Finished");
}

function hasOutputChecks(system) {
  return ["including how groups combine", "fallback favours the opposite outcome",
    "both outcomes", "individually valid", "formatting limit"].every(part => system.includes(part));
}

// The fixture supplies only assistant messages. Pi dispatches every tool call
// and passes the resulting error flag through its normal transcript.
function streamSimple(model, context) {
  const stream = createAssistantMessageEventStream();
  const cost = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 };
  const out = { role: "assistant", content: [], api: model.api, model: model.id,
    provider: model.provider, usage: { input: 1, output: 1, cacheRead: 0, cacheWrite: 0,
      totalTokens: 2, cost }, stopReason: "stop", timestamp: Date.now() };
  stream.push({ type: "start", partial: out });
  // Pi can expose the system instructions in structured message sections.
  const system = JSON.stringify([context.systemPrompt, context.messages.filter(m => m.role === "system")]);
  next(context.messages, system).then(item => {
    out.content = [item];
    const tool = item.type === "toolCall", kind = tool ? "toolcall" : "text";
    if (tool) out.stopReason = "toolUse";
    const part = { contentIndex: 0, partial: out };
    stream.push({ ...part, type: kind + "_start" });
    stream.push({ ...part, type: kind + "_delta", delta: tool ? JSON.stringify(item.arguments) : item.text });
    stream.push({ ...part, type: kind + "_end", ...(tool ? { toolCall: item } : { content: item.text }) });
    stream.push({ type: "done", reason: out.stopReason, message: out });
  }).catch(error => {
    out.stopReason = "error";
    out.errorMessage = error.message;
    stream.push({ type: "error", reason: "error", error: out });
  });
  return stream;
}
export default function (pi) {
  pi.registerProvider("localqueue", {
    baseUrl: "http://127.0.0.1:1", api: "piw-queue-test", apiKey: "offline-fixture", streamSimple,
    models: [{ id: "fixture", name: "Queue fixture", reasoning: false, input: ["text"],
      contextWindow: 128000, maxTokens: 4096, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 } }],
  });
}
JS
timeout 60 "$pi" --offline --model localqueue/fixture --session-dir "$tmp/sessions" -p DRIVER </dev/null
python3 - <<'PY'
from pathlib import Path
import json
histories = []
results = []
for f in Path("sessions").rglob("*.jsonl"):
    rows = [json.loads(line) for line in f.read_text().splitlines()]
    messages = [row["message"] for row in rows if "message" in row]
    histories.append([m["content"][0]["text"] for m in messages if m["role"] == "user"])
    if histories[-1][:1] in (["DRIVER"], ["RUN_BRAVO"]):
        # Pi records the actual tool list and later updates in system messages.
        tools = set()
        for m in messages:
            if m["role"] == "system":
                tools.difference_update(t["name"] for t in m.get("toolsRemoved", []))
                tools.update(t["name"] for t in m.get("toolsAdded", []))
            if m["role"] == "assistant":
                if histories[-1][0] == "DRIVER":
                    assert "codemode" in tools, tools
                else:
                    assert tools == {"read", "grep", "find", "ls", "piw_diff"}, tools
    results.extend(m["isError"] for m in messages
                   if m["role"] == "toolResult" and m.get("toolName") == "steer_subagent")
assert results == [True, False], results
assert sorted(histories) == [["DRIVER"], ["RUN_ALPHA"], ["RUN_BRAVO", "RETRY"]], histories
print("OK queued instruction rejected, running worker received one retry")
assert Path("accepted-job").is_file(), "Missing acknowledgement for queued job"
print("OK coordinator sees that the queued job is already assigned")
for role in ("implementer", "reviewer"):
    assert Path(role + "-guidance").is_file(), "Missing guidance in real " + role + " prompt"
print("OK both Tintin roles received independent test guidance")
print("OK MCP enables Code Mode for the writer while the reviewer keeps only five inspection tools")
PY
