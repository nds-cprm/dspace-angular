#!/usr/bin/env bash
# Teste de fumaça da imagem do frontend (Dockerfile.dist).
#
# Roda a interface como no OpenShift (UID arbitrário com grupo 0) em três
# cenários e confere que os processos do pm2 sobem sem erro de permissão e que
# o arquivo estático favicon.ico responde 200:
#   1. UID arbitrário, sem volumes: o SSR grava assets/config.json na imagem
#      (falha com EACCES na imagem oficial, que só dá permissão ao usuário node);
#   2. UID arbitrário com filesystem somente leitura: tmpfs em /tmp (PM2_HOME)
#      e assets/ num volume preenchido a partir da imagem, como no exemplo do
#      chart dspace (init container copy-assets);
#   3. usuário padrão da imagem (1000:0), sem --user.
# Não precisa do backend: a API só é consultada nas páginas renderizadas.
#
# Uso: frontend-smoke-test.sh <imagem>
set -euo pipefail

IMAGE="${1:?informe a imagem}"
UID_ARB=1000680000
VOL="dspace-ui-smoke-assets-$$"
CONTAINERS=(smoke-ui-arb smoke-ui-ro smoke-ui-default)
ENV=(
  -e DSPACE_UI_HOST=0.0.0.0
  -e DSPACE_REST_HOST=localhost
  -e DSPACE_REST_PORT=8080
  -e DSPACE_REST_SSL=false
  -e DSPACE_REST_NAMESPACE=/server
)

cleanup() {
  docker rm -f "${CONTAINERS[@]}" >/dev/null 2>&1 || true
  docker volume rm "$VOL" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
  echo "::error::$*"
  for c in "${CONTAINERS[@]}"; do
    docker ps -a --format '{{.Names}}' | grep -qx "$c" || continue
    echo "--- logs de $c"
    docker logs --tail 60 "$c" 2>&1 || true
  done
  exit 1
}

# Espera o favicon responder 200 e confere os logs do pm2.
check() { # <container> <porta no host>
  local code=""
  for _ in $(seq 60); do
    code="$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$2/assets/images/favicon.ico" || true)"
    [ "$code" = 200 ] && break
    [ "$(docker inspect -f '{{.State.Running}}' "$1")" = true ] || fail "$1 parou"
    sleep 2
  done
  [ "$code" = 200 ] || fail "$1: favicon.ico respondeu ${code:-nada}"
  # dá tempo aos processos do pm2 que ainda estão subindo
  sleep 5
  # Logs numa variável: com pipefail, "docker logs | grep -q" falha quando o
  # grep acha a linha e fecha o pipe antes do fim (SIGPIPE no docker logs).
  local logs
  logs="$(docker logs "$1" 2>&1)"
  if grep -qE 'EACCES|EROFS|permission denied' <<<"$logs"; then
    fail "$1: erro de permissão nos logs"
  fi
  grep -q 'Listening at' <<<"$logs" || fail "$1: nenhum processo do pm2 ouvindo"
}

[ "$(docker image inspect -f '{{.Config.User}}' "$IMAGE")" = "1000:0" ] \
  || fail "o USER da imagem deveria ser 1000:0"

echo "== 1. UID arbitrário ($UID_ARB:0), sem volumes"
docker run -d --name smoke-ui-arb --user "$UID_ARB:0" -p 14001:4000 "${ENV[@]}" "$IMAGE" >/dev/null
check smoke-ui-arb 14001
[ "$(docker exec smoke-ui-arb stat -c %u /app/dist/browser/assets/config.json)" = "$UID_ARB" ] \
  || fail "o config.json deveria ter sido gravado pelo UID $UID_ARB"

echo "== 2. UID arbitrário com filesystem somente leitura"
docker volume create "$VOL" >/dev/null
# volume gravável pelo grupo 0, como um emptyDir com fsGroup
docker run --rm --user 0 -v "$VOL:/mnt/assets" --entrypoint sh "$IMAGE" -c 'chgrp 0 /mnt/assets && chmod 2775 /mnt/assets'
docker run --rm --user "$UID_ARB:0" --read-only -v "$VOL:/mnt/assets" --entrypoint cp "$IMAGE" \
  -r /app/dist/browser/assets/. /mnt/assets/
docker run -d --name smoke-ui-ro --user "$UID_ARB:0" --read-only --tmpfs /tmp \
  -v "$VOL:/app/dist/browser/assets" -p 14002:4000 "${ENV[@]}" "$IMAGE" >/dev/null
check smoke-ui-ro 14002
if docker exec smoke-ui-ro touch /app/smoke 2>/dev/null; then
  fail "o rootfs deveria ser somente leitura"
fi

echo "== 3. Usuário padrão da imagem (sem --user)"
docker run -d --name smoke-ui-default -p 14003:4000 "${ENV[@]}" "$IMAGE" >/dev/null
[ "$(docker exec smoke-ui-default id -u):$(docker exec smoke-ui-default id -g)" = "1000:0" ] \
  || fail "o usuário padrão deveria ser 1000:0"
check smoke-ui-default 14003

echo "Teste de fumaça passou."
