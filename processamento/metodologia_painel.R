# ============================================================
# PAINEL DENGUE - ASSOCIACAO ENTRE BUSCAS E CASOS
#
# Funcoes puras (sem MinIO), testadas em tests/test_associacao.R.
# Os casos vem da Gold de base_dengue_casos (casos_semanal); as buscas, da Gold
# estadual e municipal de base_dengue_trends.
#
# Regras:
#   - Semana epidemiologica de domingo a sabado; a semana 1 contem 4 de janeiro.
#   - Buscas por semana: estadual = soma dos sete dias do indice da Gold
#     estadual; municipal = valor da Gold municipal no sabado (ja acumula sete
#     dias). Semana com algum dia ausente fica NA, nunca zero.
#   - Associacao: correlacao de Spearman entre buscas na semana t e casos na
#     semana t+k; k positivo significa que as buscas antecedem os casos.
# ============================================================

GC_METODO <- "buscas_casos_semanal_v1"
GC_DEFASAGENS <- -8L:12L
GC_MIN_PARES_COMPLETO <- 52L
GC_MIN_PARES_ANO <- 30L
GC_ESTADO_GEOCODIGO <- 32L
GC_ESTADO_NOME <- "Espirito Santo"

# Regime do Google a que a data pertence (niveis nao comparaveis entre regimes).
gc_regime_google <- function(datas) {
  d <- as.Date(datas)
  as.character(ifelse(d >= as.Date("2022-01-01"), "2022_atual",
               ifelse(d >= as.Date("2016-01-01"), "2016_2021",
               ifelse(d >= as.Date("2011-01-01"), "2011_2015", NA_character_))))
}

gc_inicio_ano_epi <- function(ano) {
  j4 <- as.Date(sprintf("%d-01-04", as.integer(ano)))
  j4 - as.integer(format(j4, "%w"))
}

gc_semana_epi <- function(d) {
  ano <- as.integer(format(d, "%Y"))
  ano_epi <- ifelse(d >= gc_inicio_ano_epi(ano + 1L), ano + 1L,
             ifelse(d >= gc_inicio_ano_epi(ano), ano, ano - 1L))
  inicio <- gc_inicio_ano_epi(ano_epi)
  se <- as.integer(floor(as.numeric(d - inicio) / 7)) + 1L
  data.frame(ano_epi = as.integer(ano_epi), semana_epi = se,
             data_inicio_se = inicio + 7L * (se - 1L))
}


gc_normalizar_nome <- function(x) {
  # Decodifica os bytes UTF-8 pelos pontos de codigo, sem depender do locale
  # nem do iconv do sistema. Letras latinas acentuadas (U+00C0 a U+00FF) viram ASCII.
  latin <- strsplit("AAAAAAACEEEEIIIIDNOOOOO*OUUUUYTsaaaaaaaceeeeiiiidnooooo/ouuuuyty", "")[[1]]
  um <- function(s) {
    if (is.na(s)) return("")
    cp <- utf8ToInt(s)
    if (anyNA(cp)) return(tolower(s))
    ac <- cp >= 192L & cp <= 255L
    cp[ac] <- utf8ToInt(paste(latin[cp[ac] - 191L], collapse = ""))
    tolower(intToUtf8(cp))
  }
  x <- vapply(as.character(x), um, character(1), USE.NAMES = FALSE)
  x <- gsub("[^a-z0-9 ]", "", x)
  trimws(gsub("\\s+", " ", x))
}

gc_soma_ou_na <- function(x) if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)


# Serie diaria da Gold estadual -> uma linha por semana epidemiologica completa.
gc_buscas_estado <- function(serie_historica) {
  d <- data.frame(data = as.Date(serie_historica$data),
                  v = as.numeric(serie_historica$indice_reconstruido))
  d <- d[!duplicated(d$data), ]
  d$v[serie_historica$status_indice[match(d$data, as.Date(serie_historica$data))] == "ausente_ou_censurado"] <- NA
  ep <- gc_semana_epi(d$data)
  d$data_inicio_se <- ep$data_inicio_se
  agg <- lapply(split(d, d$data_inicio_se), function(x) {
    ok <- nrow(x) == 7L && !anyNA(x$v)
    data.frame(data_inicio_se = x$data_inicio_se[1], buscas = if (ok) sum(x$v) else NA_real_)
  })
  out <- do.call(rbind, agg)
  rownames(out) <- NULL
  out
}

