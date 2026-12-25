#!/usr/bin/env python3
"""SessionStart hook: delete local branches, and their worktrees, whose GitHub PR has merged.

A branch goes only when its tip is already part of the merged PR (no local-only commits). Its
worktree goes only when it is clean and no process is working inside it. A branch checked out in
a repo's main checkout is left alone. Runs at most once an hour, logs to prune-merged.log.
Usage: prune-merged.py [--dry-run] [--force-run]
"""
import json
import os
import subprocess
import sys
import time

REPOS_ROOT = os.path.expanduser("~/Documents/ScriptRunner/Code/Repositories")
STATE_DIR = os.path.expanduser("~/.claude/hooks")
STAMP_PATH = os.path.join(STATE_DIR, ".prune-merged-stamp")
LOG_PATH = os.path.join(STATE_DIR, "prune-merged.log")
RUN_EVERY_SECONDS = 3600
# Promotion PRs (develop into staging, dev into main) use these as heads, never prune them
PROTECTED_BRANCHES = {"develop", "dev", "main", "master", "staging", "pre-prod-test", "prod", "reporting"}

DRY_RUN = "--dry-run" in sys.argv
FORCE_RUN = "--force-run" in sys.argv


def git(repo, *args):
    result = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, timeout=60)
    return result.returncode, result.stdout.strip()


def log(message):
    line = "%s %s%s" % (time.strftime("%Y-%m-%d %H:%M:%S"), "[dry-run] " if DRY_RUN else "", message)
    print(line)
    with open(LOG_PATH, "a") as log_file:
        log_file.write(line + "\n")


def busy_directories():
    result = subprocess.run(["lsof", "-a", "-d", "cwd", "-Fn"], capture_output=True, text=True, timeout=30)
    return [line[1:] for line in result.stdout.splitlines() if line.startswith("n/")]


def unique_repos():
    seen = set()
    for name in sorted(os.listdir(REPOS_ROOT)):
        path = os.path.join(REPOS_ROOT, name)
        code, common_dir = git(path, "rev-parse", "--path-format=absolute", "--git-common-dir")
        if code != 0 or common_dir in seen:
            continue
        seen.add(common_dir)
        yield os.path.dirname(common_dir)


def worktrees_by_branch(repo):
    _, output = git(repo, "worktree", "list", "--porcelain")
    worktrees, path = {}, None
    for line in output.splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree "):]
        elif line.startswith("branch refs/heads/"):
            worktrees[line[len("branch refs/heads/"):]] = path
    return worktrees


def merged_prs(repo):
    result = subprocess.run(
        ["gh", "pr", "list", "--state", "merged", "--limit", "300", "--json", "number,headRefName,headRefOid"],
        cwd=repo, capture_output=True, text=True, timeout=60,
    )
    if result.returncode != 0:
        return {}
    return {pr["headRefName"]: pr for pr in json.loads(result.stdout)}


def prune_repo(repo, busy):
    prs = merged_prs(repo)
    if not prs:
        return
    _, branches = git(repo, "for-each-ref", "--format=%(refname:short) %(objectname)", "refs/heads")
    worktrees = worktrees_by_branch(repo)
    repo_name = os.path.basename(repo)
    _, default_ref = git(repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    protected = PROTECTED_BRANCHES | {default_ref.split("/", 1)[-1]}
    for line in branches.splitlines():
        branch, tip = line.split(" ", 1)
        pr = prs.get(branch)
        if not pr or branch in protected or branch.startswith("release/"):
            continue
        label = "%s %s (PR #%s)" % (repo_name, branch, pr["number"])
        if tip != pr["headRefOid"] and git(repo, "merge-base", "--is-ancestor", tip, pr["headRefOid"])[0] != 0:
            log("skip %s: local commits not in the merged PR" % label)
            continue
        worktree = worktrees.get(branch)
        if worktree:
            if os.path.realpath(worktree) == os.path.realpath(repo):
                log("skip %s: checked out in the main checkout" % label)
                continue
            if git(worktree, "status", "--porcelain")[1]:
                log("skip %s: worktree %s has uncommitted changes" % (label, worktree))
                continue
            if any(directory == worktree or directory.startswith(worktree + "/") for directory in busy):
                log("skip %s: a process is working in %s" % (label, worktree))
                continue
            if not DRY_RUN:
                code, _ = git(repo, "worktree", "remove", worktree)
                if code != 0:
                    log("skip %s: git refused to remove worktree %s" % (label, worktree))
                    continue
            log("removed worktree %s" % worktree)
        if not DRY_RUN:
            git(repo, "branch", "-D", branch)
        log("deleted branch %s" % label)


def main():
    if not (DRY_RUN or FORCE_RUN):
        try:
            if time.time() - os.path.getmtime(STAMP_PATH) < RUN_EVERY_SECONDS:
                return
        except OSError:
            pass
        with open(STAMP_PATH, "w"):
            pass
    busy = busy_directories()
    for repo in unique_repos():
        try:
            prune_repo(repo, busy)
        except Exception as error:
            log("error in %s: %s" % (repo, error))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        log("error: %s" % error)
