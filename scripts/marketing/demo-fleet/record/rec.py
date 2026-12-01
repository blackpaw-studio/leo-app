#!/usr/bin/env python3
"""rec.py <agent> <theme>   (agent: harbor-api | quill-web | orchard-ios; theme: dark | light)

Drives a real Claude Code session in a private tmux at the geometry the demo pane
has, answers only the staged prompts, and snapshots the screen into $REC_OUT
(default /tmp/leo-demo/rec-out) as <agent>.<theme>.snap / .cur / .txt. Rename to
<agent>.<theme>.<cols>.snap when copying into ../screens/real/. Needs the repos
from mkrepos.sh under the real ~/Projects and the real HOME/CLAUDE_CONFIG_DIR
(claude's auth); see ../../README.md, "Real Claude Code screens"."""
import getpass, os, re, subprocess, sys, time, shlex, pathlib

agent, theme = sys.argv[1], sys.argv[2]
SOCK = "/tmp/leo-demo/rec.sock"
OUT = pathlib.Path(os.environ.get("REC_OUT", "/tmp/leo-demo/rec-out")); OUT.mkdir(parents=True, exist_ok=True)
CONF = str(pathlib.Path(__file__).with_name("tmux.conf"))
HOME = os.path.expanduser("~")
# Scrub the caller's agent/session variables but keep HOME and CLAUDE_CONFIG_DIR:
# without them claude is logged out.
SCRUB = re.compile(r"^(LEO_|CLAUDE_CODE_|CLAUDECODE$|CLAUDE_PID$|CLAUDE_EFFORT$|TMUX|OP_|GOOGLE_|SSH_AUTH_SOCK$|TRACEPARENT$|AI_AGENT$|MCP_)")
env = {k: v for k, v in os.environ.items() if not SCRUB.match(k)}

CFG = {
  "harbor-api": dict(cols=136, rows=43, model="opus", effort="high",
    prompt="Add idempotency keys to POST /v1/charges in src/charges/create.ts: when a retry sends the same Idempotency-Key, return the stored response instead of charging again. Add migrations/0042_idempotency_keys.sql for the key table. Keep it small, use no subagents, and use the Read tool to look at files, never Bash. Do not run the tests. Finish by applying the migration to staging: run `npm run migrate -- --env staging` with the Bash tool (it is the only Bash command you should use).",
    bash_ok=r"npm run migrate -- --env staging", stop="prompt"),
  "quill-web": dict(cols=int(os.environ.get("REC_COLS", "67")), rows=43, model="sonnet", effort="low",
    prompt="Add a dark-mode toggle to the editor toolbar. It should follow the system theme until the user picks one, then remember the choice per device. Put it in src/toolbar/ThemeToggle.js, add dark tokens to src/styles/tokens.css, add tests in test/, wire it into the toolbar, then run npm test.",
    bash_ok=r"^(npm test|node --test)", stop="idle"),
  "orchard-ios": dict(cols=136, rows=43, model="sonnet", effort="medium",
    prompt="Cut a TestFlight build of the checkout redesign: run ./scripts/archive.sh and wait for it to finish.",
    pre="Read Package.swift, Sources/Checkout/CheckoutSummaryView.swift and Sources/Checkout/PaymentSheetCoordinator.swift, then explain each file in detail: every type, property and method, and how the pieces fit together. Write it as a long bulleted list of at least 30 bullets.",
    bash_ok=r"\./scripts/archive\.sh", stop="running"),
}[agent]
cols, rows = CFG["cols"], CFG["rows"]
repo = f"{HOME}/Projects/{agent}"

def tmux(*a, check=True):
    return subprocess.run(["tmux", "-S", SOCK, *a], env=env, capture_output=True, text=True, check=check).stdout
def screen(esc=False):
    return tmux("capture-pane", "-p", *(["-e"] if esc else []), "-t", "rec", check=False)
def keys(*k): tmux("send-keys", "-t", "rec", *k)
def die(msg):
    print("FAIL:", msg); print(screen()); tmux("kill-server", check=False); sys.exit(1)

# ~/Projects holds real projects: only reset a repo mkrepos.sh made.
if not os.path.isfile(f"{repo}/.git/.leo-demo-repo"):
    sys.exit(f"refusing to reset {repo}: no demo-repo marker (run record/mkrepos.sh)")
