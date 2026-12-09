#!/bin/sh
set -eu

# O .RData chega por SFTP na pasta montada em /dados (somente leitura).
export PAINEL_DENGUE_DADOS_URL="${PAINEL_DENGUE_DADOS_URL:-file:///dados/dataviz_painel_dengue.RData}"
# Novas sessoes consultam o arquivo local no maximo a cada cinco minutos.
export PAINEL_DENGUE_RECARGA_HORAS="${PAINEL_DENGUE_RECARGA_HORAS:-0.0833333}"
exec R -q -e "shiny::runApp('/app', host = '0.0.0.0', port = 3838)"
