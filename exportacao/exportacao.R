#!/usr/bin/env Rscript

# Dominio: painel_dengue
# Descricao: monta o arquivo agregado que o painel Shiny le
#            (dataviz_painel_dengue.RData) a partir da Gold do painel, e
#            grava tambem um CSV por tabela. Nao calcula nada.
#
# Saidas em dataviz/painel_dengue/:
#   dataviz_painel_dengue.RData   objetos: painel, associacao, qualidade, ciclos, metadados_painel
#   csv/painel_dengue_<tabela>.csv
# Se SFTP_HOST estiver definido, envia tambem o .RData ao servidor do painel
# (pasta upload/ do usuario SFTP). O app Shiny le essa pasta em somente leitura
# e mantem a versao anterior se um arquivo chegar incompleto.
#   SFTP_HOST, SFTP_PORT (22), SFTP_USER, SFTP_KEY_PATH (/app/.segredos/sftp_key)

source("utils.R")

DOMINIO <- "painel_dengue"
TABELAS <- c("painel_semanal", "associacao_defasagem", "qualidade", "ciclos_epidemicos")

ler_gold <- function(tabela) {
  padrao <- sprintf("%s_[0-9]{8}[.]parquet$", tabela)
  dados <- read_latest_parquet_from_minio(sprintf("gold/%s/", DOMINIO), pattern = padrao)
  if (is.null(dados) || nrow(dados) == 0) stop(sprintf("Gold vazia ou ausente: %s", tabela))
  cat("[EXPORTACAO] Lida:", tabela, "| linhas:", nrow(dados), "\n")
  as.data.frame(dados)
}

enviar <- function(arquivo_local, destino) {
  if (!isTRUE(upload_file_to_minio(local_file = arquivo_local, path = destino))) {
    stop(sprintf("Falha ao enviar %s para o MinIO.", destino))
  }
  cat("[EXPORTACAO] Salvo:", destino, "\n")
}

enviar_sftp <- function(arquivo_local) {
  host <- Sys.getenv("SFTP_HOST", "")
  if (!nzchar(host)) {
    cat("[EXPORTACAO] SFTP_HOST nao definido: envio ao painel ignorado\n")
    return(invisible(FALSE))
  }
  ok <- upload_file_to_sftp(
    local_file = arquivo_local,
    remote_path = "upload/dataviz_painel_dengue.RData",
    host = host,
    port = as.integer(Sys.getenv("SFTP_PORT", "22")),
    username = Sys.getenv("SFTP_USER", "painel_dengue"),
    key_file = Sys.getenv("SFTP_KEY_PATH", "/app/.segredos/sftp_key"),
    key_passphrase = ""
  )
  if (!isTRUE(ok)) stop("Falha ao enviar o arquivo ao servidor do painel por SFTP.")
  cat("[EXPORTACAO] Enviado por SFTP:", host, "\n")
  invisible(TRUE)
}

exportacao <- function() {
  t <- lapply(setNames(TABELAS, TABELAS), ler_gold)

  # Datas como Date e pesos leves: o painel so le e desenha.
  painel <- t$painel_semanal
  painel$data_inicio_se <- as.Date(painel$data_inicio_se)
  ciclos <- t$ciclos_epidemicos
  associacao <- t$associacao_defasagem
  qualidade <- t$qualidade

  metadados_painel <- data.frame(
    metodologia = "buscas_casos_semanal_v1",
    gerado_em = format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "America/Sao_Paulo"),
    primeira_semana = as.character(min(painel$data_inicio_se, na.rm = TRUE)),
    ultima_semana = as.character(max(painel$data_inicio_se, na.rm = TRUE)),
    semana_epidemiologica = "domingo a sabado; semana 1 contem 4 de janeiro",
    defasagem_positiva = "buscas antecedem os casos",
    stringsAsFactors = FALSE
  )

  local <- file.path(tempdir(), "dataviz_painel_dengue.RData")
  on.exit(unlink(local), add = TRUE)
  save(painel, associacao, qualidade, ciclos, metadados_painel, file = local)
  enviar(local, sprintf("dataviz/%s/dataviz_painel_dengue.RData", DOMINIO))
  enviar_sftp(local)

  for (nome in names(t)) {
    csv <- file.path(tempdir(), sprintf("painel_dengue_%s.csv", nome))
    write.csv2(t[[nome]], csv, fileEncoding = "Latin1", row.names = FALSE, na = "")
    enviar(csv, sprintf("dataviz/%s/csv/painel_dengue_%s.csv", DOMINIO, nome))
    unlink(csv)
  }
}

tryCatch({
  cat("============================================================\n")
  cat("[EXPORTACAO] Iniciando painel_dengue\n")
  cat("============================================================\n")
  exportacao()
  cat("[EXPORTACAO] Finalizada com sucesso\n")
}, error = function(e) {
  cat("[EXPORTACAO] Erro fatal:", conditionMessage(e), "\n")
  quit(status = 1)
})
