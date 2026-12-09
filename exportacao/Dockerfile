# Base do R (dags/utils/r_duckdb). O Makefile sobrescreve via --build-arg.
# A base ja traz aws.s3 e o cliente sftp (openssh-client).
ARG BASE_IMAGE=utils-r_duckdb:4.6.1-1
FROM ${BASE_IMAGE}

RUN R -q -e "pkgs <- c('openxlsx'); \
             install.packages(pkgs); \
             stopifnot(all(pkgs %in% rownames(installed.packages())))"

# Caminho do dominio a partir da raiz do datalake, que e o contexto de build.
ARG DOMINIO=dags/painel_dengue

WORKDIR /app
COPY ${DOMINIO}/exportacao/ .
# Chave SSH do envio ao painel (sftp_key); a pasta fica fora do git.
COPY ${DOMINIO}/.segredos/ /segredos/

CMD ["Rscript", "--vanilla", "exportacao.R"]