# serie_municipal: municipio_padronizado, data (dia final da janela de sete dias), valor.
gc_buscas_municipal <- function(serie_municipal, referencia) {
  d <- serie_municipal
  d$data <- as.Date(d$data)
  d <- d[format(d$data, "%w") == "6", , drop = FALSE]
  d$data_inicio_se <- d$data - 6L
  d$geocodigo <- referencia$codigo_ibge[match(gc_normalizar_nome(d$municipio_padronizado),
                                              gc_normalizar_nome(referencia$nome))]
  d <- d[!is.na(d$geocodigo), , drop = FALSE]
  d <- d[!duplicated(paste(d$geocodigo, d$data_inicio_se)), , drop = FALSE]
  out <- data.frame(geocodigo = as.integer(d$geocodigo), data_inicio_se = d$data_inicio_se,
                    buscas = as.numeric(d$valor))
  rownames(out) <- NULL
  # Semana em que todos os municipios vem zerados: o Google nao listou nenhum
  # municipio (janela sem sinal). Isso e ausencia de informacao, nao busca nula.
  soma_semana <- tapply(out$buscas, as.integer(out$data_inicio_se), function(x) sum(x, na.rm = TRUE))
  sem_sinal <- soma_semana[as.character(as.integer(out$data_inicio_se))] <= 0
  out$buscas[!is.na(sem_sinal) & sem_sinal] <- NA_real_
  out
}

# Fase descritiva da curva de casos, por serie semanal contigua e ordenada.
gc_fases <- function(casos, janela = 26L) {
  n <- length(casos)
  if (!n) return(character())
  s <- as.numeric(stats::filter(casos, rep(1 / 3, 3), sides = 2))
  m <- vapply(seq_len(n), function(i) {
    v <- s[max(1L, i - janela):min(n, i + janela)]
    if (all(is.na(v))) NA_real_ else max(v, na.rm = TRUE)
  }, numeric(1))
  anterior <- c(NA_real_, s[-n])
  rel <- s / m
  fase <- ifelse(is.na(s) | is.na(m), NA_character_,
          ifelse(m == 0 | rel < 0.2, "baixa",
          ifelse(rel >= 0.9, "pico",
          ifelse(!is.na(anterior) & s > anterior, "subida", "queda"))))
  fase
}

# Correlacao de Spearman entre buscas em t e casos em t+k, para a mesma serie.
gc_defasagens <- function(buscas, casos, defasagens = GC_DEFASAGENS, min_pares = GC_MIN_PARES_COMPLETO) {
  n <- length(buscas)
  res <- lapply(defasagens, function(k) {
    i <- seq_len(n)
    j <- i + k
    ok <- j >= 1L & j <= n
    b <- buscas[i[ok]]
    c <- casos[j[ok]]
    pares <- !is.na(b) & !is.na(c)
    np <- sum(pares)
    r <- if (np >= min_pares && stats::sd(b[pares]) > 0 && stats::sd(c[pares]) > 0)
      suppressWarnings(stats::cor(b[pares], c[pares], method = "spearman")) else NA_real_
    data.frame(defasagem_semanas = k, n_pares = np, correlacao_spearman = r)
  })
  out <- do.call(rbind, res)
  validos <- out$correlacao_spearman[!is.na(out$correlacao_spearman)]
  out$melhor_defasagem <- if (length(validos))
    !is.na(out$correlacao_spearman) & out$correlacao_spearman == max(validos) else FALSE
  out
}

# Painel semanal (estado + municipios) com buscas, casos e fase.
gc_painel <- function(casos_mun, casos_est, buscas_est, buscas_mun) {
  casos_mun$municipios_com_dado <- NA_integer_
  if (!"casos_confirmados" %in% names(casos_mun)) casos_mun$casos_confirmados <- NA_real_
  if (!"casos_confirmados" %in% names(casos_est)) casos_est$casos_confirmados <- NA_real_
  base <- rbind(cbind(nivel = "estado", casos_est), cbind(nivel = "municipio", casos_mun))
  b_est <- cbind(geocodigo = GC_ESTADO_GEOCODIGO, buscas_est)
  b <- rbind(b_est[, c("geocodigo", "data_inicio_se", "buscas")], buscas_mun[, c("geocodigo", "data_inicio_se", "buscas")])
  base$buscas <- b$buscas[match(paste(base$geocodigo, as.integer(base$data_inicio_se)),
                                paste(b$geocodigo, as.integer(b$data_inicio_se)))]
  base <- base[order(base$geocodigo, base$data_inicio_se), ]
  base$fase_curva <- NA_character_
  for (g in unique(base$geocodigo)) {
    i <- which(base$geocodigo == g)
    base$fase_curva[i] <- gc_fases(base$casos[i])
  }
  base$metodologia <- GC_METODO
  rownames(base) <- NULL
  base[, c("nivel", "geocodigo", "municipio", "data_inicio_se", "ano_epi", "semana_epi",
           "buscas", "casos", "fonte_casos", "casos_infodengue", "casos_sinan_notificacoes",
           "casos_sinan_provaveis", "casos_confirmados", "municipios_com_dado", "fase_curva", "metodologia")]
}

