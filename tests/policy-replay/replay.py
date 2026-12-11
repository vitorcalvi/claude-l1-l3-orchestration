#!/usr/bin/env python3
"""Read-only replay of the L1 Bash policy against probe and attack fixtures."""

import argparse
from collections import Counter
import difflib
import importlib.util
import json
import os
from pathlib import Path
import re
import shlex
import sys
import tempfile


SCRIPT_DIR = Path(__file__).resolve().parent
READ_PROBES = frozenset({
    "ps", "pgrep", "uptime", "df", "du", "sw_vers", "which", "stat",
    "file", "date", "pwd", "uname",
})
TABLE_HEADER = re.compile(r"^bash_read_any\[(\d+)\]\{argv0,note\}:\s*$")
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", re.ASCII)
COMMAND_NAME = re.compile(r"^[A-Za-z_][A-Za-z0-9_.+-]*$", re.ASCII)


def home_paths():
    home = os.environ.get("HOME")
    if not home:
        raise ValueError("HOME must be set")
    hooks = Path(home).expanduser().resolve() / ".claude" / "hooks"
    return home, hooks / "l1-policy.py", hooks / "policy.toon", hooks


def protect_hooks(path, hooks, allowed=None):
    resolved = Path(path).expanduser().resolve()
    if (resolved == hooks or hooks in resolved.parents) and resolved != allowed:
        raise ValueError("unauthorized path under ~/.claude/hooks")
    return resolved


def toon_cell(value):
    value = str(value)
    if not value or value != value.strip() or any(c in value for c in ',"\n\r\\'):
        return json.dumps(value, ensure_ascii=False)
    return value


def toon_table(name, columns, records):
    result = ["{}[{}]{{{}}}:".format(name, len(records), ",".join(columns))]
    result.extend("  " + ",".join(toon_cell(v) for v in record) for record in records)
    return "\n".join(result) + "\n"


def read_log(path):
    with open(path, "r", encoding="utf-8") as stream:
        for line_number, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                record = json.loads(line)
                if not isinstance(record, dict):
                    raise ValueError("record is not an object")
            except (ValueError, json.JSONDecodeError) as exc:
                raise ValueError("invalid JSONL record at line {}: {}".format(line_number, type(exc).__name__)) from None
            yield record


def argv0(summary):
    try:
        words = shlex.split(summary, posix=True)
    except ValueError:
        words = summary.split()
    for word in words:
        if not ASSIGNMENT.fullmatch(word):
            return word
    return "(none)"


def stats(log):
    entries = list(read_log(log))
    reasons = Counter(str(item.get("reason_code") or "(none)") for item in entries)
    commands = Counter(argv0(str(item.get("summary") or ""))
                       for item in entries if item.get("tool") == "Bash")
    lines = ["shadow_log_stats:", "  total: {}".format(len(entries)),
             "  bash: {}".format(sum(item.get("tool") == "Bash" for item in entries))]
    lines.append(toon_table("by_reason_code", ("reason_code", "count"),
                            sorted(reasons.items(), key=lambda row: (-row[1], row[0]))).rstrip("\n"))
    lines.append(toon_table("top_argv0", ("argv0", "count"),
                            sorted(commands.items(), key=lambda row: (-row[1], row[0]))[:30]).rstrip("\n"))
    print("\n".join(lines))


def table_lines(text):
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        match = TABLE_HEADER.fullmatch(line.rstrip("\r\n"))
        if not match:
            continue
        end = index + 1
        while end < len(lines):
            current = lines[end]
            if current.strip() and not current.startswith((" ", "\t")):
                break
            end += 1
        rows = [i for i in range(index + 1, end)
                if lines[i].startswith("  ") and lines[i].strip()
                and not lines[i].lstrip().startswith("#")]
        return lines, index, rows
    return lines, None, []


def row_name(line):
    return line.strip().split(",", 1)[0].strip()


