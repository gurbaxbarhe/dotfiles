#!/usr/bin/env python3
"""UserPromptSubmit hook: title the session like a PR title, "#<PR> - [TYPE] Title Cased Description".

The PR comes from a single PR named in the prompt (a pull URL or "PR #n"), else the PR whose head
is the current branch. With no PR yet, a `<issue#>-<type>-<kebab-title>` branch gives the title
without the "#<PR> - " prefix, and so does a single issue the user names (an issue URL, "issue #n"
or `/composer:build n`). Other sessions keep Claude Code's own title, and a name set by hand
(`/rename`, `--name`) is left alone. Never blocks.
"""
import json
import os
import re
import subprocess
import sys
import time

CACHE_DIR = os.path.expanduser("~/.claude/hooks/.session-title-cache")
PR_RECHECK_SECONDS = 300
DEPLOY_BRANCHES = {"develop", "main", "master", "staging", "pre-prod-test", "prod", "reporting"}
SMALL_WORDS = {
    "a", "an", "the", "and", "but", "or", "nor", "for", "so", "yet", "as", "at", "by", "in",
    "of", "on", "to", "up", "via", "vs", "per", "from", "into", "onto", "with", "over", "off",
}
# Kebab branch names lose casing, so known acronyms are restored by name
ACRONYMS = {
    "pr": "PR", "prs": "PRs", "fe": "FE", "be": "BE", "api": "API", "apis": "APIs", "sql": "SQL",
    "url": "URL", "urls": "URLs", "ci": "CI", "id": "ID", "ids": "IDs", "ui": "UI", "gcp": "GCP",
    "sms": "SMS", "ocr": "OCR", "cors": "CORS", "jwt": "JWT", "hmac": "HMAC", "db": "DB",
    "asap": "ASAP", "phi": "PHI", "pii": "PII", "csv": "CSV", "pdf": "PDF", "gh": "GH",
    "rx": "Rx", "sr": "SR", "eta": "ETA", "otp": "OTP", "qa": "QA",
}
BRANCH_PATTERN = re.compile(r"^(?:\d+-)?(bug|task|feature|chore|hotfix|release)-(.+)$")
TAG_PATTERN = re.compile(r"^\s*\[([A-Za-z]+)\]\s*")
PULL_URL = re.compile(r"github\.com/([\w.-]+/[\w.-]+)/pull/(\d+)")
PR_MENTION = re.compile(r"\bPRs?\s*#?(\d+)\b", re.IGNORECASE)
ISSUE_URL = re.compile(r"github\.com/([\w.-]+/[\w.-]+)/issues/(\d+)")
ISSUE_MENTION = re.compile(r"(?:\bissue\s*#|/composer:(?:build|loop)\s+#?)(\d+)\b", re.IGNORECASE)
# A background agent's report arrives as a prompt too, and often names issues it only touched on
AGENT_REPORT = "<task-notification>"


def run(args, cwd):
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=6)
    return result.stdout.strip() if result.returncode == 0 else ""


def only_reference(prompt, url_pattern, mention_pattern):
    urls = {(repo, int(number)) for repo, number in url_pattern.findall(prompt)}
    mentions = {(None, int(number)) for number in mention_pattern.findall(prompt)}
    numbers = {number for _, number in urls | mentions}
    if len(numbers) != 1:
        return None
    number = numbers.pop()
    repo = next((repo for repo, url_number in urls if url_number == number), None)
    return repo, number


def fetch(kind, cwd, repo=None, number=None):
    args = ["gh", kind, "view", "--json", "number,title"]
    if number is not None:
        args[3:3] = [str(number)]
    if repo:
        args += ["-R", repo]
    output = run(args, cwd)
    return json.loads(output) if output else None


def cap(word):
    return word[:1].upper() + word[1:]


def title_case(text):
    words = text.split()
    titled = []
    for index, word in enumerate(words):
        starts_clause = index == 0 or titled[-1][-1:] in ":-"
        is_last = index == len(words) - 1
        if word.lower() in ACRONYMS:
            titled.append(ACRONYMS[word.lower()])
        # Leave identifiers and code (maybeIsEditableOrder, `x`, #12, v2, FE) as written
        elif re.search(r"[A-Z0-9_`#./]", word[1:]) or not word[:1].isalpha():
            titled.append(word)
        elif word.lower() in SMALL_WORDS and not starts_clause and not is_last:
            titled.append(word.lower())
        else:
            titled.append("-".join(cap(part) for part in word.split("-")))
    return " ".join(titled)


def format_title(tag, description):
    tagged = "[%s] %s" % (tag.upper(), title_case(description)) if tag else title_case(description)
    return tagged.strip()


def github_title(title, fallback_tag=None):
    match = TAG_PATTERN.match(title)
    tag = match.group(1) if match else fallback_tag
    return format_title(tag, title[match.end():] if match else title)


def load_cache(path):
    try:
        with open(path) as cache_file:
            return json.load(cache_file)
    except (OSError, ValueError):
        return {}


def main():
    payload = json.load(sys.stdin)
    session_id = payload.get("session_id") or "unknown"
    cwd = payload.get("cwd") or os.getcwd()
    prompt = payload.get("prompt") or ""

    os.makedirs(CACHE_DIR, exist_ok=True)
    cache_path = os.path.join(CACHE_DIR, re.sub(r"[^\w-]", "_", session_id) + ".json")
    cache = load_cache(cache_path)
    now = time.time()

    # A custom title the hook did not write was set by hand, so it stays
    custom_title = payload.get("session_title")
    if custom_title and custom_title != cache.get("title"):
        return

    mentioned = only_reference(prompt, PULL_URL, PR_MENTION)
    branch = "" if mentioned else run(["git", "branch", "--show-current"], cwd)
    branch_match = BRANCH_PATTERN.match(branch) if branch not in DEPLOY_BRANCHES else None
    typed_by_user = not prompt.lstrip().startswith(AGENT_REPORT)
    issue = only_reference(prompt, ISSUE_URL, ISSUE_MENTION) if typed_by_user else None
    if mentioned:
        key = "mention:%s#%s" % mentioned
    elif branch_match:
        key = "branch:%s:%s" % (run(["git", "rev-parse", "--show-toplevel"], cwd), branch)
    elif issue:
        key = "issue:%s#%s" % issue
    else:
        return

    # A branch with no PR yet is re-checked every few minutes so a newly opened PR takes over
    if cache.get("key") == key and (cache.get("hasPr") or now - cache.get("checkedAt", 0) < PR_RECHECK_SECONDS):
        return

    branch_tag = branch_match.group(1) if branch_match else None
    pr = None
    # A lookup that finds nothing keeps the last title, or it would look like one set by hand
    title = cache.get("title")
    if mentioned or branch_match:
        pr = fetch("pr", cwd, *(mentioned or ()))
        if pr:
            title = "#%s - %s" % (pr["number"], github_title(pr["title"], branch_tag))
        elif branch_match:
            title = format_title(branch_tag, branch_match.group(2).replace("-", " "))
    else:
        found = fetch("issue", cwd, *issue)
        if found:
            title = github_title(found["title"])

    with open(cache_path, "w") as cache_file:
        json.dump({"key": key, "hasPr": bool(pr), "checkedAt": now, "title": title}, cache_file)
    if title and title != cache.get("title"):
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "sessionTitle": title}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
