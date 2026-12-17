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
| `ndscprm/dspace` (backend) | `docker/backend/Dockerfile` | `.github/workflows/backend-image.yml` | `dspace-8.1-NNN` e `dspace-8.1-NNN-AAAAMMDD` |
| `ndscprm/dspace-angular` (frontend) | `Dockerfile.dist` | `.github/workflows/frontend-image.yml` | `dspace-8.1-dist-NNN` e `dspace-8.1-dist-NNN-AAAAMMDD` |

* Push e pull request na `rigeo` só constroem a imagem (amd64) e rodam o teste de fumaça (`.github/scripts/*-smoke-test.sh`), sem publicar.
* A publicação é manual (`workflow_dispatch`, a partir da `rigeo`): constrói amd64 e arm64 e publica com a próxima tag da sequência (`.github/scripts/next-tag.sh`) e com uma tag estática que acrescenta a data do build em UTC (`-AAAAMMDD`), as duas no mesmo manifesto. Como os Dockerfiles rodam `apt-get upgrade`, a data indica até quando as atualizações do sistema foram aplicadas. Tags existentes não são sobrescritas.
* O botão "Run workflow" só aparece no GitHub quando o workflow existe na branch padrão (`main`). Enquanto ele estiver só na `rigeo`, dispare pela CLI (o workflow precisa ter rodado uma vez na `rigeo`, por push ou pull request):

``` bash
gh workflow run backend-image.yml -R nds-cprm/dspace-angular --ref rigeo
gh workflow run frontend-image.yml -R nds-cprm/dspace-angular --ref rigeo
```

* Secrets do repositório: `DOCKERHUB_USERNAME` e `DOCKERHUB_TOKEN`.

6. Verificação de vulnerabilidades (Trivy):

* O job `test` dos dois workflows passa o [Trivy](https://trivy.dev/) na imagem amd64 depois do teste de fumaça, em todos os eventos, inclusive nos pull requests. Ele relata as vulnerabilidades `HIGH` e `CRITICAL` que já têm correção, nos pacotes do sistema e nas bibliotecas da aplicação (jars do backend, `node_modules` do frontend). Os resultados aparecem em dois lugares:
  * no resumo da execução, em tabela;
  * na aba **Security > Code scanning** do repositório (SARIF, categorias `trivy-backend` e `trivy-frontend`), que guarda o histórico e fecha os alertas quando a vulnerabilidade some. PRs vindos de forks não enviam o SARIF, porque não têm a permissão `security-events: write`.
* A aba mostra por padrão só o branch padrão (`main`). Os alertas da `rigeo` aparecem com o filtro `branch:rigeo`. A origem de cada alerta vem marcada: a ferramenta é `Trivy (ndscprm/dspace)` ou `Trivy (ndscprm/dspace-angular)` (filtro `tool:"Trivy (ndscprm/dspace)"`), e o caminho começa pelo repositório da imagem (por exemplo, `ndscprm/dspace/dspace/lib/...jar`; nos pacotes do sistema, só `ndscprm/dspace`).
* As opções ficam no `env` de cada workflow:
  * `SCAN_SEVERITY`: severidades relatadas (padrão `HIGH,CRITICAL`);
  * `SCAN_EXIT_CODE`: com `0` (padrão), o scan só relata; com `1`, o job `test` falha quando houver achados, e a imagem não é publicada. Os PRs também passam a falhar;
  * `SCAN_TRIVY_VERSION`: versão do Trivy, fixa.
* Vulnerabilidades aceitas vão em `.github/trivy/backend.trivyignore` e `.github/trivy/frontend.trivyignore`, uma por linha, com o motivo e uma data de expiração (`CVE-AAAA-NNNNN exp:AAAA-MM-DD`).
* **Versões fixadas por causa do incidente de 2026.** Em 19/03/2026, o projeto do Trivy teve credenciais roubadas: saiu uma release maliciosa (v0.69.4), e as tags do `aquasecurity/trivy-action` foram trocadas por código que roubava credenciais ([GHSA-69fq-xp46-6x23](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)). Por isso, os workflows referenciam o `trivy-action` pelo SHA do commit, nunca pela tag, e fixam a versão do Trivy, sem `latest`. Ao atualizar, confira as releases e os advisories de [`aquasecurity/trivy`](https://github.com/aquasecurity/trivy/security/advisories) e de [`aquasecurity/trivy-action`](https://github.com/aquasecurity/trivy-action/security/advisories). Depois, troque o SHA (com a tag no comentário) e o `SCAN_TRIVY_VERSION` nos dois workflows.
* Para rodar o mesmo scan localmente, com a imagem do Trivy na mesma versão:

``` bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD/.github/trivy:/trivy:ro" \
  docker.io/aquasec/trivy:0.76.2 image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed \
  --ignorefile /trivy/backend.trivyignore ndscprm/dspace:<tag>
```
