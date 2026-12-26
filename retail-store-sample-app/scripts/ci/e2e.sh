#!/usr/bin/env bash
# Run end-to-end Cypress and backend checks against the verified image archives (compose, search, or kind).
set -euo pipefail

MODE="${1:?Usage: e2e.sh <compose|search|kind> <images_dir>}"
IMG_DIR="${2:?Usage: e2e.sh <compose|search|kind> <images_dir>}"
RUN_NAME="retail-ci-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
REPORT_DIR="dist/ci/reports/e2e/${MODE}"
mkdir -p "${REPORT_DIR}"

# 1. Verify archive checksums and load all 5 tested image archives
(cd "${IMG_DIR}" && sha256sum -c checksums.sha256)
for svc in ui catalog cart checkout orders; do
  docker image load --input "${IMG_DIR}/${svc}.tar"
done

CI_UI_IMAGE="$(jq -r '.images.ui.local_tag' "${IMG_DIR}/metadata.json")"
CI_CATALOG_IMAGE="$(jq -r '.images.catalog.local_tag' "${IMG_DIR}/metadata.json")"
CI_CART_IMAGE="$(jq -r '.images.cart.local_tag' "${IMG_DIR}/metadata.json")"
CI_CHECKOUT_IMAGE="$(jq -r '.images.checkout.local_tag' "${IMG_DIR}/metadata.json")"
CI_ORDERS_IMAGE="$(jq -r '.images.orders.local_tag' "${IMG_DIR}/metadata.json")"
DB_PASSWORD="ci-only-password"
SEARCH_ENABLED="$([[ "${MODE}" == "search" ]] && echo true || echo false)"
export CI_UI_IMAGE CI_CATALOG_IMAGE CI_CART_IMAGE CI_CHECKOUT_IMAGE CI_ORDERS_IMAGE DB_PASSWORD SEARCH_ENABLED

wait_http() {
  local url="$1"
  for _ in $(seq 1 90); do
    if curl -fsS --max-time 5 "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "Timeout waiting for $url" >&2
  return 1
}

