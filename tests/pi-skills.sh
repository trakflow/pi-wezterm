#!/usr/bin/env bash
# Run in a disposable, provisioned Pi WezTerm sandbox. Stop before inference.
set -euo pipefail
export HOME=/root PATH="/opt/piw/runtime/bin:/opt/piw/current/node_modules/.bin:$PATH"
export PI_CODING_AGENT_DIR=/root/.pi/agent PIW_SESSION=9284 PIW_WORK_MODE=task
export RADIUS_API_KEY=offline-test-placeholder
unset TMUX
app=$(dirname "$(readlink -f /opt/piw/check.sh)")
node "$app/skills.mjs" check
node "$app/instructions.mjs" check
tmp=$(mktemp -d /tmp/piw-check-XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export PIW_HISTORY_DIR="$tmp/history" PIW_RUN_ID=probe-new
mkdir -p "$PIW_HISTORY_DIR/.piw-recovery"
printf '%s\n' '{"kind":"worker","state":"running","run":"probe-old"}' > "$PIW_HISTORY_DIR/.piw-recovery/worker-0000000000000000.json"
printf '%s\n' '{"claims":["ticket:1"]}' > "$PIW_HISTORY_DIR/.piw-task.json"
python3 -B "$app/coordination.py" install
export PATH="$app/commands:$PATH"
cat > probe.mjs <<'EOF'
import assert from "node:assert/strict";
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
export default function (pi) {
  let input;
  pi.on("before_agent_start", event => { input = event.prompt; });
  pi.on("agent_start", (_, ctx) => {
    try {
      const prompt = ctx.getSystemPrompt();
      const root = process.env.PI_CODING_AGENT_DIR + "/skills/daily-skills";
      const names = Array.from(prompt.matchAll(/<name>([a-z0-9-]+)<\/name>/g), m => m[1]);
      for (const name of readdirSync(root)) {
        assert.equal(names.filter(n => n === name).length, 1, "Expected exactly one entry for " + name);
      }
      const name = process.env.PIW_TEST_SKILL;
      const marker = ["spec", "tickets"].includes(name) ? "Daily Skills planning turn" : "Daily Skills and Tintin are available";
      assert.ok(prompt.includes("Trakflow Daily Skills") && prompt.includes(marker), "Missing guidance for " + name);
      for (const tool of ["Agent", "piw_integrate", "piw_recovery", "piw_claim"]) {
        assert.ok(pi.getActiveTools().includes(tool), "Missing writer tool " + tool);
      }
      if (name === "empty-folder") {
        assert.match(prompt, /review assignment.*base and tested commit IDs from Git.*exact locked check command and result/);
        assert.match(prompt, /Respect turn budgets.*omit max_turns for implementers/);
        assert.match(prompt, /Queued workers start from HEAD.*promised base/);
        assert.match(prompt, /steer_subagent only once a worker is running.*Never repeat an accepted message/);
        assert.match(prompt, /full expected commit ID.*git rev-parse HEAD.*abbreviated ID/);
        assert.match(prompt, /working alone.*reversing their priority.*higher-priority conditions equal.*exact result/);
        assert.match(prompt, /each final output independently.*across groups.*within each group.*boundary values.*output formatting/);
        assert.match(prompt, /After integration.*public interface.*type and exact value.*no partial result/);
        assert.match(prompt, /Test the integrated public interface.*scope of grouped results.*representation limit.*after parsing/);
        assert.match(prompt, /assertion that would fail.*both behaviours pass.*add the missing case/);
        assert.match(prompt, /requirements review include the relevant acceptance rules in full.*source in the checkout/);
        assert.match(prompt, /initial commit before dispatch/);
        assert.match(prompt, /mise lock --check/);
        assert.deepEqual(readdirSync("."), [], "Opening an empty folder must not initialise a project");
        writeFileSync("../empty-check", "verified");
        process.exit(0);
      }
      assert.match(prompt, /1 saved claim and 1 unfinished operation/);
      const skill = readFileSync(root + "/" + name + "/SKILL.md", "utf8").replaceAll("\r\n", "\n");
      const body = skill.split("\n---\n").slice(1).join("\n---\n").trim();
      assert.ok(body && input.replaceAll("\r\n", "\n").includes(body), "Wrong command expansion for " + name);
      writeFileSync("verified", name);
      process.exit(0);
    } catch (error) {
      console.error(error.message);
      process.exit(1);
    }
  });
}
EOF
mkdir blank
(
    cd blank
    PIW_WORK_MODE=shared PIW_TEST_SKILL=empty-folder timeout 30 pi --offline --no-session --no-mcp \
        --extension "$app/router.js" --extension "$tmp/probe.mjs" --tools +codemode --model jev/auto -p "Test." </dev/null
)
[[ $(cat empty-check) == verified ]]
echo "OK empty folder, writer tools and project guidance without side effects"
count=0
for skill in "$PI_CODING_AGENT_DIR"/skills/daily-skills/*/SKILL.md; do
    name=$(basename "$(dirname "$skill")")
    PIW_TEST_SKILL=$name timeout 30 pi --offline --no-session --no-mcp --extension "$app/router.js" \
        --extension "$tmp/probe.mjs" --tools +codemode --model jev/auto -p "/skill:$name Test expansion." </dev/null
    [[ $(cat verified) == "$name" ]]
    echo "OK /skill:$name"
    count=$((count + 1))
done
[[ $count -ge 25 ]]
echo "Pi expanded all $count Daily Skills with Tintin and writer recovery available."
