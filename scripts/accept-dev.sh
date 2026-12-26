#!/usr/bin/env bash
# Verify live retail-dev pods match environments/dev/images.yaml and write environments/dev/accepted.json.
set -euo pipefail

GITOPS_DIR="${GITOPS_DIR:-.ci-tools/gitops-publish}"
NAMESPACE="${NAMESPACE:-retail-dev}"
OPERATOR="${OPERATOR:-$(git config user.name || whoami)}"
DEV_IMAGES="${GITOPS_DIR}/environments/dev/images.yaml"
OUT_FILE="${GITOPS_DIR}/environments/dev/accepted.json"

[[ -f "${DEV_IMAGES}" ]] || { echo "Missing ${DEV_IMAGES}" >&2; exit 1; }

# 1. Check all 5 services are Ready and running the exact digest from dev/images.yaml
for svc in ui catalog cart checkout orders; do
  expected_ref="$(jq -r ".images.${svc}.reference" "${DEV_IMAGES}")"
  pods_json="$(kubectl -n "${NAMESPACE}" get pods -l "app.kubernetes.io/instance=${svc}" -o json)"
  jq -e --arg ref "${expected_ref}" '
    (.items | map(select(.metadata.deletionTimestamp == null))) as $live |
    ($live | length) > 0 and
    ([ $live[] |
       (.status.conditions // [] | any(.type == "Ready" and .status == "True")) and
       (.spec.containers | any(.image == $ref))
     ] | all)
  ' <<<"${pods_json}" >/dev/null || { echo "Verification failed for ${svc} in ${NAMESPACE}" >&2; exit 1; }
  echo "Verified ${svc} -> ${expected_ref}"
done

# 2. HTTP smoke check against ui-active via temporary port-forward
kubectl -n "${NAMESPACE}" port-forward --address 127.0.0.1 svc/ui-active 18080:8080 >/dev/null 2>&1 &
PF_PID=$!
trap 'kill "${PF_PID}" 2>/dev/null || true' EXIT
sleep 3
for path in / /home /catalog /cart /actuator/health; do
  curl -fsS --max-time 10 "http://127.0.0.1:18080${path}" >/dev/null
done

# 3. Write acceptance proof JSON compatible with GitOps validation
jq --arg checked_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg op "${OPERATOR}" '{
  schema_version: 1,
  environment: "dev",
  source_commit: .release.source_commit,
  release_run: .release.run,
  images: (.images | with_entries(.value = .value.reference)),
  checks: { ready: true, image_identity: true, smoke: true },
  checked_at: $checked_at,
  operator: $op
}' "${DEV_IMAGES}" > "${OUT_FILE}"

echo "Wrote acceptance proof to ${OUT_FILE}"
