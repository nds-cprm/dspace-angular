# Notas da customização

1. Todas as informações sensíveis do backend/local.cfg foram substituídas por "*****"

2. No backend, a DSN do banco de dados está apontando para o container do compose

3. Para levantar o ambiente completo, é necessário a utilização dos composes dist e rest

``` bash
# No diretório docker
docker compose -f docker-compose-dist.yaml -f docker-compose-rest.yaml up -d
```

4. Usar arquivo ```.env``` para parametrizar a execução, tal como abaixo.

``` bash
# namespace do registry
DOCKER_OWNER=dspace
# Nome da tag
DSPACE_VER=8.1
# Parâmetros do dspace frontend
DSPACE_REST_SSL=false
DSPACE_REST_HOST=localhost
DSPACE_REST_PORT=8080
```

5. Imagens não-root publicadas no Docker Hub (rodam com UID arbitrário e grupo 0, como no OpenShift):

| Imagem | Dockerfile | Workflow | Tags |
| :-- | :-- | :-- | :-- |
| `ndscprm/dspace` (backend) | `docker/backend/Dockerfile` | `.github/workflows/backend-image.yml` | `dspace-8.1-NNN` |
| `ndscprm/dspace-angular` (frontend) | `Dockerfile.dist` | `.github/workflows/frontend-image.yml` | `dspace-8.1-dist-NNN` |

* Push e pull request na `rigeo` só constroem a imagem (amd64) e rodam o teste de fumaça (`.github/scripts/*-smoke-test.sh`), sem publicar.
* A publicação é manual (`workflow_dispatch`, a partir da `rigeo`): constrói amd64 e arm64 e publica com a próxima tag da sequência (`.github/scripts/next-tag.sh`). Tags existentes não são sobrescritas.
* O botão "Run workflow" só aparece no GitHub quando o workflow existe na branch padrão (`main`). Enquanto ele estiver só na `rigeo`, dispare pela CLI (o workflow precisa ter rodado uma vez na `rigeo`, por push ou pull request):

``` bash
gh workflow run backend-image.yml -R nds-cprm/dspace-angular --ref rigeo
gh workflow run frontend-image.yml -R nds-cprm/dspace-angular --ref rigeo
```

* Secrets do repositório: `DOCKERHUB_USERNAME` e `DOCKERHUB_TOKEN`.
