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

COR_CASOS <- "#933931"
# Identidade LabCidades: roxo da marca nas buscas; verde-agua da marca escurecido um passo
# nos confirmados (o #32bcae puro tem contraste 2,3:1 com o fundo branco, abaixo de 3:1).
COR_BUSCAS <- "#5f489d"
COR_CONFIRMADOS <- "#1f9a8e"

tema_painel <- bs_theme(
  version = 5, bg = "#f4f6f9", fg = "#1d2321", primary = "#5f489d", secondary = "#6d6e71",
  base_font = "'Ufes Sans', 'Segoe UI', Helvetica, Arial, sans-serif"
)

# ---- Interface -------------------------------------------------------------
ui <- function(request) {
  dados <- obter_dados()
  if (is.null(dados)) {
    return(page_fluid(theme = tema_painel, h4("Dados indisponíveis no momento.")))
  }
  muns <- unique(dados$painel[, c("geocodigo", "municipio")])
  muns <- muns[order(muns$geocodigo != 32L, muns$municipio), ]
  escolhas <- stats::setNames(muns$geocodigo, nome_exibicao(muns$municipio))
  datas <- range(dados$painel$data_inicio_se, na.rm = TRUE)

  page_fluid(
    theme = tema_painel,
    title = "Dengue e buscas no Google — Espírito Santo",
    tags$head(tags$link(rel = "stylesheet", type = "text/css",
                        # versao no endereco: o navegador nao reaproveita um CSS antigo do cache
                        href = paste0("painel.css?v=", as.integer(file.mtime("www/painel.css")))),
              tags$link(rel = "icon", type = "image/svg+xml", href = "simbolo_verde.svg")),

    div(class = "topo",
        div(class = "identidade",
            img(src = "labcidades_marca_branca.png", class = "marca-lab", alt = "LabCidades - Laboratório de Projetos"),
            div(class = "subtitulo", "ESCRITÓRIOS DE DADOS MUNICIPAIS · UFES")),
        div(class = "produto", "DENGUE")),

    div(class = "container-painel",
      div(id = "cartao_externo",
        div(class = "cabecalho",
          div(tags$h6("LabCidades / Escritórios de Dados Municipais"),
              tags$h3("Painel de Monitoramento: Dengue e Buscas no Google")),
          actionLink("info", NULL, icon = icon("circle-question"), class = "btn-info-painel")),

        div(id = "borda_interna",
          div(class = "linha-controles",
            div(class = "pilula", selectInput("mun", "Município", choices = escolhas, selected = 32L)),
            div(class = "pilula larga",
                sliderInput("periodo", "Período", min = datas[1], max = datas[2],
                            value = c(max(datas[1], datas[2] - 365 * 5), datas[2]),
                            timeFormat = "%m/%Y", ticks = FALSE, width = "100%"))),
          div(class = "linha-controles",
            div(class = "pilula", sliderInput("deslocar", "Deslocar buscas (semanas)",
                                              min = -4, max = 8, value = 0, step = 1, ticks = FALSE)),
            div(class = "pilula",
                radioButtons("escala", "Escala do gráfico", inline = TRUE,
                             choices = c("Mesmo eixo (% do pico)" = "normalizado",
                                         "Valores reais (dois eixos)" = "real")),
                checkboxInput("suavizar", "Suavizar (média de 3 semanas)", value = TRUE))),

          uiOutput("indicadores"),

          div(class = "cartao-branco",
            tabsetPanel(id = "abas",
              tabPanel("Gráfico",
                       plotlyOutput("grafico", height = "460px"),
                       uiOutput("nota_lacunas")),
              tabPanel("Ciclos epidêmicos",
                       h5("Ciclos epidêmicos do município", style = "margin-top:10px"),
                       tableOutput("ciclos"),
                       p(class = "nota-painel",
                         "Adiantamento do pico: semanas entre o pico de buscas e o de casos. Valor positivo, as buscas vieram antes; ",
                         "negativo, vieram depois. Não há regra de que as buscas antecedam os casos em todo ciclo.")))),

          div(class = "cartao-branco",
            div(class = "parceria",
                tags$strong("Parceria:"),
                img(src = "logo_secti.jpg", alt = "SECTI"),
                img(src = "logo_ufes.png", alt = "UFES")))),

        uiOutput("rodape")))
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
    conf_bruto <- if ("casos_confirmados" %in% names(d)) d$casos_confirmados else rep(NA_real_, nrow(d))
    confirmados <- if (isTRUE(input$suavizar)) suavizar(conf_bruto) else conf_bruto
    tem_conf <- any(!is.na(confirmados))
    buscas <- if (isTRUE(input$suavizar)) suavizar(d$buscas) else d$buscas
    x_b <- deslocar_buscas(d$data_inicio_se, input$deslocar)
    normalizado <- !identical(input$escala, "real")

    # Faixas cinzas marcam os trechos sem dado da fonte; nada e interpolado.
    faixa <- function(inicio, fim, cor) list(type = "rect", xref = "x", yref = "paper", layer = "below",
      x0 = inicio, x1 = fim, y0 = 0, y1 = 1, fillcolor = cor, line = list(width = 0))
    lim <- range(d$data_inicio_se)
    lc <- lacunas(d$data_inicio_se, d$casos, lim)
    lb <- lacunas(x_b, d$buscas, lim)
    # Cinza: sem casos. Lilas: sem buscas.
    formas <- c(lapply(seq_len(nrow(lc)), function(i) faixa(lc$inicio[i], lc$fim[i], "rgba(120,130,125,0.22)")),
                lapply(seq_len(nrow(lb)), function(i) faixa(lb$inicio[i], lb$fim[i], "rgba(133,94,202,0.14)")))

    if (normalizado) {
      y_casos <- normalizar_pico(casos)
      y_busca <- normalizar_pico(buscas)
      y_conf <- normalizar_pico(confirmados)
    } else {
      y_casos <- casos
      y_busca <- buscas
      y_conf <- confirmados
    }
    p <- plot_ly() |>
      add_trace(x = d$data_inicio_se, y = y_casos, customdata = casos, type = "scatter", mode = "lines",
                name = "Casos notificados", line = list(color = COR_CASOS, width = 2),
                hovertemplate = "%{x|%d/%m/%Y}<br>Notificados: %{customdata:.0f}<extra></extra>") |>
      add_trace(x = x_b, y = y_busca, customdata = buscas, type = "scatter", mode = "lines",
                name = "Buscas", yaxis = if (normalizado) "y" else "y2",
                line = list(color = COR_BUSCAS, width = 2),
                hovertemplate = "%{x|%d/%m/%Y}<br>Buscas: %{customdata:.1f}<extra></extra>")
    if (tem_conf) {
      p <- add_trace(p, x = d$data_inicio_se, y = y_conf, customdata = confirmados, type = "scatter", mode = "lines",
                     name = "Casos confirmados", line = list(color = COR_CONFIRMADOS, width = 2, dash = "dot"),
                     hovertemplate = "%{x|%d/%m/%Y}<br>Confirmados: %{customdata:.0f}<extra></extra>")
    }
    if (normalizado) {
      p <- layout(p, yaxis = list(title = "% do pico no período", rangemode = "tozero", range = c(0, 105),
                         showgrid = FALSE, showline = TRUE, zeroline = FALSE))
    } else {
      p <- layout(p,
        yaxis = list(title = list(text = "Casos por semana"), rangemode = "tozero",
                    showgrid = FALSE, showline = TRUE, zeroline = FALSE),
        yaxis2 = list(title = list(text = "Buscas (índice semanal)", font = list(color = COR_BUSCAS)),
                      overlaying = "y", side = "right", rangemode = "tozero", showgrid = FALSE, showline = TRUE))
    }
    p |>
      layout(font = list(family = "Ufes Sans, Segoe UI, Arial", color = "#1d2321"),
             xaxis = list(tickformat = "%d-%m-%Y", tickangle = -33, showline = TRUE),
             legend = list(orientation = "h", x = 0.01, y = 1.1, bgcolor = "rgba(255,255,255,0)"),
             hovermode = "x unified", margin = list(t = 30), shapes = formas) |>
      config(displaylogo = FALSE)
  })

  output$nota_lacunas <- renderUI({
    d <- serie()
    if (!nrow(d)) return(NULL)
    lim <- range(d$data_inicio_se)
    if (!nrow(lacunas(d$data_inicio_se, d$casos, lim)) && !nrow(lacunas(d$data_inicio_se, d$buscas, lim))) return(NULL)
    p(class = "nota-painel",
      "Em \"% do pico\", cada curva é dividida pelo próprio máximo no período: compara o formato e o momento das ondas, não o tamanho. Passe o mouse para ver os valores reais. ",
      "Faixas lilás: semanas sem buscas (nas buscas municipais, inclui semanas em que o Google não listou nenhum município). Faixas cinzas: semanas sem casos. A Gold de casos deixa a queda de mais de 90% que dura semanas ",
      "e volta como ausente, em vez de mostrar zero, e nada é interpolado nas buscas nem nos casos.")
  })

  output$indicadores <- renderUI({
    d <- serie()
    m <- melhor_defasagem(dados$associacao, geo())
    total <- sum(d$casos, na.rm = TRUE)
    kpi <- function(valor, rotulo) div(class = "kpi", tags$b(valor), tags$span(rotulo))
    layout_columns(
      col_widths = c(4, 4, 4),
      kpi(formatar_inteiro(total), "casos notificados no período"),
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

  observeEvent(input$info, {
    showModal(modalDialog(
      size = "l", easyClose = TRUE, footer = modalButton("Fechar"),
      title = "Dengue e buscas no Google",
      tagList(
        tags$p("O painel compara, por semana epidemiológica (domingo a sábado), os casos de dengue no Espírito Santo, ",
               "no estado e por município, com o interesse de busca pelo tema no Google (Google Trends)."),
        tags$p("Casos notificados (suspeitos) vêm do InfoDengue e do SINAN; casos confirmados, dos microdados da Secretaria da Saúde do ES, ",
               "publicados depois que cada ano fecha (o ano corrente ainda não tem confirmados). ",
               "As buscas são um índice relativo de interesse, não uma contagem de pessoas, ",
               "e o Google mudou a forma de medir em 2016 e 2022."),
        tags$p("A associação entre buscas e casos é descritiva e não mostra causa. Em \"% do pico\", cada curva é dividida pelo próprio ",
               "máximo no período, para comparar o momento e o formato das ondas, não o tamanho."),
        tags$p("Para maiores informações, entre em contato através do e-mail: ead.cidadesinteligentes@ufes.br")
      )
    ))
  })

  output$rodape <- renderUI({
    meta <- dados$meta
    if (is.null(meta)) return(NULL)
    p(class = "rodape-painel",
      paste0("Atualizado em ", meta$gerado_em[1], ". Método: ", meta$metodologia[1], ". ",
             "Fontes: Google Trends (www.google.com/trends); InfoDengue (Fiocruz e FGV EMAp); Ministério da Saúde, Sinan; Secretaria da Saúde do Espírito Santo (microdados de dengue)."))
  })
}

shinyApp(ui, server)
