#!/bin/bash
# ci_save.sh <folder> <branch>: replaces a branch with one commit holding this folder (pictures and videos made on GitHub).
set -euo pipefail
cd "$1"
rm -rf .git
git init -q -b "$2"
git add -A
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" commit -qm "Made from ${GITHUB_SHA::7}"
git push -qf "https://x-access-token:${TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "$2"
# made by the clips job
