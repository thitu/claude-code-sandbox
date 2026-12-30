#!/usr/bin/env bash
# Bump the pinned tool versions (ARG *_VERSION=...) in the Dockerfile to their latest releases.
# CLAUDE_VERSION is left alone: empty already means latest.
set -euo pipefail
cd "$(dirname "$0")"

gh_latest() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | jq -er .tag_name | sed 's/^v//'; }

latest() {
  case "$1" in
    KUBECTL_VERSION)     curl -fsSL https://dl.k8s.io/release/stable.txt | sed 's/^v//' ;;
    GH_VERSION)          gh_latest cli/cli ;;
    OSV_SCANNER_VERSION) gh_latest google/osv-scanner ;;
    PM_VERSION)          curl -fsSL https://dl.puppet-master.xyz/latest.json | jq -er .version ;;
    # The changelog can lead the download site, so only take a version whose zip is published.
    AWS_VERSION)
      v="$(curl -fsSL https://raw.githubusercontent.com/aws/aws-cli/v2/CHANGELOG.rst \
             | awk '!v && /^[0-9]+\.[0-9]+\.[0-9]+$/ {v=$0} END {print v}')"
      curl -fsSI -o /dev/null "https://awscli.amazonaws.com/awscli-exe-linux-x86_64-$v.zip" && echo "$v" ;;
  esac
}

for arg in KUBECTL_VERSION GH_VERSION OSV_SCANNER_VERSION PM_VERSION AWS_VERSION; do
  cur="$(sed -nE "s/^ARG $arg=(.*)/\1/p" Dockerfile)"
  new="$(latest "$arg")" || { echo "$arg: lookup failed, kept $cur" >&2; continue; }
  [[ "$new" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "$arg: odd version '$new', kept $cur" >&2; continue; }
  if [[ "$cur" == "$new" ]]; then
    echo "$arg: $cur (latest)"
  else
    perl -pi -e "s/^ARG $arg=.*/ARG $arg=$new/" Dockerfile
    echo "$arg: $cur -> $new"
  fi
done