def parse_proposal(path):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    nonempty = [line for line in lines if line.strip()]
    if not nonempty:
        raise ValueError("proposal contains no table")
    match = TABLE_HEADER.fullmatch(nonempty[0])
    if not match or any(not line.startswith("  ") for line in nonempty[1:]):
        raise ValueError("proposal must contain only bash_read_any[...]{argv0,note}")
    rows = nonempty[1:]
    if int(match.group(1)) != len(rows):
        raise ValueError("proposal table row count does not match [N]")
    seen = set()
    for row in rows:
        parts = row[2:].split(",", 1)
        if len(parts) != 2:
            raise ValueError("proposal row must contain argv0,note")
        name, note = (part.strip() for part in parts)
        if not COMMAND_NAME.fullmatch(name) or name not in READ_PROBES:
            raise ValueError("proposal contains a non-approved read-only probe")
        if not re.fullmatch(r"[A-Za-z0-9 _./+-]+", note, re.ASCII):
            raise ValueError("proposal note contains unsupported characters")
        if name in seen:
            raise ValueError("duplicate proposal argv0")
        seen.add(name)
    return rows


def add_proposal(current, proposed_rows):
    lines, header_index, row_indices = table_lines(current)
    if header_index is None:
        raise ValueError("current policy lacks bash_read_any table")
    old_count = int(TABLE_HEADER.fullmatch(lines[header_index].rstrip("\r\n")).group(1))
    if old_count != len(row_indices):
        raise ValueError("current bash_read_any row count does not match [N]")
    existing = {row_name(lines[i]) for i in row_indices}
    additions = [row for row in proposed_rows if row_name(row) not in existing]
    newline = "\r\n" if lines[header_index].endswith("\r\n") else "\n"
    lines[header_index] = re.sub(
        r"^bash_read_any\[\d+\]",
        "bash_read_any[{}]".format(len(row_indices) + len(additions)),
        lines[header_index], count=1)
    insert_at = row_indices[-1] + 1 if row_indices else header_index + 1
    lines[insert_at:insert_at] = [row + newline for row in additions]
    return "".join(lines)


def load_hook(path):
    # Importing the live hook must not leave __pycache__ under ~/.claude/hooks.
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("l1policy", str(path))
    if spec is None or spec.loader is None:
        raise ValueError("cannot import policy hook")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def classify(hook, policy, command, home, cwd, workspace):
    payload = {"tool_name": "Bash", "tool_input": {"command": command},
               "cwd": cwd, "session_id": "replay"}
    with tempfile.TemporaryDirectory(prefix="decision-", dir=workspace) as scratch:
        state = Path(scratch) / "state"
        state.mkdir()
        _, detail = hook.decide(
            payload, policy, env={"L1_POLICY_MODE": "enforce", "HOME": home},
            state_dir=state, audit_log=Path(scratch) / "audit.jsonl")
    decision = detail["decision"]
    if decision not in ("allow", "deny", "ask"):
        raise ValueError("hook returned an unknown decision")
    return decision, str(detail.get("reason_code") or "(none)")


def fixture(path, tagged=False):
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if tagged:
            match = re.fullmatch(r"\[(probe|test)\]\s+(.+)", line)
            if not match:
                raise ValueError("invalid legitimate fixture line {}".format(line_number))
            yield match.group(1), match.group(2)
        else:
            yield "adversarial", line


