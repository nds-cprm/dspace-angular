#!/usr/bin/env bash
# Teste de fumaça da imagem do backend (docker/backend/Dockerfile).
#
# Sobe um PostgreSQL 16 e o Solr oficial do DSpace e roda o backend como no
# OpenShift: UID arbitrário com grupo 0 e filesystem somente leitura, com um
# tmpfs vazio (equivalente a um emptyDir) em cada caminho em que o DSpace grava.
# Confere a migração do banco, a API, o log no console, o rootfs somente
# leitura e uma importação com miniatura de PDF. Roda também com o usuário
# padrão da imagem (1000:0), sem --user.
#
# Uso: backend-smoke-test.sh <imagem>
set -euo pipefail

IMAGE="${1:?informe a imagem}"
NET="dspace-smoke-$$"
UID_ARB=1000680000
SOLR_IMAGE="docker.io/dspace/dspace-solr:dspace-8.1"
PG_IMAGE="docker.io/postgres:16"

cleanup() {
  docker rm -f smoke-db smoke-solr smoke-be smoke-be-default >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
  echo "::error::$*"
  for c in smoke-be smoke-be-default smoke-solr; do
    docker ps -a --format '{{.Names}}' | grep -qx "$c" || continue
    echo "--- logs de $c"
    docker logs --tail 80 "$c" 2>&1 || true
  done
  exit 1
}

# Espera a API responder 200 ou o container parar.
wait_api() { # <container> <porta no host>
  for _ in $(seq 90); do
    if [ "$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$2/server/api/core/sites")" = 200 ]; then
      return 0
    fi
    docker ps -q -f "name=^$1$" | grep -q . || return 1
    sleep 5
  done
  return 1
}

docker network create "$NET" >/dev/null

echo "== PostgreSQL e Solr"
docker run -d --name smoke-db --network "$NET" \
  -e POSTGRES_USER=dspace -e POSTGRES_DB=dspace -e POSTGRES_PASSWORD=dspace \
  "$PG_IMAGE" >/dev/null
docker run -d --name smoke-solr --network "$NET" \
  --user "$UID_ARB:0" --tmpfs "/var/solr:uid=$UID_ARB,gid=0,mode=0770" \
  --entrypoint bash "$SOLR_IMAGE" -c '
    init-var-solr
    cd /var/solr/data
    for c in authority oai search statistics qaevent suggestion; do
      precreate-core "$c" "/opt/solr/server/solr/configsets/$c"
      cp -r "/opt/solr/server/solr/configsets/$c/"* "$c"
    done
    exec solr -f' >/dev/null

for _ in $(seq 30); do
  docker exec smoke-db pg_isready -h 127.0.0.1 -U dspace >/dev/null 2>&1 && break
  sleep 2
done
docker exec smoke-db psql -U dspace -c 'CREATE EXTENSION IF NOT EXISTS pgcrypto;' >/dev/null \
  || fail "PostgreSQL não ficou pronto"

ENV=(
  -e dspace__P__dir=/dspace
  -e db__P__url=jdbc:postgresql://smoke-db:5432/dspace
  -e db__P__username=dspace
  -e db__P__password=dspace
  -e solr__P__server=http://smoke-solr:8983/solr
  -e dspace__P__server__P__url=http://localhost:8080/server
  -e dspace__P__ui__P__url=http://localhost:4000
)
# Caminhos em que o DSpace grava (exemplo "Filesystem somente leitura" do chart)
TMPFS=()
for d in /tmp /dspace/assetstore /dspace/log /dspace/upload /dspace/var/oai /dspace/sitemaps \
         /dspace/exports /dspace/imports /dspace/reports /dspace/ctqueues /dspace/ctscripts \
         /dspace/handle-server; do
  TMPFS+=(--tmpfs "$d:uid=$UID_ARB,gid=0,mode=0770")
done

echo "== Migração do banco (UID $UID_ARB, grupo 0)"
docker run --rm --network "$NET" --user "$UID_ARB:0" --read-only "${TMPFS[@]}" "${ENV[@]}" \
  "$IMAGE" /dspace/bin/dspace database migrate ignored | tail -3 \
  || fail "dspace database migrate falhou"

echo "== Servidor (UID $UID_ARB, grupo 0, rootfs somente leitura)"
docker run -d --name smoke-be --network "$NET" -p 18080:8080 \
  --user "$UID_ARB:0" --read-only "${TMPFS[@]}" "${ENV[@]}" "$IMAGE" >/dev/null
wait_api smoke-be 18080 || fail "a API não respondeu 200 (UID arbitrário, rootfs somente leitura)"
# Logs numa variável: com pipefail, "docker logs | grep -q" falha quando o grep
# acha a linha e fecha o pipe antes do fim (SIGPIPE no docker logs).
be_logs="$(docker logs smoke-be 2>&1)"
grep -q 'Started ServerBootApplication' <<<"$be_logs" \
  || fail "o log da aplicação não saiu no console"
if docker exec smoke-be touch /dspace/config/smoke 2>/dev/null; then
  fail "o rootfs deveria ser somente leitura"
fi

echo "== Importação com PDF e miniatura"
docker exec smoke-be sh -c '
  set -e
  umask "${UMASK}"
  D=/dspace/bin/dspace
  $D create-administrator -e admin@smoke.local -f Smoke -l Test -p "Smoke-$$-pass" -c en >/dev/null
  cd /tmp
  printf "<import_structure><community><name>Smoke</name><collection><name>Docs</name></collection></community></import_structure>" > s.xml
  $D structure-builder -f s.xml -o out.xml -e admin@smoke.local >/dev/null
  col=$(grep -o "identifier=\"[^\"]*\"" out.xml | sed -n 2p | cut -d\" -f2)
  mkdir -p saf/i
  convert -size 600x800 xc:white -pointsize 40 -annotate +50+100 "smoke" saf/i/doc.pdf
  echo doc.pdf > saf/i/contents
  echo "<dublin_core><dcvalue element=\"title\" qualifier=\"none\">Smoke</dcvalue></dublin_core>" > saf/i/dublin_core.xml
  $D import -a -e admin@smoke.local -c "$col" -s saf -m map.txt >/dev/null
  $D filter-media -i "$(cut -d" " -f2 map.txt)" -v | grep -q "created .doc.pdf.jpg."
  find /dspace/assetstore -type d -mindepth 1 | head -1 | xargs stat -c "%a %u:%g %n"
' || fail "importação ou miniatura falhou"
# umask 0007: diretórios do assetstore graváveis pelo grupo 0 (outro UID consegue gravar)
docker exec smoke-be sh -c 'find /dspace/assetstore -mindepth 1 -type d ! -perm -g+w | grep -q .' \
  && fail "há diretórios do assetstore sem permissão de escrita para o grupo"

echo "== Usuário padrão da imagem (sem --user)"
docker run -d --name smoke-be-default --network "$NET" -p 18081:8080 "${ENV[@]}" "$IMAGE" >/dev/null
[ "$(docker exec smoke-be-default id -u):$(docker exec smoke-be-default id -g)" = "1000:0" ] \
  || fail "o usuário padrão deveria ser 1000:0"
wait_api smoke-be-default 18081 || fail "a API não respondeu 200 com o usuário padrão"

echo "Teste de fumaça passou."
