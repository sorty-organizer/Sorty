#!/bin/bash
# Only a first-attempt, fully tested main validation may supply release files.
set -euo pipefail
[[ "$CANDIDATE" =~ ^[1-9][0-9]*$ ]] || exit 1
test "$GITHUB_REF" = refs/heads/main
test -z "$REUSE_TEST_RUN"
run="repos/$GITHUB_REPOSITORY/actions/runs/$CANDIDATE"
gh api "$run" | jq -e '
    .path == ".github/workflows/release.yml" and
    .event == "workflow_dispatch" and .head_branch == "main" and
    .head_repository.full_name == env.GITHUB_REPOSITORY and
    .head_sha == env.GITHUB_SHA and .run_attempt == 1 and .conclusion == "success"
' >/dev/null
gh api "$run/jobs" | jq -e '
    [.jobs[] | select(.conclusion == "success") | .name] as $passed |
    ((["unit-tests","build-and-package"] - $passed) == []) or
    ((["prepare-release","unit-tests","build-universal","release","sentry-symbols"] - $passed) == [])
' >/dev/null
# Check availability before creating a tag, including downstream symbols.
gh api "$run/artifacts" | jq -e '
    [.artifacts[] | select(.expired == false) | .name] as $available |
    (["release-universal","release-symbols","release-dmg","release-candidate"] - $available) == []
' >/dev/null
