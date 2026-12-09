library(shiny)
library(bslib)
library(plotly)

source("funcoes.R", local = TRUE)

# ---- Dados -----------------------------------------------------------------
# Arquivo agregado publicado pela exportacao de painel_dengue. Sem URL
# configurada, ou se a fonte falhar, o app usa a copia local de reserva.
url_dados <- Sys.getenv("PAINEL_DENGUE_DADOS_URL", "")
recarga_horas <- suppressWarnings(as.numeric(Sys.getenv("PAINEL_DENGUE_RECARGA_HORAS", "6")))
if (is.na(recarga_horas) || recarga_horas <= 0) recarga_horas <- 6
arquivo_reserva <- "dados_painel_bkp.RData"

carregar_arquivo <- function(caminho) {
  env <- new.env()
  tryCatch({
    load(caminho, envir = env)
    if (!validar_dados(env)) stop("objetos esperados ausentes")
    painel <- get("painel", envir = env)
    painel$data_inicio_se <- as.Date(painel$data_inicio_se)
    ciclos <- get("ciclos", envir = env)
    list(painel = painel, associacao = get("associacao", envir = env), ciclos = ciclos,
         meta = if (exists("metadados_painel", envir = env)) get("metadados_painel", envir = env) else NULL)
  }, error = function(e) {
    message("[painel_dengue] arquivo invalido (", caminho, "): ", conditionMessage(e))
    NULL
  })
}

carregar_remoto <- function() {
  if (!nzchar(url_dados)) return(NULL)
  tmp <- tempfile(fileext = ".RData")
  on.exit(unlink(tmp), add = TRUE)
  ok <- tryCatch({
    utils::download.file(url_dados, tmp, mode = "wb", quiet = TRUE)
    TRUE
  }, error = function(e) {
    message("[painel_dengue] falha ao baixar ", url_dados, ": ", conditionMessage(e))
    FALSE
  }, warning = function(w) {
    message("[painel_dengue] aviso ao baixar ", url_dados, ": ", conditionMessage(w))
    FALSE
  })
  if (!ok) return(NULL)
  carregar_arquivo(tmp)
}

estado_dados <- new.env()
estado_dados$dados <- NULL
estado_dados$carregado_em <- as.POSIXct(0, origin = "1970-01-01")

obter_dados <- function() {
  vencido <- difftime(Sys.time(), estado_dados$carregado_em, units = "hours") >= recarga_horas
  if (is.null(estado_dados$dados) || vencido) {
    novo <- carregar_remoto()
    if (is.null(novo) && is.null(estado_dados$dados)) novo <- carregar_arquivo(arquivo_reserva)
    if (!is.null(novo)) estado_dados$dados <- novo
    estado_dados$carregado_em <- Sys.time()
  }
  estado_dados$dados
}

COR_CASOS <- "#b4470f"
COR_BUSCAS <- "#1f5fbf"

