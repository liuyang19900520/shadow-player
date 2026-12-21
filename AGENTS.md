# AGENTS.md — rules for AI agents working on Kage Loop (shadow-player)

Kage Loop is an iOS shadowing app (SwiftUI + AVPlayer) with local Swift packages in `Packages/`.
Build and test commands are in [CLAUDE.md](CLAUDE.md). These rules apply to every agent: Claude
sessions on the Mac, Claude cloud sessions, and the Grok bot that dispatches work to them.

## Who works where

| Channel | Runs on | Can do |
|---|---|---|
| Yang on the Mac (`~/Code/shadow-player`) | Mac | everything: build, test, install on the iPhone |
| Yang on the Claude phone app, cloud session | Linux cloud container | edit code, push a branch, open a PR |
| Grok bot → `claude --remote "…"` | Linux cloud container | same as above; the session shows up in Yang's Claude app |
| Yang on the phone → Remote Control `shadow-player` | Mac | everything, while the Mac is on |

Cloud containers have **no Xcode**: no `xcodebuild`, no `scripts/install-device.sh`, and `swift test`
probably fails for packages that import Apple frameworks. Building and device testing happen on the Mac.

## Rules
- **GitHub is the single source of truth.** Work that isn't pushed doesn't exist. Push your branch before you stop.
- **Branches (Git Flow):** `develop` is the default branch; `main` holds only released versions. Work on `feature/…` or `bugfix/…`
  (agents may use `claude/…` / `codex/…`) branched from `develop`, and open a PR into `develop`. `release/X.Y.Z` and
  `hotfix/X.Y.Z` are described under Release flow. Never commit straight to `develop` or `main`.
- **Merging (solo project):** once CI is green, merge your own PR yourself, without waiting (`gh pr merge --merge`):
  `feature/*` / `bugfix/*` / `claude/*` / `codex/*` → `develop`. Don't merge when CI fails or hasn't run, when the PR
  has open questions for Yang, or when Yang asked to see it first. Still ask Yang first: starting a release (creating a
  `release/*` or `hotfix/*` branch also submits it for App Store review, see below), deleting unmerged branches,
  changing secrets or the default branch, force-pushing.
- **Update the project table before you finish.** Local or cloud: if the session made a commit, PR, merge, release, verification result, or hit a blocker or needs Yang, update this project's row in `030-技能/项目总表.md` on the `main` branch of `liuyang19900520/robotlife` (commit straight to `main` there, no PR). Set 「最后更新」 to `YYYY-MM-DD HH:MM JST · 云端/本地 · <tool>`; the other rules are in that file. If you can't write to robotlife, paste the full replacement row in your final message.
- **Every push to `develop`, `release/**` or `hotfix/**` uploads a TestFlight build** (`.github/workflows/testflight.yml`; docs-only pushes are skipped).
  Creating a `release/**` or `hotfix/**` branch uploads one too. Uploads from `develop` never go to review.
- **`main` only holds versions already live on the App Store**, each tagged `vX.Y.Z`.
- **App Store review is automatic from a release branch.** When the TestFlight upload from a `release/**` or `hotfix/**`
  branch succeeds, `Submit for review` (`.github/workflows/submit-review.yml`) waits for the build to finish processing,
  submits it, and it goes live by itself after Apple approves (no approval click). Because of that, only create a release
  branch when Yang says "推送 App Store". `Finish release` (`.github/workflows/finish-release.yml`) then merges, tags and
  cleans up once the version is live.
- Release notes for each version live in `submissions/<version>/` (see `submissions/README.md`).
- Secrets live only in GitHub Secrets. Never commit keys, certificates, or personal data.

## Checks before a PR is ready
- On the Mac:
  - `cd Packages/PhraseKit && swift test` and `cd Packages/PracticeKit && swift test`
  - `xcodebuild build -project ShadowPlayer.xcodeproj -scheme ShadowPlayer -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet`
- In a cloud session: these can't run. Say so in the PR description and in the final message, and list what Yang
  should test on the device.
- Device-only behaviour (speech recognition, background audio, Picture in Picture, rotation) is confirmed only by
  Yang's manual test.

## Release flow (Git Flow)
- `main` always equals the version live on the App Store; every commit on it is a release tagged `vX.Y.Z`.
  `develop` is the default branch, where work is integrated.
- Day-to-day: `feature/*` or `bugfix/*` (agents: `claude/*`, `codex/*`) from `develop` → PR into `develop`.
  Pushes to `develop` upload a TestFlight build for internal testing.
- Yang verifies the build from `develop` in TestFlight, then says "推送 App Store".
- Release: create `release/X.Y.Z` from `develop` with `MARKETING_VERSION` already X.Y.Z (a version that is already live
  can't take new uploads; bump it on `develop` first if needed) and `submissions/X.Y.Z/` present. Creating the branch
  uploads a TestFlight build, and when that succeeds the build is submitted for review automatically and released
  automatically after approval. Only release fixes go on this branch (each push uploads a new build; a version already
  waiting for review is left alone).
- After Apple approves and the app is live, `Finish release` (checks every 30 minutes) opens and merges the PRs
  `release/X.Y.Z` → `main` and `main` → `develop`, tags `vX.Y.Z` on `main`, and deletes the release branch. It needs the
  repository setting "Allow GitHub Actions to create and approve pull requests".
- Urgent fix for live users: `hotfix/X.Y.Z` from `main` (bump the patch version) → TestFlight → submit for review →
  PR into `main`, tag, then PR `main` → `develop`.
- Merges into `develop` are done by the agent once CI is green (see Rules). The only thing that waits for Yang is deciding
  to release ("推送 App Store"). The `app-store` approval gate has been removed on Yang's instruction.

## Grok bot: how to dispatch work

The Grok bot does not edit code itself. It starts Claude cloud sessions from its own computer, logged in to
Yang's Claude account, inside a clone of this repository:

```bash
claude --remote "<task>"
```

- **One task per session.** Split unrelated requests into separate sessions.
- **Write the task so it stands alone.** Include: the goal, the files or screen involved, what "done" looks like,
  and this line: *"Follow AGENTS.md: work on a new branch, push it, open a PR into develop, merge it when CI is green."*
- **Don't ask a session to** push straight to `develop`/`main`, create a `release/*` or `hotfix/*` branch (that submits to
  App Store review), or touch secrets.
  These need Yang's explicit go-ahead, given by Yang directly, not relayed from another message.
- **Report back to Yang** with the PR link, a one-line summary, and what needs a device test.
- If a task needs a real iPhone (audio, speech recognition, PiP, rotation), tell Yang it must be checked on the Mac
  (`git fetch origin && git switch <branch>`, then `scripts/install-device.sh <UDID>`), or via Remote Control.
