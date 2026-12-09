# Painel de dengue (painel_dengue/painel), servido pelo Caddy de implantacao/.
# Mesma versao do R e mesmo snapshot do CRAN do painel ICETUR.
ARG R_VERSION=4.6.1
FROM rocker/r-ver:${R_VERSION}

# NUNCA passe `repos=` no install.packages: faria compilar do fonte.
ARG CRAN_SNAPSHOT=2026-08-01
RUN . /etc/os-release && \
    printf "options(repos = c(CRAN = 'https://p3m.dev/cran/__linux__/%s/%s'))\noptions(Ncpus = parallel::detectCores())\n" \
      "$VERSION_CODENAME" "$CRAN_SNAPSHOT" >> "${R_HOME}/etc/Rprofile.site"

RUN R -q -e "options(timeout = 600); pkgs <- c('shiny','bslib','plotly'); \
             install.packages(pkgs); \
             stopifnot(all(pkgs %in% rownames(installed.packages())))"

# O pacote fs, que o bslib usa para guardar a fonte do Google, precisa da libuv.
RUN apt-get update && apt-get install -y --no-install-recommends libuv1t64 && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY app.R funcoes.R dados_painel_bkp.RData ./
COPY www ./www
COPY implantacao/iniciar-painel.sh /usr/local/bin/iniciar-painel.sh

EXPOSE 3838
CMD ["sh", "/usr/local/bin/iniciar-painel.sh"]
