#!/bin/sh
# Entrypoint do backend do DSpace (RIGEO).
#
# umask: arquivos e diretórios novos (assetstore, exports, sitemaps, cache do
# OAI) saem graváveis pelo grupo 0. Com o umask padrão (022), saem 644/755 e
# só o UID que os criou grava neles: se o UID mudar (OpenShift atribui um UID
# por namespace; restauração de backup), o DSpace não consegue mais criar
# arquivos nos subdiretórios já existentes do assetstore. UMASK troca o valor.
umask "${UMASK:-0007}"

exec "$@"
