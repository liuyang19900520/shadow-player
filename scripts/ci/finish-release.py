#!/usr/bin/env python3
"""Finish a release once Apple has approved it and it is live.

For every release/X.Y.Z or hotfix/X.Y.Z branch whose version is READY_FOR_SALE in
App Store Connect:
  1. merge the branch into main (pull request)
  2. tag main vX.Y.Z
  3. merge main back into develop (pull request)
  4. delete the branch

Every step checks whether it is already done, so a run that stopped halfway
simply carries on the next time. With DRY_RUN=true nothing is changed.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, GH_TOKEN, DRY_RUN (default true),
     REPO (owner/name).
"""
import os
import subprocess
import sys
import time
from pathlib import Path

import jwt
import requests

APP_ID = "6806611473"  # App Store Apple ID of Kage Loop
API = "https://api.appstoreconnect.apple.com/v1"
DRY_RUN = os.environ.get("DRY_RUN", "true").strip().lower() == "true"
REPO = os.environ["REPO"]
CHECK_TIMEOUT = 25 * 60


def sh(*args, check=True):
    r = subprocess.run(args, capture_output=True, text=True)
    if check and r.returncode != 0:
        print(f"::error::{' '.join(args)}\n{r.stdout}\n{r.stderr}")
        sys.exit(1)
    return r.stdout.strip(), r.returncode


def asc_state(version):
    key = Path(os.environ["ASC_KEY_PATH"]).read_text()
    now = int(time.time())
    token = jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1200,
         "aud": "appstoreconnect-v1"},
        key, algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    r = requests.get(f"{API}/apps/{APP_ID}/appStoreVersions",
                     headers={"Authorization": f"Bearer {token}"},
                     params={"filter[versionString]": version, "filter[platform]": "IOS"})
    r.raise_for_status()
    data = r.json()["data"]
    return data[0]["attributes"].get("appStoreState") if data else None


def is_ancestor(a, b):
    return sh("git", "merge-base", "--is-ancestor", a, b, check=False)[1] == 0


def act(message, *cmd):
    if DRY_RUN:
        print(f"[dry run] would: {message}")
        return ""
    print(f"==> {message}")
    return sh(*cmd)[0]


def open_pr(base, head, title, body):
    found, _ = sh("gh", "pr", "list", "--repo", REPO, "--base", base, "--head", head,
                  "--state", "open", "--json", "number", "--jq", ".[0].number")
    if found:
        return found
    return act(f"open PR {head} -> {base}", "gh", "pr", "create", "--repo", REPO,
               "--base", base, "--head", head, "--title", title, "--body", body
               ).rsplit("/", 1)[-1]


def dispatched_builds(sha):
    """Ids of the hand-started Build runs for a commit, newest first."""
    out, _ = sh("gh", "run", "list", "--repo", REPO, "--workflow", "build.yml",
                "--event", "workflow_dispatch", "--commit", sha,
                "--json", "databaseId", "--jq", ".[].databaseId")
    return out.split()


def build_main():
    """Run Build on main and report the result as the `build` commit status.

    A merge made with the workflow token starts no workflows, and a run started
    with workflow_dispatch does not count towards a pull request's required
    check. A commit status on the same commit does.
    """
    sha, _ = sh("git", "rev-parse", "origin/main")
    before = set(dispatched_builds(sha))
    act("run Build on main", "gh", "workflow", "run", "build.yml", "--repo", REPO, "--ref", "main")
    deadline = time.time() + CHECK_TIMEOUT
    while time.time() < deadline:
        time.sleep(30)
        new = [r for r in dispatched_builds(sha) if r not in before]
        if not new:
            continue
        out, _ = sh("gh", "run", "view", new[0], "--repo", REPO, "--json", "status,conclusion,url",
                    "--jq", '[.status, .conclusion, .url] | join(" ")')
        print(f"    build: {out}")
        status, conclusion, url = (out.split(" ") + ["", ""])[:3]
        if status != "completed":
            continue
        if conclusion != "success":
            print(f"::error::Build on main ended with '{conclusion}': {url}")
            sys.exit(1)
        act("report the build status", "gh", "api", f"repos/{REPO}/statuses/{sha}",
            "-f", "state=success", "-f", "context=build", "-f", f"target_url={url}",
            "-f", "description=Build passed on this commit")
        return
    print(f"::error::Timed out waiting for Build on main ({sha}).")
    sys.exit(1)


def main():
    sh("git", "fetch", "--prune", "--tags", "origin")
    heads, _ = sh("git", "for-each-ref", "--format=%(refname:short)",
                  "refs/remotes/origin/release", "refs/remotes/origin/hotfix")
    branches = [b.removeprefix("origin/") for b in heads.splitlines() if b]
    if not branches:
        print("==> No release or hotfix branches; nothing to finish.")
        return

    for branch in branches:
        version = branch.split("/", 1)[1]
        parts = version.split(".")
        tag = "v" + ".".join((parts + ["0", "0"])[:3])
        state = asc_state(version)
        print(f"==> {branch}: version {version} is {state}")
        if state != "READY_FOR_SALE":
            continue

        remote = f"origin/{branch}"
        # 1. release -> main
        if not is_ancestor(remote, "origin/main"):
            pr = open_pr("main", branch, f"Release {version}",
                         f"Kage Loop {version} is live on the App Store. Brings the release into `main`.")
            if not DRY_RUN:
                act(f"merge PR {pr} into main", "gh", "pr", "merge", pr, "--repo", REPO, "--merge")
                sh("git", "fetch", "--prune", "--tags", "origin")
        # 2. tag
        if sh("git", "tag", "-l", tag)[0] == "":
            act(f"tag origin/main as {tag}", "git", "tag", "-a", tag, "origin/main",
                "-m", f"Kage Loop {version}")
            act(f"push {tag}", "git", "push", "origin", tag)
        # 3. main -> develop
        if not is_ancestor("origin/main", "origin/develop"):
            pr = open_pr("develop", "main", f"Bring release {version} back into develop",
                         f"Merges `main` (release {version}) back into `develop`.")
            if not DRY_RUN:
                build_main()
                act(f"merge PR {pr} into develop", "gh", "pr", "merge", pr, "--repo", REPO, "--merge")
        # 4. clean up
        act(f"delete {branch}", "git", "push", "origin", "--delete", branch)
        print(f"==> {version} finished.")


if __name__ == "__main__":
    main()
