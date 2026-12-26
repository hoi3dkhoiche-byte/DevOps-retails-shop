#!/usr/bin/env bash
# Safely drain Kubernetes Ingress/ALB resources before running Terraform destroy.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-retail-lab-eks}"
AWS_REGION="${AWS_REGION:-ap-southeast-1}"
KUBECONFIG_PATH="${KUBECONFIG_PATH:-.ci-tools/ansible/kubeconfig.yaml}"

echo "==> Checking EKS cluster ${CLUSTER_NAME} in ${AWS_REGION}"
if aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER_NAME" >/dev/null 2>&1; then
  aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" --kubeconfig "$KUBECONFIG_PATH"
  export KUBECONFIG="$KUBECONFIG_PATH"

  echo "==> Stopping Argo CD auto-sync on retail-root"
  kubectl -n argocd patch app retail-root --type=merge -p '{"spec":{"syncPolicy":null}}' 2>/dev/null || true

  echo "==> Deleting retail-dev and retail-prod Ingresses so AWS LB Controller removes ALBs"
  for ns in retail-dev retail-prod; do
    kubectl -n "$ns" delete ingress --all --ignore-not-found --wait=true --timeout=180s || true
  done
else
  echo "==> EKS cluster ${CLUSTER_NAME} not found; checking for any leftover ALBs"
fi

echo "==> Verifying no k8s-retail* ALBs remain"
for _ in $(seq 1 30); do
  left="$(aws elbv2 describe-load-balancers --region "$AWS_REGION" \
    --query "LoadBalancers[?starts_with(LoadBalancerName, 'k8s-retail')].LoadBalancerArn" --output text)"
  if [[ -z "$left" ]]; then
    echo "==> All k8s-retail* ALBs removed. Safe to trigger Retail Terraform destroy-plan-and-apply."
    exit 0
  fi
  echo "Waiting for ALB deletion: $left"
  sleep 10
done

echo "ERROR: Leftover k8s-retail* ALBs still exist after timeout." >&2
exit 1
