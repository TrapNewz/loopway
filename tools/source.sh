#!/bin/bash
# A fingerprint of everything the app is made from. It is the same before and after a merge.
set -euo pipefail
cd "$(dirname "$0")/.."
git ls-tree -r HEAD -- App Core/Package.swift Core/Sources Extension Shared Tunnel Vendor \
  OpenVPN/Package.swift OpenVPN/Sources OpenVPN/build.sh OpenVPN/mbedtls.h OpenVPN/openvpn.cpp OpenVPN/sources.txt project.yml tools/build.sh | git hash-object --stdin
