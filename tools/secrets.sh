#!/bin/bash
# Looks for secrets in every version of every file: tools/secrets.sh
# gitleaks for the usual kinds, and our own look for WireGuard keys and private files.
set -euo pipefail
cd "$(dirname "$0")/.."
version=8.30.1
sum=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb

if ! command -v gitleaks > /dev/null; then
  folder=$(mktemp -d)
  curl -sSfL -o "$folder/gitleaks.tar.gz" "https://github.com/gitleaks/gitleaks/releases/download/v$version/gitleaks_${version}_linux_x64.tar.gz"
  echo "$sum  $folder/gitleaks.tar.gz" | sha256sum -c - > /dev/null
  tar -xzf "$folder/gitleaks.tar.gz" -C "$folder" gitleaks
  PATH="$folder:$PATH"
fi
gitleaks git --no-banner --redact .

names=$(git log --all --name-only --format= | sort -u | grep -iE '\.(conf|zip|p12|p8|cer|pem|key|mobileprovision|provisionprofile|ipa)$' || true)
[ -z "$names" ] || { echo "Private kinds of files in the history:"; echo "$names"; exit 1; }

# A WireGuard key is 32 bytes: 43 letters of Base64 and "=". The made-up ones in the tests are
# one letter repeated and never written out, so nothing at all may look like one.
keys=$(git log --all -p --format=%h | grep -E '^\+' | grep -oE '(^|[^A-Za-z0-9+/])[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=([^=]|$)' || true)
if [ -n "$keys" ]; then
  # go.sum has checksums of this kind.
  known=$(git log --all -p --format= -- Tunnel/go.sum | grep -oE '[A-Za-z0-9+/]{43}=' | sort -u)
  bad=$(echo "$keys" | grep -oE '[A-Za-z0-9+/]{43}=' | sort -u | grep -vxF "$known" || true)
  [ -z "$bad" ] || { echo "$(echo "$bad" | wc -l) values look like WireGuard keys."; exit 1; }
fi
echo "Nothing secret in $(git rev-list --all --count) commits."
