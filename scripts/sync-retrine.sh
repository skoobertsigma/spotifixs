#!/usr/bin/env bash
# Run in a clean checkout after fetching Retrine's main into FETCH_HEAD.
set -euo pipefail
upstream=$(git rev-parse --verify 'FETCH_HEAD^{commit}')
if git merge-base --is-ancestor "$upstream" HEAD; then
  echo "Already up to date with Retrine at $upstream."
  exit 0
fi

# GitHub's workflow token cannot rewrite workflows. Keep the fork's automation,
# protected build packaging and documentation together, even on a clean merge.
owned=(.github/workflows README.md docs/spotifix.svg
       scripts/sync-retrine.sh scripts/test_sync_retrine.py
       scripts/protect-ipa.py scripts/archive-requirements.txt scripts/test_workflows.py)
if ! git merge --no-ff --no-commit "$upstream"; then
  git rev-parse --verify --quiet MERGE_HEAD >/dev/null || exit 1
  test -n "$(git ls-files --unmerged)" || exit 1
fi
if ! git diff --quiet "HEAD...$upstream" -- .github/workflows; then
  echo "::warning::Retrine changed its workflows. Review those changes separately on the test fork."
fi
git restore --source=HEAD --staged --worktree -- "${owned[@]}"
if test -n "$(git ls-files --unmerged)"; then
  echo "::error::Resolve the following Retrine conflicts manually. Nothing has been pushed."
  git diff --name-only --diff-filter=U
  git merge --abort
  exit 1
fi

git diff --cached --check
git commit -m "Merge Retrine ${upstream:0:12} into Spotifix [skip ci]"
echo "sha=$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"
