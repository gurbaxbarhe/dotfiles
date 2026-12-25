#!/usr/bin/env python3
"""PreToolUse hook: worktrees of repos under ~/Documents/ScriptRunner/Code/Repositories live at
<repo>/.claude/worktrees/<branch>, with any "/" in the branch name replaced by "-".

- Bash: refuses a `git worktree add` with another path.
- EnterWorktree with `name`, and Agent with `isolation: "worktree"`: refused, since the built-in
  ones name the folder <name> but the branch worktree-<name>. Create it with git, then enter it
  with EnterWorktree `path`.

Anything it cannot parse is allowed, so it never blocks a command by mistake.
"""
import json
import os
import shlex
import subprocess
import sys

REPOS_ROOT = os.path.realpath(os.path.expanduser("~/Documents/ScriptRunner/Code/Repositories"))
VALUE_OPTIONS = {"-b", "-B", "--reason", "--orphan"}
CREATE_WITH_GIT = (
    "Create it with `git worktree add --no-track -b <branch> %s/<branch, / as -> origin/<default>` "
    "and then call EnterWorktree with that `path`."
)


def main_checkout(directory):
    result = subprocess.run(
        ["git", "-C", directory, "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True, text=True, timeout=10,
    )
    if result.returncode != 0:
        return None
    root = os.path.realpath(os.path.dirname(result.stdout.strip()))
    return root if root.startswith(REPOS_ROOT + os.sep) else None


def is_local_branch(directory, name):
    result = subprocess.run(
        ["git", "-C", directory, "show-ref", "--verify", "--quiet", "refs/heads/" + name], timeout=10,
    )
    return result.returncode == 0


def worktree_targets(command, cwd):
    tokens = shlex.split(command, posix=True)
    for index, token in enumerate(tokens):
        if token != "git":
            continue
        directory, position = cwd, index + 1
        while position < len(tokens) and tokens[position] == "-C":
            directory = os.path.join(directory, os.path.expanduser(tokens[position + 1]))
            position += 2
        if tokens[position:position + 2] != ["worktree", "add"]:
            continue
        position += 2
        new_branch, positionals = None, []
        while position < len(tokens) and tokens[position] not in {"&&", "||", ";", "|"}:
            argument = tokens[position]
            if argument in {"-b", "-B"} and position + 1 < len(tokens):
                new_branch = tokens[position + 1]
                position += 2
            elif argument in VALUE_OPTIONS:
                position += 2
            elif argument.startswith("-"):
                position += 1
            else:
                positionals.append(argument)
                position += 1
        if positionals:
            target = os.path.normpath(os.path.join(directory, os.path.expanduser(positionals[0])))
            existing_branch = positionals[1] if len(positionals) > 1 and is_local_branch(directory, positionals[1]) else None
            yield directory, target, new_branch or existing_branch


def bash_denial(command, cwd):
    if "worktree" not in command:
        return None
    for directory, target, branch in worktree_targets(command, cwd):
        root = main_checkout(directory)
        if not root:
            continue
        parent = os.path.join(root, ".claude", "worktrees")
        expected = os.path.join(parent, branch.replace("/", "-")) if branch else None
        if os.path.realpath(os.path.dirname(target)) != parent or (expected and os.path.realpath(target) != expected):
            suggestion = expected or os.path.join(parent, os.path.basename(target))
            return "Worktrees live at %s/<branch name>, with any / in the branch as -. Use %s instead of %s." % (
                parent, suggestion, target,
            )
    return None


def built_in_denial(tool_name, tool_input, cwd):
    if tool_name == "EnterWorktree" and not tool_input.get("name"):
        return None
    if tool_name in {"Agent", "Task"} and tool_input.get("isolation") != "worktree":
        return None
    root = main_checkout(cwd)
    if not root:
        return None
    parent = os.path.join(root, ".claude", "worktrees")
    if tool_name == "EnterWorktree":
        return "Built-in worktrees get a worktree-<name> branch that never matches the folder. " + CREATE_WITH_GIT % parent
    return (
        "Subagent worktrees get an agent-<id> folder, not the branch name. Drop `isolation`, create the "
        "worktree with `git worktree add --no-track -b <branch> %s/<branch, / as -> origin/<default>`, and tell "
        "the subagent to call EnterWorktree with that `path` before doing anything else." % parent
    )


def main():
    payload = json.load(sys.stdin)
    tool_name = payload.get("tool_name", "")
    tool_input = payload.get("tool_input") or {}
    cwd = payload.get("cwd") or os.getcwd()
    if tool_name == "Bash":
        reason = bash_denial(tool_input.get("command", ""), cwd)
    else:
        reason = built_in_denial(tool_name, tool_input, cwd)
    if reason:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }}))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
