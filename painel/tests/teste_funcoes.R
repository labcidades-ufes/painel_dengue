# Rodar de qualquer pasta: Rscript <caminho>/tests/teste_funcoes.R
arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
if (length(arg)) setwd(file.path(dirname(sub("^--file=", "", arg[1])), ".."))
source("funcoes.R")
ok <- function(cond, msg) if (!isTRUE(cond)) stop("FALHOU: ", msg, call. = FALSE)

s <- suavizar(c(0, 3, 6, 9, 12))
ok(is.na(s[1]) && s[2] == 3 && s[4] == 9, "media movel centrada")
ok(deslocar_buscas(as.Date("2024-01-07"), 2) == as.Date("2024-01-21"), "desloca duas semanas")

env <- new.env(); load("dados_painel_bkp.RData", envir = env)
ok(validar_dados(env), "arquivo de reserva valido")
bad <- new.env(); assign("painel", data.frame(a = 1), envir = bad)
ok(!validar_dados(bad), "arquivo sem objetos e rejeitado")

p <- env$painel
r <- recortar(p, 32L, as.Date("2020-01-01"), as.Date("2020-12-31"))
ok(nrow(r) > 40 && all(diff(r$data_inicio_se) == 7), "recorte semanal ordenado")
m <- melhor_defasagem(env$associacao, 32L)
ok(!is.null(m) && is.finite(m$rho), "melhor defasagem do estado")
ok(is.null(melhor_defasagem(env$associacao, 1L)), "municipio sem estimativa")
l <- lacunas(as.Date("2024-01-07") + 7 * 0:9, c(1, 2, NA, NA, 5, 6, NA, 8, 9, NA))
ok(nrow(l) == 2 && l$inicio[1] == as.Date("2024-01-14") && l$fim[1] == as.Date("2024-02-04"), "lacuna interna do meio")
ok(nrow(lacunas(as.Date("2024-01-07") + 0:2 * 7, c(NA, 1, 2))) == 0, "sem lacuna nas pontas")
d3 <- as.Date("2024-01-07") + 0:5 * 7
lp <- lacunas(d3, c(NA, NA, 1, 2, NA, NA), range(d3))
ok(nrow(lp) == 2 && lp$inicio[1] == d3[1] && lp$fim[1] == d3[3] && lp$inicio[2] == d3[4] && lp$fim[2] == d3[6], "pontas com limites")
ok(nrow(lacunas(d3, rep(NA_real_, 6), range(d3))) == 1, "serie toda ausente vira uma faixa")
ok(nrow(lacunas(d3, c(1, 2, 3, 4, 5, 6), range(d3))) == 0, "sem lacuna quando completa")
ok(rotulo_situacao("sem_buscas_pareadas") == "sem buscas no ciclo" && nome_exibicao("Espirito Santo") == "Espírito Santo", "rotulos")
ok(isTRUE(all.equal(normalizar_pico(c(0, 5, 10, NA)), c(0, 50, 100, NA))), "normaliza pelo pico")
ok(identical(normalizar_pico(c(0, 0)), c(0, 0)) && all(is.na(normalizar_pico(c(NA_real_, NA_real_)))), "serie sem pico positivo")
cat("TESTES_PAINEL_OK\n")
