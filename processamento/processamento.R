#!/usr/bin/env Rscript

# Dominio: painel_dengue
# Descricao: cruza a Gold de buscas (base_dengue_trends) com a Gold de casos
#            (base_dengue_casos): alinha por semana epidemiologica, calcula a
#            correlacao por defasagem, os marcos dos ciclos epidemicos e a
#            qualidade por ano. Nao recalcula buscas nem casos.
#
# Entradas (copias planas das Golds):
#   gold/base_dengue_trends/trends_serie_historica_<AAAAMMDD>.parquet
#   gold/base_dengue_trends/trends_serie_municipal_<AAAAMMDD>.parquet  (opcional)
#   gold/base_dengue_casos/casos_semanal_<AAAAMMDD>.parquet
# Saidas:
#   gold/painel_dengue/<tabela>_<AAAAMMDD>.parquet, com as tabelas
#   painel_semanal, associacao_defasagem, qualidade, ciclos_epidemicos.
#
# Metodologia: metodologia_painel.R

options(warn = 1)
source("utils.R")
source("/app/metodologia_painel.R")

ler_gold <- function(prefixo, tabela, obrigatoria = TRUE) {
  padrao <- sprintf("%s_[0-9]{8}[.]parquet$", tabela)
  dados <- tryCatch(
    read_latest_parquet_from_minio(prefixo, pattern = padrao),
    error = function(e) NULL
  )
  if (is.null(dados) || nrow(dados) == 0) {
    if (obrigatoria) stop(sprintf("Gold vazia ou ausente: %s%s_AAAAMMDD.parquet", prefixo, tabela))
    cat("[PROCESSAMENTO] Tabela opcional ausente:", tabela, "\n")
    return(NULL)
  }
  cat("[PROCESSAMENTO] Lida:", tabela, "| linhas:", nrow(dados), "\n")
  dados
}

processamento <- function() {
  casos_all <- ler_gold("gold/base_dengue_casos/", "casos_semanal")
  serie_historica <- ler_gold("gold/base_dengue_trends/", "trends_serie_historica")
  serie_municipal <- ler_gold("gold/base_dengue_trends/", "trends_serie_municipal", obrigatoria = FALSE)
  referencia <- utils::read.csv("/app/municipios_ibge.csv", stringsAsFactors = FALSE, fileEncoding = "UTF-8")

  casos_all$data_inicio_se <- as.Date(casos_all$data_inicio_se)
  casos_all$geocodigo <- as.integer(casos_all$geocodigo)
  # casos_confirmados (Sesa-ES) existe na Gold de casos desde 15/12/2026; Gold anterior fica sem ela.
  if (!"casos_confirmados" %in% names(casos_all)) casos_all$casos_confirmados <- NA_real_
  cols <- c("geocodigo", "municipio", "data_inicio_se", "ano_epi", "semana_epi", "casos", "fonte_casos",
            "casos_infodengue", "casos_sinan_notificacoes", "casos_sinan_provaveis", "casos_confirmados")
  casos_mun <- casos_all[casos_all$nivel == "municipio", cols, drop = FALSE]
  casos_est <- casos_all[casos_all$nivel == "estado", c(cols, "municipios_com_dado"), drop = FALSE]
  if (!nrow(casos_est)) stop("casos_semanal sem linhas de estado.")

  buscas_est <- gc_buscas_estado(serie_historica)
  buscas_mun <- if (is.null(serie_municipal)) {
    data.frame(geocodigo = integer(), data_inicio_se = as.Date(character()), buscas = numeric())
  } else {
    gc_buscas_municipal(serie_municipal, referencia)
  }

  painel <- gc_painel(casos_mun, casos_est, buscas_est, buscas_mun)
  painel$regime_google <- gc_regime_google(painel$data_inicio_se)
  associacao <- gc_associacao(painel)
  qualidade <- gc_qualidade(painel, associacao)
  ciclos <- gc_ciclos(painel)

  cat("[PROCESSAMENTO] Linhas: painel=", nrow(painel), " associacao=", nrow(associacao),
      " qualidade=", nrow(qualidade), " ciclos=", nrow(ciclos), "\n", sep = "")
  est <- associacao[associacao$geocodigo == GC_ESTADO_GEOCODIGO & associacao$recorte == "completo" &
                      associacao$melhor_defasagem, , drop = FALSE]
  if (nrow(est)) {
    cat("[PROCESSAMENTO] Estado: melhor defasagem=", est$defasagem_semanas[1], " semanas | rho=",
        round(est$correlacao_spearman[1], 3), " | pares=", est$n_pares[1], "\n", sep = "")
  }
  list(painel_semanal = painel, associacao_defasagem = associacao,
       qualidade = qualidade, ciclos_epidemicos = ciclos)
}

save_data <- function(tabelas) {
  data <- format(Sys.time(), "%Y%m%d")
  caminhos <- character()
  for (nome in names(tabelas)) {
    caminho <- sprintf("gold/painel_dengue/%s_%s.parquet", nome, data)
    write_parquet_to_minio(tabelas[[nome]], caminho)
    cat("[PROCESSAMENTO] Salvo:", caminho, "\n")
    caminhos <- c(caminhos, caminho)
  }
  caminhos
}

tryCatch({
  cat("============================================================\n")
  cat("[PROCESSAMENTO] Iniciando painel_dengue\n")
  cat("============================================================\n")
  caminhos <- save_data(processamento())
  cat("[PROCESSAMENTO] Finalizado com sucesso:", length(caminhos), "arquivos\n")
}, error = function(e) {
  cat("[PROCESSAMENTO] Erro fatal:", conditionMessage(e), "\n")
  quit(status = 1)
})
