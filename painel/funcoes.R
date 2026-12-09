# Funcoes puras do painel (sem Shiny), testadas em tests/teste_funcoes.R.

# Media movel centrada de tres semanas; NA permanece NA.
suavizar <- function(x, janela = 3L) {
  if (length(x) < janela) return(x)
  as.numeric(stats::filter(x, rep(1 / janela, janela), sides = 2))
}

# Desloca as buscas em k semanas: o valor da semana t passa a ser desenhado em
# t + k. Com k positivo, compara-se a busca de hoje com os casos de k semanas depois.
deslocar_buscas <- function(data, k) data + 7L * as.integer(k)

# Recorte de uma serie (um municipio) por periodo.
recortar <- function(painel, geocodigo, de, ate) {
  d <- painel[painel$geocodigo == geocodigo & painel$data_inicio_se >= de & painel$data_inicio_se <= ate, , drop = FALSE]
  d[order(d$data_inicio_se), , drop = FALSE]
}

# Melhor defasagem do periodo completo para um municipio; NULL se nao houver.
melhor_defasagem <- function(associacao, geocodigo) {
  if (is.null(associacao) || !nrow(associacao)) return(NULL)
  a <- associacao[associacao$geocodigo == geocodigo & associacao$recorte == "completo" &
                    associacao$melhor_defasagem %in% TRUE, , drop = FALSE]
  if (!nrow(a)) return(NULL)
  list(defasagem = a$defasagem_semanas[1], rho = a$correlacao_spearman[1])
}

formatar_inteiro <- function(x) format(round(x), big.mark = ".", decimal.mark = ",", scientific = FALSE)
formatar_decimal <- function(x, d = 2) format(round(x, d), big.mark = ".", decimal.mark = ",", nsmall = d)

# Colunas que o app exige em cada objeto do arquivo agregado.
validar_dados <- function(env) {
  exigidos <- list(
    painel = c("geocodigo", "municipio", "data_inicio_se", "buscas", "casos"),
    associacao = c("geocodigo", "recorte", "defasagem_semanas", "correlacao_spearman", "melhor_defasagem"),
    ciclos = c("geocodigo", "ciclo", "ano_epi_pico", "situacao")
  )
  for (nome in names(exigidos)) {
    if (!exists(nome, envir = env, inherits = FALSE)) return(FALSE)
    obj <- get(nome, envir = env)
    if (!is.data.frame(obj) || !all(exigidos[[nome]] %in% names(obj))) return(FALSE)
  }
  nrow(get("painel", envir = env)) > 0
}

# Trechos internos sem dado: do ultimo valor observado ate o proximo valor
# observado. Nao inclui o inicio nem o fim da serie, e nada e preenchido.
# Com `limites` (inicio e fim do periodo exibido), tambem marca o trecho sem dado
# antes da primeira e depois da ultima observacao, para a linha nao "parar" no branco.
lacunas <- function(data, y, limites = NULL) {
  vazio <- data.frame(inicio = as.Date(character()), fim = as.Date(character()))
  obs <- which(!is.na(y))
  if (!length(obs)) {
    if (is.null(limites) || !length(data)) return(vazio)
    return(data.frame(inicio = as.Date(limites[1]), fim = as.Date(limites[2])))
  }
  saltos <- which(diff(obs) > 1L)
  out <- data.frame(inicio = data[obs[saltos]], fim = data[obs[saltos + 1L]])
  if (!is.null(limites)) {
    ini <- as.Date(limites[1]); fim <- as.Date(limites[2])
    pre <- if (data[obs[1]] > ini) data.frame(inicio = ini, fim = data[obs[1]]) else vazio
    pos <- if (data[obs[length(obs)]] < fim) data.frame(inicio = data[obs[length(obs)]], fim = fim) else vazio
    out <- rbind(pre, out, pos)
  }
  out
}

rotulo_situacao <- function(x) {
  r <- c(completo = "completo", marco_aproximado = "marco aproximado",
         sem_buscas_pareadas = "sem buscas no ciclo")
  ifelse(x %in% names(r), r[as.character(x)], gsub("_", " ", as.character(x)))
}

nome_exibicao <- function(x) ifelse(x == "Espirito Santo", "Espírito Santo", x)

# Escala uma serie para percentual do proprio pico no periodo, para comparar
# curvas de unidades diferentes (casos e indice de buscas) no mesmo eixo.
# Serie sem valor positivo fica como esta.
normalizar_pico <- function(x) {
  m <- suppressWarnings(max(x, na.rm = TRUE))
  if (!is.finite(m) || m <= 0) return(x)
  100 * x / m
}