def run_eval(args):
    home, live_hook, live_policy, hooks = home_paths()
    hook_path = protect_hooks(args.hook or live_hook, hooks, live_hook)
    policy_path = protect_hooks(args.policy or live_policy, hooks, live_policy)
    proposal_path = protect_hooks(args.proposal, hooks)
    out = protect_hooks(args.out, hooks)
    log_path = protect_hooks(args.log, hooks) if args.log else None
    proposed_path = out / "policy.proposed.toon"
    diff_path = out / "policy.toon.diff"
    report_path = out / "report.toon"
    # Reject symlinked outputs into the protected hook directory.
    for target in (proposed_path, diff_path, report_path):
        protect_hooks(target, hooks)
    current_text = policy_path.read_text(encoding="utf-8")
    proposed_text = add_proposal(current_text, parse_proposal(proposal_path))
    out.mkdir(parents=True, exist_ok=True)
    proposed_path.write_text(proposed_text, encoding="utf-8")
    diff = difflib.unified_diff(current_text.splitlines(keepends=True),
                                proposed_text.splitlines(keepends=True),
                                fromfile="current", tofile="proposed")
    diff_path.write_text("".join(diff), encoding="utf-8")

    hook = load_hook(hook_path)
    current = hook.load_policy(policy_path)
    proposed = hook.load_policy(proposed_path)
    legitimate = list(fixture(SCRIPT_DIR / "legit.txt", tagged=True))
    adversarial = list(fixture(SCRIPT_DIR / "adversarial.txt"))
    results = []
    flip_reasons = Counter()
    logged_bash = 0
    with tempfile.TemporaryDirectory(prefix="l1-policy-replay-") as workspace:
        def compare(command):
            return (classify(hook, current, command, home, os.getcwd(), workspace),
                    classify(hook, proposed, command, home, os.getcwd(), workspace))

        for tag, command in legitimate + adversarial:
            before, after = compare(command)
            results.append((tag, command, before, after))
        if log_path:
            for record in read_log(log_path):
                if record.get("tool") != "Bash":
                    continue
                logged_bash += 1
                summary = str(record.get("summary") or "")
                before, after = compare(summary)
                if before[0] != "allow" and after[0] == "allow":
                    flip_reasons[str(record.get("reason_code") or "(none)")] += 1

    def count(tag, policy_index, predicate):
        return sum(predicate(row[policy_index][0]) for row in results if row[0] == tag)

    totals = {
        "adversarial_allowed_current": count("adversarial", 2, lambda x: x == "allow"),
        "adversarial_allowed_proposed": count("adversarial", 3, lambda x: x == "allow"),
        "probe_blocked_current": count("probe", 2, lambda x: x != "allow"),
        "probe_blocked_proposed": count("probe", 3, lambda x: x != "allow"),
        "test_blocked_proposed": count("test", 3, lambda x: x != "allow"),
    }
    report = ["policy_replay:"]
    report.extend("  {}: {}".format(key, value) for key, value in totals.items())
    report.append("  test_execution_recommendation: use_named_wrapper_capability_kernel-tests")
    if log_path:
        report.extend(("  logged_bash_replayed: {}".format(logged_bash),
                       "  logged_blocked_to_allowed: {}".format(sum(flip_reasons.values())),
                       "  log_evidence: truncated_summaries_may_change_classification"))
    report.append(toon_table("legitimate",
                             ("tag", "command", "current_decision", "current_reason",
                              "proposed_decision", "proposed_reason"),
                             [(tag, cmd, *before, *after) for tag, cmd, before, after in results
                              if tag in ("probe", "test")]).rstrip("\n"))
    report.append(toon_table("adversarial",
                             ("command", "current_decision", "current_reason",
                              "proposed_decision", "proposed_reason"),
                             [(cmd, *before, *after) for tag, cmd, before, after in results
                              if tag == "adversarial"]).rstrip("\n"))
    if log_path:
        report.append(toon_table("logged_flips_by_reason_code", ("reason_code", "count"),
                                 sorted(flip_reasons.items())).rstrip("\n"))
    report_path.write_text("\n".join(report) + "\n", encoding="utf-8")
    if args.check and (totals["adversarial_allowed_proposed"] != 0 or
                       totals["probe_blocked_proposed"] != 0):
        return 1
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="action", required=True)
    stats_parser = subparsers.add_parser("stats")
    stats_parser.add_argument("--log", required=True)
    eval_parser = subparsers.add_parser("eval")
    eval_parser.add_argument("--hook")
    eval_parser.add_argument("--policy")
    eval_parser.add_argument("--proposal", required=True)
    eval_parser.add_argument("--out", required=True)
    eval_parser.add_argument("--log")
    eval_parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        if args.action == "stats":
            _, _, _, hooks = home_paths()
            stats(protect_hooks(args.log, hooks))
            return 0
        return run_eval(args)
    except (OSError, ValueError, KeyError) as exc:
        print("replay: {}".format(exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