# Associacao por serie, no periodo completo e por ano epidemiologico.
gc_associacao <- function(painel) {
  saida <- list()
  for (g in unique(painel$geocodigo)) {
    d <- painel[painel$geocodigo == g, , drop = FALSE]
    d <- d[order(d$data_inicio_se), ]
    if (sum(!is.na(d$buscas)) < GC_MIN_PARES_ANO) next
    id <- data.frame(nivel = d$nivel[1], geocodigo = g, municipio = d$municipio[1])
    r <- gc_defasagens(d$buscas, d$casos, min_pares = GC_MIN_PARES_COMPLETO)
    saida[[length(saida) + 1L]] <- cbind(id, recorte = "completo", r)
    for (a in sort(unique(d$ano_epi[!is.na(d$buscas)]))) {
      # Buscas do ano; os casos dessa janela podem cair no ano seguinte.
      b <- ifelse(d$ano_epi == a, d$buscas, NA_real_)
      if (sum(!is.na(b)) < GC_MIN_PARES_ANO) next
      r <- gc_defasagens(b, d$casos, min_pares = GC_MIN_PARES_ANO)
      saida[[length(saida) + 1L]] <- cbind(id, recorte = as.character(a), r)
    }
  }
  if (!length(saida)) return(data.frame())
  out <- do.call(rbind, saida)
  out$metodologia <- GC_METODO
  rownames(out) <- NULL
  out[, c("nivel", "geocodigo", "municipio", "recorte", "defasagem_semanas", "n_pares",
          "correlacao_spearman", "melhor_defasagem", "metodologia")]
}

