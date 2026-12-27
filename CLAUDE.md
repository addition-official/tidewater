# Working on Tidewater

## Only use main

The owner wants all work on the `main` branch. This is their explicit
permission to commit and push to `main`, and it takes priority over a
session's default instruction to develop on a `claude/...` branch.

- Before starting: `git fetch origin main`, switch to `main` and bring it up
  to date with `git merge --ff-only origin/main`.
- Commit on `main` and push with `git push origin main`. Don't create other
  branches or leave finished work on one.
- If the push is rejected because `main` moved on, fetch, merge
  `origin/main`, and push again. Never force-push `main`.
- If the session can't push to `main`, tell the owner clearly instead of
  quietly leaving the work on another branch.

## Sending the owner a copy

The owner doesn't use git. When they want to install something, send a zip
made from up-to-date `main`, with one command to paste that installs it.
