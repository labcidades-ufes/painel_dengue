# Implantação do painel de dengue

O painel é público, sem login, e roda no mesmo servidor do painel do Conecta
Turismo (`painel-conecta-turismo-app`), atrás do mesmo Caddy, em `/dengue/`.

```
DAG painel_dengue (exportacao) ──grava──► volume painel_dengue_dados ◄──lê (somente leitura)── painel-dengue
                                                                                                    ▲
                                                                                  caddy (HTTPS) ──/dengue/
```

Não há senha nem chave: o volume só aceita escrita de dentro do datalake (a DAG
monta o volume pelo Docker da própria máquina), e o app o monta em somente
leitura, sem caminho para o MinIO. A cada execução da DAG, o
`dataviz_painel_dengue.RData` é trocado de forma atômica e o app o relê em até
cinco minutos.

## Passos

1. **Clonar a base** ao lado do compose: `git clone https://github.com/labcidades-ufes/painel_dengue dengue/painel_dengue`.
2. **docker-compose.yml**: aplicar `docker-compose.trecho.yml` (serviço `painel-dengue` e o volume `painel_dengue_dados`, com nome fixo).
3. **Caddyfile**: aplicar `Caddyfile.trecho`.
4. **Subir**: `docker compose up -d --build painel-dengue caddy`. Isso cria o volume.
5. **Rodar a DAG** `painel_dengue` e abrir `https://<domínio>/dengue/`.

Se o volume tiver outro nome (por exemplo, com prefixo do projeto), defina
`PAINEL_DENGUE_VOLUME` no `.env` do datalake. Para conferir:
`docker volume ls | grep painel_dengue`.

Enquanto a DAG não gravar o arquivo, o app usa a cópia de reserva
`dados_painel_bkp.RData`. Se a pasta do volume não existir na exportação, ela só
avisa e segue (o `.RData` continua no MinIO, em `dataviz/painel_dengue/`).