# ---- Interface -------------------------------------------------------------
ui <- function(request) {
  dados <- obter_dados()
  req_ok <- !is.null(dados)
  if (!req_ok) {
    return(page_fluid(theme = bs_theme(version = 5), h4("Dados indisponíveis no momento.")))
  }
  muns <- unique(dados$painel[, c("geocodigo", "municipio")])
  muns <- muns[order(muns$geocodigo != 32L, muns$municipio), ]
  escolhas <- stats::setNames(muns$geocodigo, nome_exibicao(muns$municipio))
  datas <- range(dados$painel$data_inicio_se, na.rm = TRUE)

  page_fluid(
    theme = bs_theme(version = 5, bg = "#ffffff", fg = "#1d2321"),
    tags$head(tags$style(HTML(".kpi{border:1px solid #dfe3df;border-radius:10px;padding:10px 14px}
      .kpi b{display:block;font-size:20px}.kpi span{color:#66706b;font-size:12px}"))),
    h4("Dengue e buscas no Google — Espírito Santo"),
    p(class = "text-muted",
      "Semanas epidemiológicas (domingo a sábado). A associação é descritiva e não mostra causa."),
    layout_columns(
      col_widths = c(3, 4, 5),
      selectInput("mun", "Município", choices = escolhas, selected = 32L),
      sliderInput("deslocar", "Deslocar buscas (semanas)", min = -4, max = 8, value = 0, step = 1),
      div(
        radioButtons("escala", "Escala do gráfico", inline = TRUE,
                     choices = c("Mesmo eixo (% do pico)" = "normalizado", "Valores reais (dois eixos)" = "real")),
        checkboxInput("suavizar", "Suavizar (média de 3 semanas)", value = TRUE)
      )
    ),
    plotlyOutput("grafico", height = "520px"),
    uiOutput("nota_lacunas"),
    sliderInput("periodo", NULL, min = datas[1], max = datas[2], value = c(max(datas[1], datas[2] - 365 * 5), datas[2]),
                timeFormat = "%m/%Y", width = "100%"),
    uiOutput("indicadores"),
    h5("Ciclos epidêmicos do município"),
    tableOutput("ciclos"),
    p(class = "text-muted", style = "font-size:12px",
      "Adiantamento do pico: semanas entre o pico de buscas e o de casos. Valor positivo, as buscas vieram antes; ",
      "negativo, vieram depois. Não há regra de que as buscas antecedam os casos em todo ciclo."),
    uiOutput("rodape")
  )
}

# ---- Servidor --------------------------------------------------------------
server <- function(input, output, session) {
  dados <- obter_dados()   # a sessao mantem a versao com que comecou
  geo <- reactive(as.integer(input$mun))

  serie <- reactive({
    req(input$periodo)
    recortar(dados$painel, geo(), input$periodo[1], input$periodo[2])
  })

  output$grafico <- renderPlotly({
    d <- serie()
    validate(need(nrow(d) > 0, "Sem dados para este município e período."))
    casos <- if (isTRUE(input$suavizar)) suavizar(d$casos) else d$casos
    buscas <- if (isTRUE(input$suavizar)) suavizar(d$buscas) else d$buscas
    x_b <- deslocar_buscas(d$data_inicio_se, input$deslocar)
    normalizado <- !identical(input$escala, "real")

    # Faixas cinzas marcam os trechos sem dado da fonte; nada e interpolado.
    faixa <- function(inicio, fim) list(type = "rect", xref = "x", yref = "paper", layer = "below",
      x0 = inicio, x1 = fim, y0 = 0, y1 = 1, fillcolor = "rgba(120,130,125,0.18)", line = list(width = 0))
    lc <- lacunas(d$data_inicio_se, d$casos)
    lb <- lacunas(x_b, d$buscas)
    formas <- c(lapply(seq_len(nrow(lc)), function(i) faixa(lc$inicio[i], lc$fim[i])),
                lapply(seq_len(nrow(lb)), function(i) faixa(lb$inicio[i], lb$fim[i])))

    if (normalizado) {
      y_casos <- normalizar_pico(casos)
      y_busca <- normalizar_pico(buscas)
    } else {
      y_casos <- casos
      y_busca <- buscas
    }
    p <- plot_ly() |>
      add_trace(x = d$data_inicio_se, y = y_casos, customdata = casos, type = "scatter", mode = "lines",
                name = "Casos", line = list(color = COR_CASOS, width = 2),
                hovertemplate = "%{x|%d/%m/%Y}<br>Casos: %{customdata:.0f}<extra></extra>") |>
      add_trace(x = x_b, y = y_busca, customdata = buscas, type = "scatter", mode = "lines",
                name = "Buscas", yaxis = if (normalizado) "y" else "y2",
                line = list(color = COR_BUSCAS, width = 2),
                hovertemplate = "%{x|%d/%m/%Y}<br>Buscas: %{customdata:.1f}<extra></extra>")
    if (normalizado) {
      p <- layout(p, yaxis = list(title = "% do pico no período", rangemode = "tozero", range = c(0, 105)))
    } else {
      p <- layout(p,
        yaxis = list(title = list(text = "Casos por semana", font = list(color = COR_CASOS)), rangemode = "tozero"),
        yaxis2 = list(title = list(text = "Buscas (índice semanal)", font = list(color = COR_BUSCAS)),
                      overlaying = "y", side = "right", rangemode = "tozero", showgrid = FALSE))
    }
    p |>
      layout(legend = list(orientation = "h", y = 1.08), hovermode = "x unified",
             margin = list(t = 30), shapes = formas) |>
      config(displaylogo = FALSE)
  })

  output$nota_lacunas <- renderUI({
    d <- serie()
    if (!nrow(d)) return(NULL)
    if (!nrow(lacunas(d$data_inicio_se, d$casos)) && !nrow(lacunas(d$data_inicio_se, d$buscas))) return(NULL)
    p(class = "text-muted", style = "font-size:12px",
      "Em \"% do pico\", cada curva é dividida pelo próprio máximo no período: compara o formato e o momento das ondas, não o tamanho. Passe o mouse para ver os valores reais. ",
      "Faixas cinzas: semanas sem dado da fonte. A Gold de casos deixa a queda de mais de 90% que dura semanas ",
      "e volta como ausente, em vez de mostrar zero, e nada é interpolado nas buscas nem nos casos.")
  })

  output$indicadores <- renderUI({
    d <- serie()
    m <- melhor_defasagem(dados$associacao, geo())
    total <- sum(d$casos, na.rm = TRUE)
    kpi <- function(valor, rotulo) div(class = "kpi", tags$b(valor), tags$span(rotulo))
    layout_columns(
      col_widths = c(4, 4, 4),
      kpi(formatar_inteiro(total), "casos no período"),
      kpi(if (is.null(m)) "sem estimativa" else paste(m$defasagem, "semanas"),
          "melhor defasagem (positiva: buscas antecedem os casos)"),
      kpi(if (is.null(m)) "—" else formatar_decimal(m$rho, 2), "correlação de Spearman na melhor defasagem")
    )
  })

  output$ciclos <- renderTable({
    cc <- dados$ciclos[dados$ciclos$geocodigo == geo(), , drop = FALSE]
    validate(need(nrow(cc) > 0, "Sem ciclos identificados."))
    data.frame(
      Ciclo = cc$ciclo, `Ano do pico` = cc$ano_epi_pico,
      `Pico de casos (suavizado)` = if ("pico_casos_suavizado" %in% names(cc)) formatar_inteiro(cc$pico_casos_suavizado) else NA,
      `Adiantamento do pico (semanas)` = if ("adiantamento_C_semanas" %in% names(cc)) cc$adiantamento_C_semanas else NA,
      `Situação` = rotulo_situacao(cc$situacao), check.names = FALSE
    )
  }, na = "—")

  output$rodape <- renderUI({
    meta <- dados$meta
    if (is.null(meta)) return(NULL)
    p(class = "text-muted", style = "font-size:12px",
      paste0("Atualizado em ", meta$gerado_em[1], ". Método: ", meta$metodologia[1], "."))
  })
}

shinyApp(ui, server)
