#!/usr/bin/env bash
set -euo pipefail
dir="${1:-dist/ci/images}"
for tar in "$dir"/*.tar; do
  [ -f "$tar" ] || continue
  trivy image --input "$tar" --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1
done
