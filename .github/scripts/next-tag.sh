#!/usr/bin/env bash
# Próxima tag da sequência <prefixo>-NNN de um repositório do Docker Hub.
#
#   .github/scripts/next-tag.sh ndscprm/dspace dspace-8.1        # -> dspace-8.1-002
#   .github/scripts/next-tag.sh ndscprm/dspace-angular dspace-8.1-dist
#
# Considera só as tags exatamente no formato <prefixo>-NNN (três dígitos). Sem
# nenhuma, começa em 001. Usa a API pública do Docker Hub (sem login).
set -euo pipefail

repo="${1:?informe o repositório (ex.: ndscprm/dspace)}"
prefix="${2:?informe o prefixo da tag (ex.: dspace-8.1)}"

url="https://hub.docker.com/v2/repositories/${repo}/tags?page_size=100&name=${prefix}-"
max=0
while [ -n "$url" ] && [ "$url" != "null" ]; do
  page="$(curl -fsSL --retry 3 "$url")"
  # números das tags <prefixo>-NNN desta página
  while read -r n; do
    [ -n "$n" ] && [ "$((10#$n))" -gt "$max" ] && max="$((10#$n))"
  done < <(jq -r --arg p "$prefix" \
    '.results[].name | select(startswith($p + "-")) | ltrimstr($p + "-") | select(test("^[0-9]{3}$"))' \
    <<<"$page")
  url="$(jq -r '.next' <<<"$page")"
done

printf '%s-%03d\n' "$prefix" "$((max + 1))"