PF_PIDS=()
cleanup() {
  for pid in "${PF_PIDS[@]:-}"; do kill "$pid" 2>/dev/null || true; done
  if [[ "${MODE}" == "kind" ]]; then
    kind delete cluster --name "${RUN_NAME}" 2>/dev/null || true
  else
    docker compose --project-name "${RUN_NAME}" \
      -f src/app/docker-compose.yml -f src/app/compose.override.yaml -f src/app/compose.ci.yaml \
      down --volumes --remove-orphans --timeout 30 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [[ "${MODE}" == "kind" ]]; then
  KUBECONFIG="dist/ci/runtime/${RUN_NAME}.yaml"
  mkdir -p "$(dirname "${KUBECONFIG}")"
  export KUBECONFIG

  kind create cluster --name "${RUN_NAME}" --kubeconfig "${KUBECONFIG}" --image "${KIND_NODE_IMAGE}" --wait 180s
  for img in docker.io/library/mysql:8.4.11 docker.io/library/rabbitmq:4.2.0-management docker.io/library/redis:7.4.2-alpine; do
    docker pull --platform linux/amd64 "$img"
    kind load docker-image --name "${RUN_NAME}" "$img"
  done
  for svc in ui catalog cart checkout orders; do
    kind load image-archive --name "${RUN_NAME}" "${IMG_DIR}/${svc}.tar"
  done

  kubectl create namespace retail-ci
  kubectl -n retail-ci apply -f scripts/ci/fixtures/mysql.json
  kubectl -n retail-ci rollout status statefulset/mysql --timeout=600s

  install_chart() {
    local svc="$1" rel="$2" extra="$3"
    local repo tag
    repo="$(jq -r ".images.${svc}.repository" "${IMG_DIR}/metadata.json")"
    tag="$(jq -r ".images.${svc}.tag" "${IMG_DIR}/metadata.json")"
    # shellcheck disable=SC2086
    helm upgrade --install "$rel" "src/${svc}/chart" -n retail-ci --wait --timeout 600s \
      --set "fullnameOverride=${rel}" \
      --set "image.repository=${repo}" --set "image.tag=${tag}" --set "image.digest=" --set "image.pullPolicy=Never" \
      --set "resources.requests.cpu=100m" --set "resources.requests.memory=128Mi" --set "resources.limits.memory=512Mi" \
      $extra
    kubectl -n retail-ci rollout status "deployment/${rel}" --timeout=600s
  }

  install_chart catalog catalog "--set app.persistence.provider=mysql --set app.persistence.endpoint=mysql:3306 --set app.persistence.database=catalog_ci --set extraEnv[0].name=RETAIL_CATALOG_PERSISTENCE_ENDPOINT --set extraEnv[0].value=mysql:3306 --set extraEnv[1].name=RETAIL_CATALOG_PERSISTENCE_DB_NAME --set extraEnv[1].value=catalog_ci --set extraEnv[2].name=RETAIL_CATALOG_PERSISTENCE_USER --set extraEnv[2].value=catalog_user --set extraEnv[3].name=RETAIL_CATALOG_PERSISTENCE_PASSWORD --set extraEnv[3].value=ci-only-password"
  install_chart cart carts "--set app.persistence.provider=mysql --set extraEnv[0].name=RETAIL_CART_PERSISTENCE_ENDPOINT --set extraEnv[0].value=mysql:3306 --set extraEnv[1].name=RETAIL_CART_PERSISTENCE_DATABASE --set extraEnv[1].value=cart_ci --set extraEnv[2].name=RETAIL_CART_PERSISTENCE_USERNAME --set extraEnv[2].value=cart_user --set extraEnv[3].name=RETAIL_CART_PERSISTENCE_PASSWORD --set extraEnv[3].value=ci-only-password --set extraEnv[4].name=RETAIL_CART_PERSISTENCE_SSL_MODE --set extraEnv[4].value=REQUIRED"
  install_chart orders orders "--set app.persistence.provider=mysql --set app.messaging.provider=rabbitmq --set app.messaging.rabbitmq.secret.name=orders-rabbitmq --set app.messaging.rabbitmq.secret.username=rabbitmq --set app.messaging.rabbitmq.secret.password=ci-only-password --set rabbitmq.create=true --set rabbitmq.image.repository=docker.io/library/rabbitmq --set rabbitmq.image.tag=4.2.0-management --set rabbitmq.image.pullPolicy=Never --set extraEnv[0].name=RETAIL_ORDERS_PERSISTENCE_ENDPOINT --set extraEnv[0].value=mysql:3306 --set extraEnv[1].name=RETAIL_ORDERS_PERSISTENCE_NAME --set extraEnv[1].value=orders_ci --set extraEnv[2].name=RETAIL_ORDERS_PERSISTENCE_USERNAME --set extraEnv[2].value=orders_user --set extraEnv[3].name=RETAIL_ORDERS_PERSISTENCE_PASSWORD --set extraEnv[3].value=ci-only-password --set extraEnv[4].name=RETAIL_ORDERS_PERSISTENCE_SSL_MODE --set extraEnv[4].value=REQUIRED"
  install_chart checkout checkout "--set app.persistence.provider=redis --set app.endpoints.orders=http://orders:80 --set redis.create=true --set redis.image.repository=docker.io/library/redis --set redis.image.tag=7.4.2-alpine --set redis.image.pullPolicy=Never --set extraEnv[0].name=RETAIL_CHECKOUT_PERSISTENCE_REDIS_KEY_PREFIX --set extraEnv[0].value=retail:ci:"
  install_chart ui ui "--set app.endpoints.catalog=http://catalog:80 --set app.endpoints.carts=http://carts:80 --set app.endpoints.checkout=http://checkout:80 --set app.endpoints.orders=http://orders:80 --set app.chat.enabled=false --set app.search.enabled=false"

  kubectl -n retail-ci port-forward --address 127.0.0.1 service/ui 8888:80 >"${REPORT_DIR}/ui-pf.log" 2>&1 &
  PF_PIDS+=($!)
  kubectl -n retail-ci port-forward --address 127.0.0.1 service/orders 8083:80 >"${REPORT_DIR}/orders-pf.log" 2>&1 &
  PF_PIDS+=($!)
else
  # Pull versioned fixture images explicitly so --pull never guarantees app images come only from local archives
  docker compose --project-name "${RUN_NAME}" \
    -f src/app/docker-compose.yml -f src/app/compose.override.yaml -f src/app/compose.ci.yaml \
    pull mysql checkout-redis rabbitmq opensearch
  docker compose --project-name "${RUN_NAME}" \
    -f src/app/docker-compose.yml -f src/app/compose.override.yaml -f src/app/compose.ci.yaml \
    up --detach --no-build --pull never --wait --wait-timeout 360
fi

# 2. Smoke check UI and Orders health endpoints
wait_http "http://127.0.0.1:8888/actuator/health"
wait_http "http://127.0.0.1:8083/actuator/health"
if [[ "${MODE}" == "search" ]]; then
  for _ in $(seq 1 90); do
    if curl -fsS --max-time 5 "http://127.0.0.1:8081/catalog/search?keyword=shoe" | jq -e 'type == "array" and length > 0' >/dev/null 2>&1; then
      break
    fi
    sleep 2
  done
  curl -fsS --max-time 5 "http://127.0.0.1:8081/catalog/search?keyword=shoe" | jq -e 'type == "array" and length > 0' >/dev/null
fi

# 3. Run Cypress E2E suite
(
  cd src/e2e
  yarn install --immutable
  CYPRESS_BASE_URL="http://127.0.0.1:8888" \
  CYPRESS_SEARCH_ENABLED="${SEARCH_ENABLED}" \
    yarn exec cypress run --browser electron --headless \
      --reporter junit \
      --reporter-options "mochaFile=../../${REPORT_DIR}/junit-[hash].xml,toConsole=true" \
      --config "video=false,screenshotsFolder=../../${REPORT_DIR}/screenshots"
)

# 4. Verify at least one order was persisted in MySQL
order_count="$(curl -fsS http://127.0.0.1:8083/orders | jq 'length')"
[[ "${order_count}" -ge 1 ]] || { echo "Expected >=1 persisted order, got ${order_count}" >&2; exit 1; }
echo "E2E (${MODE}) passed with ${order_count} persisted order(s)."