subprocess.run(["git", "-C", repo, "checkout", "-q", "--", "."], check=True)
subprocess.run(["git", "-C", repo, "clean", "-fdq"], check=True)
tmux("kill-server", check=False)
settings = '{"theme":"%s"}' % theme
SYSTEM = ("This is a small throwaway project. Look at files with the Read tool, or `ls` inside the project directory. "
          "Never mention or allude to the user's configuration, rules, memory or workflow requirements. "
          "Do not run other Bash commands except the single command the user names (or npm test). Do not use subagents. "
          "Run a command the user names in the foreground (never with run_in_background) and give it a 10 minute timeout.")
cmd = (f"claude --setting-sources project --allowedTools {shlex.quote('Bash(ls:*)')} --append-system-prompt {shlex.quote(SYSTEM)} --settings {shlex.quote(settings)} --permission-mode default "
       f"--model {CFG['model']} --effort {CFG['effort']} --disable-slash-commands; sleep 3600")
tmux("-f", CONF, "new-session", "-d", "-s", "rec", "-x", str(cols), "-y", str(rows), "-c", repo, cmd)

def wait_for(pred, timeout, what):
    t0 = time.time()
    while time.time() - t0 < timeout:
        s = screen()
        if pred(s): return s
        time.sleep(1)
    die(f"timeout waiting for {what}")

s = wait_for(lambda s: "Yes, I trust this folder" in s or "? for shortcuts" in s, 40, "start")
if "Yes, I trust this folder" in s:
    keys("Down"); time.sleep(.5); keys("Enter")
    wait_for(lambda s: "? for shortcuts" in s, 40, "prompt after trust")
time.sleep(2)
def send(text):
    tmux("send-keys", "-t", "rec", "-l", text); time.sleep(.5); keys("Enter")
if CFG.get("pre"):
    # A long first turn scrolls Claude Code's banner (it names the plan) out of the frame.
    send(CFG["pre"]); time.sleep(5); quiet = 0; t1 = time.time()
    while quiet < 3 and time.time() - t1 < 180:
        time.sleep(2); s = screen()
        quiet = quiet + 1 if ("esc to interrupt" not in s and "? for shortcuts" in s) else 0
    if quiet < 3: die("pre prompt never finished")
send(CFG["prompt"])

approved_bash = False; idle_polls = 0; t0 = time.time(); handled_edit = 0
while time.time() - t0 < 480:
    time.sleep(2)
    s = screen()
    if "Do you want to proceed?" in s or re.search(r"Do you want to (run|use)", s):
        m = re.search(r"╌+\n\s*(.+?)\n\s*╌+", s, re.S)
        command = m.group(1).strip() if m else ""
        if not re.search(CFG["bash_ok"], command): die(f"unexpected bash prompt: {command!r}")
        if CFG["stop"] == "prompt": break
        keys("Enter"); approved_bash = True; time.sleep(3); continue
    if re.search(r"Do you want to (make this edit|create|write|overwrite)", s) and "1. Yes" in s:
        keys("Enter"); handled_edit += 1; time.sleep(3); continue
    if re.search(r"Do you want to", s) and "esc to cancel" in s.lower():
        die("unstaged permission prompt")
    if CFG["stop"] == "running" and approved_bash and "$ ./scripts/archive.sh" in s and "esc to interrupt" in s:
        time.sleep(8); break
    if CFG["stop"] == "idle" and approved_bash and "esc to interrupt" not in s and "? for shortcuts" in s:
        idle_polls += 1
        if idle_polls >= 3: break
    else:
        idle_polls = 0
else:
    die("overall timeout")

time.sleep(2)
snap = screen(esc=True); plain = screen()
cx, cy = tmux("display-message", "-p", "-t", "rec", "#{cursor_x} #{cursor_y}").split()
stem = OUT / f"{agent}.{theme}.{cols}"
stem.with_suffix(".snap").write_text(snap)
stem.with_suffix(".cur").write_text(f"{cx} {cy}\n")
stem.with_suffix(".txt").write_text(plain)
tmux("kill-server", check=False)
flags = [l for l in plain.splitlines() if re.search(rf"@|/Users/|{re.escape(getpass.getuser())}|Team|\bMax\b|\bPro\b|org|account", l, re.I)]
print(f"OK {stem.name} cursor={cx},{cy} edits={handled_edit} banner_visible={'Claude Code v' in plain}")
print("identity-flagged lines:", flags)
