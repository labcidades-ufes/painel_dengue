# Painel (app Shiny) de painel_dengue

Aplicativo Shiny que compara, por semana epidemiológica, as buscas por dengue no Google com os casos no Espírito Santo, no estado e por município. Segue o desenho do painel ICETUR: o app só lê um arquivo agregado e desenha; o cálculo fica na base `painel_dengue` do datalake.

## Requisitos

R 4.2 ou superior (usa `|>`) e os pacotes `shiny`, `bslib` e `plotly`.

```r
install.packages(c("shiny", "bslib", "plotly"))
shiny::runApp()
```

## Dados

O arquivo `dataviz_painel_dengue.RData` é gerado pela etapa de exportação de `painel_dengue` e publicado em URL pública. Objetos: `painel`, `associacao`, `qualidade`, `ciclos`, `metadados_painel`.

| Variável de ambiente | Padrão | Uso |
| --- | --- | --- |
| `PAINEL_DENGUE_DADOS_URL` | vazio | Endereço (ou `file://`) do `.RData`. Vazio usa a cópia local. |
| `PAINEL_DENGUE_RECARGA_HORAS` | `6` | Intervalo mínimo entre recargas. |

Se a fonte falhar na inicialização, o app usa `dados_painel_bkp.RData` (dados reais do rascunho, de 25/11/2026). Se uma recarga falhar, mantém a última versão. Sessões abertas mantêm a versão com que começaram.

## Painel

Seleção de município, período por slider, deslocamento das buscas em semanas, suavização por média de 3 semanas, indicadores (casos, melhor defasagem, correlação de Spearman) e tabela de ciclos epidêmicos. Casos e buscas aparecem no mesmo gráfico. A escala padrão é "% do pico", com um único eixo, para comparar o formato e o momento das ondas; a opção "valores reais" usa dois eixos verticais, um para cada série. Trechos sem dado da fonte ficam marcados em cinza e nada é interpolado.

## Rascunho em HTML

`rascunho/painel.html` é a versão estática usada para comparar o visual. Abra no navegador: ela traz dados sintéticos de demonstração e não depende de nenhum arquivo. Os dados reais aparecem só no app Shiny.

## Testes

`Rscript tests/teste_funcoes.R`.
