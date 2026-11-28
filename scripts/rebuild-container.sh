#!/usr/bin/env bash
# Rebuild container dari Dockerfile terbaru, tanpa menghapus /root.
#   bash scripts/rebuild-container.sh
# Hapus juga isi /root (di /tmp/ubuntu-root) dengan:
#   CLEAN_ROOT=1 bash scripts/rebuild-container.sh
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FORCE_REBUILD=1 exec bash "$REPO_ROOT/scripts/start-container.sh" "$@"
