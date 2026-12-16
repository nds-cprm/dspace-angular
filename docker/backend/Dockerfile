# Backend do DSpace 8.1 (RIGEO), preparado para rodar como não-root.
#
# A imagem oficial roda como root e tudo em /dspace é root:root 755. Aqui:
#   - o grupo 0 recebe as mesmas permissões do dono em /dspace (chmod g=u),
#     então qualquer UID com grupo 0 grava onde o DSpace precisa. É o caso do
#     OpenShift/OKD, que roda com UID aleatório e grupo 0 (SCC restricted-v2);
#   - o processo roda como 1000:0 (UID numérico, grupo 0), para o Kubernetes aceitar
#     runAsNonRoot sem runAsUser fixo;
#   - o log da aplicação vai para o console (log4j2-container.xml), e não
#     para /dspace/log/dspace.log;
#   - o entrypoint aplica umask 0007 (UMASK), para os arquivos criados pelo
#     DSpace continuarem graváveis pelo grupo 0 se o UID mudar.
FROM docker.io/dspace/dspace:dspace-8.1

USER root

# Miniaturas de PDF, imagens e vídeos (ImageMagick + Ghostscript, ffmpeg).
# A policy do ImageMagick do Ubuntu 24.04 já permite PDF (só bloqueia
# URL/HTTP/HTTPS e "@arquivo").
RUN apt-get update && \
    apt-get install -y --no-install-recommends --no-install-suggests \
        imagemagick \
        ghostscript \
        ffmpeg && \
    rm -rf /var/lib/apt/lists/*

# Diretórios em que o DSpace grava (${dspace.dir}/... no dspace.cfg). Os que
# não existem na imagem oficial são criados aqui, para herdar as permissões.
# assetstore, config e var/oai normalmente são volumes no Kubernetes.
RUN mkdir -p \
        /dspace/assetstore \
        /dspace/ctqueues \
        /dspace/ctscripts \
        /dspace/exports/download \
        /dspace/imports \
        /dspace/sitemaps \
        /dspace/var/oai && \
    chgrp -R 0 /dspace && \
    chmod -R g=u /dspace

ENV LOGGING_CONFIG=/dspace/config/log4j2-container.xml \
    UMASK=0007

COPY --chmod=0755 entrypoint.sh /usr/local/bin/dspace-entrypoint

# O ENTRYPOINT da imagem oficial usa a forma exec com "$DSPACE_INSTALL", que
# não é expandida (o DSpace recebe o texto literal). Aqui o servidor vai no
# CMD, com o caminho explícito, e o entrypoint só ajusta o umask. Para rodar a
# linha de comando do DSpace com o mesmo umask, passe o comando como argumento:
#   docker run ... <imagem> /dspace/bin/dspace database migrate ignored
# (no Kubernetes, use args, não command, para não pular o entrypoint).
ENTRYPOINT ["/usr/local/bin/dspace-entrypoint"]
CMD ["java", "-jar", "/dspace/webapps/server-boot.jar", "--dspace.dir=/dspace"]

USER 1000:0
