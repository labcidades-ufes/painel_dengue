# Base do R (dags/utils/r_duckdb). O Makefile sobrescreve via --build-arg.
ARG BASE_IMAGE=utils-r_duckdb:4.6.1-1
FROM ${BASE_IMAGE}

WORKDIR /app
COPY dags/painel_dengue/processamento/ .

CMD ["Rscript", "--vanilla", "processamento.R"]
