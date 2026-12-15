# painel_dengue

Base do datalake que cruza a Gold de buscas (`base_dengue_trends`) com a Gold de casos (`base_dengue_casos`) e entrega o arquivo que alimenta o painel Shiny de dengue. Não coleta dados e não recalcula buscas nem casos.

## Estrutura

```
painel_dengue/
├── painel_dengue.py          # DAG: processamento >> exportacao
├── processamento/            # Dockerfile, processamento.R, metodologia_painel.R, municipios_ibge.csv
├── exportacao/               # Dockerfile, exportacao.R
├── tests/test_painel.R       # testes das funções puras (sem MinIO)
└── painel/                   # app Shiny: app.R, Dockerfile, implantacao/ (volume + Caddy)
```

## Etapas

| Etapa | Lê | Grava |
|---|---|---|
| Processamento | `gold/base_dengue_trends/trends_serie_historica_*` e `trends_serie_municipal_*` (opcional); `gold/base_dengue_casos/casos_semanal_*` | `gold/painel_dengue/{painel_semanal, associacao_defasagem, qualidade, ciclos_epidemicos}_<AAAAMMDD>.parquet` |
| Exportação | Gold de `painel_dengue` | `dataviz/painel_dengue/dataviz_painel_dengue.RData` e `dataviz/painel_dengue/csv/painel_dengue_<tabela>.csv` |

O app Shiny (pasta `painel/`) só lê o `.RData`; todo o cálculo fica nas etapas acima. A pasta `painel/` não segue o padrão `<etapa>/` das DAGs e não é uma etapa do Airflow: é publicada pelo container descrito em `painel/implantacao/README.md`.

## Metodologia (`buscas_casos_semanal_v1`)

- Semana epidemiológica de domingo a sábado; a semana 1 contém 4 de janeiro.
- Buscas estaduais: soma dos sete dias do índice reconstruído da Gold estadual; semana com dia ausente fica sem valor, nunca zero.
- Buscas municipais: valor da Gold municipal no sábado, que já acumula sete dias.
- Associação: correlação de Spearman entre buscas na semana t e casos na semana t+k, de -8 a +12 semanas. Defasagem positiva significa que as buscas antecedem os casos.
- Mínimo de 52 pares para o recorte completo e 30 por ano epidemiológico.
- Ciclos epidêmicos: marcos A, B, C e D (subida a 10% e 50% do pico, pico e queda) sobre a curva suavizada, para casos e buscas, com o adiantamento das buscas em semanas.
- Os níveis do Google não são comparáveis entre regimes (2011_2015, 2016_2021, 2022_atual); a coluna `regime_google` acompanha o painel.
- O painel mostra três linhas: buscas, casos notificados (`casos`) e casos confirmados (`casos_confirmados`, da Sesa-ES via `base_dengue_casos`). Os confirmados só existem para anos já fechados e publicados pela Sesa; a associação e os ciclos usam os notificados.
- A associação é descritiva e não mostra causa.

## Execução

DAG sem agenda (`schedule=None`) e sem sensores: dispare depois que as duas bases tiverem publicado suas Golds. O processamento lê sempre a cópia plana mais recente de cada uma.

```
docker build --build-arg BASE_IMAGE=utils-r_duckdb:4.6.1-1 -t painel_dengue-processamento:latest -f dags/painel_dengue/processamento/Dockerfile .
docker build --build-arg BASE_IMAGE=utils-r_duckdb:4.6.1-1 -t painel_dengue-exportacao:latest -f dags/painel_dengue/exportacao/Dockerfile .
```

Testes: `Rscript tests/test_painel.R` dentro de `painel_dengue/`.
