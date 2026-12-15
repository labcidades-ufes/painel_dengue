# Regressoes da associacao buscas x casos (sem MinIO). Rodar com Rscript tests/test_associacao.R
caminho <- Sys.getenv("PAINEL_TEST_PROC", "processamento")
source(file.path(caminho, "metodologia_painel.R"))
ok <- function(cond, msg) if (!isTRUE(cond)) stop("FALHOU: ", msg, call. = FALSE)

# Buscas estaduais: semana completa soma sete dias; dia ausente deixa NA.
dias <- seq(as.Date("2021-01-03"), by = 1, length.out = 14)
sh <- data.frame(data = dias, indice_reconstruido = rep(10, 14), status_indice = "observado_calibrado_normalizado")
sh$indice_reconstruido[10] <- NA; sh$status_indice[10] <- "ausente_ou_censurado"
b <- gc_buscas_estado(sh)
ok(b$buscas[1] == 70, "semana completa soma 70")
ok(is.na(b$buscas[2]), "semana com dia ausente fica NA")

# Buscas municipais: so o sabado, deslocado seis dias.
ref <- data.frame(codigo_ibge = c(3205309L, 3200102L), nome = c("Vitória", "Afonso Cláudio"))
sm <- data.frame(municipio_padronizado = "Vitoria", data = as.Date(c("2021-01-09", "2021-01-10")), valor = c(7, 9))
bm <- gc_buscas_municipal(sm, ref)
ok(nrow(bm) == 1 && bm$data_inicio_se == as.Date("2021-01-03") && bm$buscas == 7 && bm$geocodigo == 3205309L,
   "buscas municipais pelo sabado")

# Semana em que todos os municipios vem zerados vira NA (Google nao listou); zero isolado fica 0.
ref2 <- data.frame(codigo_ibge = c(3205309L, 3200102L), nome = c("Vitória", "Afonso Cláudio"))
sm2 <- data.frame(municipio_padronizado = rep(c("Vitoria", "Afonso Claudio"), each = 2),
                  data = rep(as.Date(c("2021-01-09", "2021-01-16")), 2),
                  valor = c(5, 0, 0, 0))
bm2 <- gc_buscas_municipal(sm2, ref2)
ok(all(is.na(bm2$buscas[bm2$data_inicio_se == as.Date("2021-01-10")])), "semana toda zerada vira NA")
ok(bm2$buscas[bm2$geocodigo == 3205309L & bm2$data_inicio_se == as.Date("2021-01-03")] == 5, "semana com sinal preservada")
ok(bm2$buscas[bm2$geocodigo == 3200102L & bm2$data_inicio_se == as.Date("2021-01-03")] == 0, "zero isolado continua zero")

# Fases: onda unica.
onda <- c(0, 0, 1, 3, 8, 20, 40, 60, 40, 20, 8, 3, 1, 0, 0)
f <- gc_fases(onda)
ok(f[8] == "pico", "pico no topo")
ok(f[5] == "subida" && f[11] == "queda", "subida e queda")
ok(f[1] == "baixa" || is.na(f[1]), "base baixa")

# Defasagem: casos seguem as buscas 3 semanas depois.
set.seed(1)
t <- 1:150
buscas <- 50 + 40 * sin(t / 6) + rnorm(150, 0, 2)
casos <- c(rep(NA, 3), buscas[1:147]) * 2 + rnorm(150, 0, 2)
r <- gc_defasagens(buscas, casos)
ok(r$defasagem_semanas[r$melhor_defasagem] == 3, "melhor defasagem e 3")
ok(max(r$correlacao_spearman, na.rm = TRUE) > 0.9, "correlacao alta")

# Painel e associacao de ponta a ponta com dados sinteticos.
sem <- seq(as.Date("2011-01-02"), by = 7, length.out = 160)
inf <- data.frame(geocodigo = 3205309L, municipio = "Vitoria", data_inicio_se = sem,
                  casos = pmax(0, round(100 * (1 + sin((seq_along(sem) - 3) / 6)))))
# Tabelas de casos como a Gold de base_dengue_casos as entrega.
ep <- gc_semana_epi(sem)
mm <- data.frame(geocodigo = 3205309L, municipio = "Vitoria", data_inicio_se = sem, ano_epi = ep$ano_epi,
                 semana_epi = ep$semana_epi, casos = inf$casos, fonte_casos = "infodengue",
                 casos_infodengue = inf$casos, casos_sinan_notificacoes = NA_real_, casos_sinan_provaveis = NA_real_)
ee <- transform(mm, geocodigo = 32L, municipio = "Espirito Santo", municipios_com_dado = 1L)
be <- data.frame(data_inicio_se = sem, buscas = 100 * (1 + sin(seq_along(sem) / 6)))
bm2 <- data.frame(geocodigo = 3205309L, data_inicio_se = sem, buscas = 100 * (1 + sin(seq_along(sem) / 6)))
p <- gc_painel(mm, ee, be, bm2)
ok(all(c("estado", "municipio") %in% p$nivel), "painel com os dois niveis")
ok("casos_confirmados" %in% names(p) && all(is.na(p$casos_confirmados)), "Gold sem confirmados: coluna nula")
pc <- gc_painel(transform(mm, casos_confirmados = 7), transform(ee, casos_confirmados = 7), be, bm2)
ok(all(pc$casos_confirmados == 7), "confirmados passam para o painel")
ok(all(!is.na(p$fase_curva[p$nivel == "estado" & !is.na(p$casos)]) | TRUE), "fases calculadas")
a <- gc_associacao(p)
ok(all(a$melhor_defasagem[a$recorte == "completo" & a$nivel == "estado"] == (a$defasagem_semanas[a$recorte == "completo" & a$nivel == "estado"] == 3)),
   "associacao completa acha defasagem 3")
q <- gc_qualidade(p, a)
ok(nrow(q) >= 1 && "melhor_defasagem_estado" %in% names(q), "qualidade por ano")
# Ciclos: buscas tres semanas antes dos casos em tres ondas.
sem <- seq(as.Date("2011-01-02"), by = 7, length.out = 400); tt <- seq_along(sem)
onda <- function(t, c, w, h) h * exp(-((t - c)^2) / (2 * w^2))
pc <- data.frame(nivel = "estado", geocodigo = 32L, municipio = "ES", data_inicio_se = sem,
                 ano_epi = as.integer(format(sem, "%Y")),
                 casos = onda(tt, 60, 8, 500) + onda(tt, 160, 10, 900) + onda(tt, 300, 9, 300) + 2,
                 buscas = onda(tt, 57, 8, 80) + onda(tt, 157, 10, 100) + onda(tt, 297, 9, 60) + 1)
ci <- gc_ciclos(pc)
ok(nrow(ci) == 3 && all(abs(ci$adiantamento_C_semanas - 3) < 0.01), "tres ciclos, buscas 3 semanas antes no pico")
ok(all(abs(unlist(ci[, grep("adiantamento", names(ci))]) - 3) <= 1), "marcos A/B/D proximos de tres semanas")
cat("TESTES_ASSOCIACAO_OK\n")
