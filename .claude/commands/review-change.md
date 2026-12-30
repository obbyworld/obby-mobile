---
description: Review the staged change before a commit. Runs the checks, sends the diff to independent reviewers, fixes what they prove, and records the approval the commit hook asks for.
argument-hint: "[empty for the working tree | a commit range]"
---

# Review a change

Scope: `$ARGUMENTS`. Empty means everything in the working tree. A commit range reviews history and records no
approval.

## 1. Check

1. `git status --short`. Stage every file that belongs to the change with `git add`, and remove strays.
2. `make fix`, then `make check`. Fix failures at the cause. Never relax a rule, a threshold or a test.
3. Stage the result and save `git diff --cached` to a temporary file outside the repo.

## 2. Send it to independent reviewers

Start the reviewers below in parallel, each as a fresh agent. Give each one the path to the saved diff, the repo
path, `AGENTS.md`, and only its own section. Tell none of them what you think of the change, and never ask them
to skip something.

| Reviewer | When |
|---|---|
| Standards | always |
| Bugs | always |
| Architecture and reuse | always |
| Trust | the diff touches networking, links, media, webviews, files, storage, credentials, encryption, deep links, platform code or dependencies |
| Touch and rendering | the diff touches widgets, gestures, scrolling, animation or theme |

Every finding needs `path:line`, a quoted snippet, a concrete trigger and a fix. Reviewers drop anything they are
less than 80 percent sure of, anything the analyzer already reports, and anything the diff did not cause.

### Standards

- A comment survives only when it tells a cold reader why, in one plain sentence. Reject narration and history.
- Names say what a thing is. No `data2`, `tmp`, `helper`, `manager` without a subject.
- No `dynamic` past a parsing boundary, no untyped maps as records. Sealed classes with exhaustive `switch`.
- No bare `catch`. Name the exceptions the call can throw, and show the failure to the user or let it propagate.
- No dead code, stubs, TODOs, commented-out code or options nobody uses.
- Every string a user reads is localised, short, and names an action where it is a control.
- No personal names, local paths, tool names or references a reader of this repo cannot open.

### Bugs

- Wrong conditions, missing states, nulls, a legitimate `0` or empty string treated as absent.
- IRC reality: nicks and channels compared without the server's casemapping, a channel assumed to start with `#`,
  a field that has not arrived treated as empty, a command sent without its capability, unpaced bursts.
- Two servers, two sessions of one account, a reconnect in the middle, a server that refuses.
- Async: context used after an await, work outliving its owner, races between a reply and a newer request.
- Leaks: controllers, focus nodes, subscriptions, native handles, isolates, players, peer connections.
- Tests that would still pass if the behaviour were undone, or that only assert their own fake.

### Architecture and reuse

- Search the repo before accepting any new helper, widget or type. Point to the one that exists.
- Layer rules in `AGENTS.md` hold. Protocol and client state belong to the engine, never to the app.
- One owner per piece of state. Flag a second copy that has to be kept in step.
- Reject an abstraction with one user, a parameter nobody passes, and a package for what Flutter already does.
- Reject files in the diff that the change does not need.

### Trust

- No request can leave the device because of content someone else wrote. Follow every URL in the diff to the
  request and name the gate it passes. Include redirects, caches, players, webviews, notifications and isolates.
- External links open only after the confirmation that shows the real destination.
- Credentials reach only the IRC server and secure storage. None in logs, errors, URLs or backups.
- Text from the network cannot add a line, a tag, markup or a file path, and has a size limit.
- An encrypted conversation cannot send plaintext without the user's decision.
- New permissions, exported components and dependencies are needed, minimal and licence compatible.

### Touch and rendering

- Work per frame: decoding, parsing, sorting, layout of unbounded children, rebuilds wider than the change.
- Content being read never moves when history, images, the keyboard or a sheet arrives.
- Gestures: conflicts with system back, scrolling, long press and text selection. Drags reverse and settle.
- Targets of at least 48 dp, with a semantic label, usable at 200 percent text and with reduced motion.
- Small phone, landscape, foldable and tablet widths, with safe areas and the keyboard open.
- Colours, type and spacing come from the theme. An existing Flutter widget is preferred over a new one.

## 3. Resolve

1. Verify each finding in the code. Drop the ones that do not hold and say why.
2. Fix the rest, including the same mistake elsewhere in the change. Add a test for each bug.
3. If the fixes changed behaviour, send the new diff to the reviewers whose area it touches.
4. Run `make check` again and stage everything.

## 4. Record

When nothing critical or important is open, run `tool/review-gate.sh approve`. It stores the hash of the staged
tree, and any later edit cancels it. Then report in a few lines: what was found, what was fixed, what was dropped
and why, and what nobody could verify.