# Resumo por ano epidemiologico para o estado.
gc_qualidade <- function(painel, associacao) {
  est <- painel[painel$nivel == "estado", , drop = FALSE]
  anos <- sort(unique(est$ano_epi))
  linhas <- lapply(anos, function(a) {
    d <- est[est$ano_epi == a, , drop = FALSE]
    fontes <- table(d$fonte_casos)
    pred <- if (length(fontes)) names(fontes)[which.max(fontes)] else NA_character_
    mel <- associacao[associacao$geocodigo == GC_ESTADO_GEOCODIGO & associacao$recorte == as.character(a) &
                        associacao$melhor_defasagem, , drop = FALSE]
    data.frame(ano_epi = a, semanas = nrow(d), semanas_com_casos = sum(!is.na(d$casos)),
               semanas_com_buscas = sum(!is.na(d$buscas)), fonte_predominante = pred,
               casos_estado = gc_soma_ou_na(d$casos),
               melhor_defasagem_estado = if (nrow(mel)) mel$defasagem_semanas[1] else NA_integer_,
               correlacao_estado = if (nrow(mel)) mel$correlacao_spearman[1] else NA_real_,
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, linhas)
  out$metodologia <- GC_METODO
  out
}

# ---- Ciclos epidemicos e marcos A/B/C/D -------------------------------------
# Sobre a curva suavizada (media centrada de tres semanas):
#   C = semana do pico; A = primeira semana da subida acima de 10% do pico;
#   B = primeira semana da subida acima de 50% do pico;
#   D = primeira semana apos o pico abaixo de 10% do pico.
# A subida nao recua alem do vale anterior e a descida nao passa do vale seguinte;
# quando D nao e atingido antes do proximo ciclo, D recebe o vale e o marco fica
# sinalizado como aproximado. O mesmo metodo vale para casos e para buscas.
GC_CICLO_MIN_REL <- 0.20      # pico minimo, em relacao ao maximo da serie
GC_CICLO_MIN_CASOS <- 20      # pico minimo absoluto de casos/semana (casos)
GC_CICLO_JANELA <- 13L        # semanas de cada lado para ser maximo local
GC_CICLO_PAREAMENTO <- 16L    # distancia maxima entre pico de casos e de buscas

gc_suavizar3 <- function(x) as.numeric(stats::filter(x, rep(1 / 3, 3), sides = 2))

gc_marcos_ciclos <- function(s, min_abs = 0) {
  n <- length(s)
  v <- s; v[is.na(v)] <- -Inf
  topo <- suppressWarnings(max(s, na.rm = TRUE))
  if (!is.finite(topo) || topo <= 0 || topo < min_abs) return(data.frame())
  picos <- which(vapply(seq_len(n), function(i) {
    if (is.na(s[i]) || s[i] < GC_CICLO_MIN_REL * topo || s[i] < min_abs) return(FALSE)
    j <- max(1L, i - GC_CICLO_JANELA):min(n, i + GC_CICLO_JANELA)
    s[i] >= max(v[j]) && i == j[which(v[j] == s[i])[1]]
  }, logical(1)))
  if (!length(picos)) return(data.frame())
  vales <- c(1L, vapply(seq_len(length(picos) - 1L), function(k) {
    r <- picos[k]:picos[k + 1L]; r[which.min(v[r])]
  }, integer(1)), n)
  out <- lapply(seq_along(picos), function(k) {
    p <- picos[k]; pico <- s[p]; ant <- vales[k]; post <- vales[k + 1L]
    i <- p
    while (i - 1L >= ant && !is.na(s[i - 1L]) && s[i - 1L] > 0.10 * pico) i <- i - 1L
    a <- i
    b <- a - 1L + which(s[a:p] > 0.50 * pico)[1]
    d <- NA_integer_; aprox <- FALSE
    if (p < n) {
      cand <- which(!is.na(s[(p + 1L):post]) & s[(p + 1L):post] < 0.10 * pico)
      if (length(cand)) d <- p + cand[1L] else if (post > p) { d <- post; aprox <- TRUE }
    }
    data.frame(ciclo_idx = k, idx_A = a, idx_B = b, idx_C = p, idx_D = d,
               valor_pico = pico, marco_aproximado = aprox || a == ant && ant > 1L)
  })
  do.call(rbind, out)
}

gc_ciclos_serie <- function(d, geocodigo, nivel, municipio) {
  d <- d[order(d$data_inicio_se), ]
  sc <- gc_suavizar3(d$casos); sb <- gc_suavizar3(d$buscas)
  mc <- gc_marcos_ciclos(sc, if (nivel == "estado") GC_CICLO_MIN_CASOS * 5 else GC_CICLO_MIN_CASOS)
  if (!nrow(mc)) return(NULL)
  mb <- gc_marcos_ciclos(sb)
  usados <- integer()
  filas <- lapply(seq_len(nrow(mc)), function(k) {
    c1 <- mc[k, ]
    par <- NULL
    if (nrow(mb)) {
      dist <- abs(mb$idx_C - c1$idx_C); dist[mb$ciclo_idx %in% usados] <- Inf
      j <- which.min(dist)
      if (is.finite(dist[j]) && dist[j] <= GC_CICLO_PAREAMENTO) { par <- mb[j, ]; usados <<- c(usados, par$ciclo_idx) }
    }
    dt <- function(idx) if (is.null(idx) || is.na(idx)) as.Date(NA) else d$data_inicio_se[idx]
    f <- data.frame(nivel = nivel, geocodigo = geocodigo, municipio = municipio, ciclo = k,
                    ano_epi_pico = d$ano_epi[c1$idx_C], pico_casos_suavizado = c1$valor_pico,
                    pico_buscas_suavizado = if (is.null(par)) NA_real_ else par$valor_pico)
    for (m in c("A", "B", "C", "D")) {
      dc <- dt(c1[[paste0("idx_", m)]]); db <- dt(if (is.null(par)) NA else par[[paste0("idx_", m)]])
      f[[paste0("data_", m, "_casos")]] <- dc
      f[[paste0("data_", m, "_buscas")]] <- db
      f[[paste0("adiantamento_", m, "_semanas")]] <- as.numeric(dc - db) / 7
    }
    f$situacao <- if (is.null(par)) "sem_buscas_pareadas" else
      if (c1$marco_aproximado || par$marco_aproximado || is.na(c1$idx_D) || is.na(par$idx_D)) "marco_aproximado" else "completo"
    f
  })
  do.call(rbind, filas)
}

# Ciclos para o estado e para cada municipio do painel.
# adiantamento positivo = as buscas anteciparam os casos.
gc_ciclos <- function(painel) {
  saida <- list()
  for (g in unique(painel$geocodigo)) {
    d <- painel[painel$geocodigo == g, , drop = FALSE]
    r <- gc_ciclos_serie(d, g, d$nivel[1], d$municipio[1])
    if (!is.null(r)) saida[[length(saida) + 1L]] <- r
  }
  if (!length(saida)) return(data.frame())
  out <- do.call(rbind, saida)
  out$metodologia <- GC_METODO
  rownames(out) <- NULL
  out
}

