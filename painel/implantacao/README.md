# Implantação do painel de dengue

Implantação própria e independente: esta pasta sobe o app Shiny e o Caddy (HTTPS)
sem tocar em nenhum outro repositório. O painel é público, sem login e sem
credenciais.

```
DAG painel_dengue (exportacao) ──grava──► volume painel_dengue_dados ◄──lê (somente leitura)── painel-dengue
                                                                                                    ▲
                                                                                  caddy (HTTPS) ────┘
```

O volume só aceita escrita de dentro do datalake (a DAG o monta pelo Docker da
própria máquina) e o app o monta em somente leitura, sem caminho para o MinIO. A
cada execução da DAG, o `dataviz_painel_dengue.RData` é trocado de forma atômica
e o app o relê em até cinco minutos.

## Passos (na máquina do datalake)

1. Clonar a base: `git clone https://github.com/labcidades-ufes/painel_dengue`.
2. Entrar em `painel_dengue/painel/implantacao/` e copiar `.env.example` para `.env`, ajustando `PAINEL_DENGUE_DOMINIO`.
3. Subir: `docker compose up -d --build` (isso também cria o volume `painel_dengue_dados`).
4. Rodar a DAG `painel_dengue` e abrir `https://<domínio>/`.

Para testar sem domínio, deixe `PAINEL_DENGUE_DOMINIO=localhost` e abra
`https://localhost/` (o navegador avisa sobre o certificado local).

## Observações

- Se as portas 80/443 já estiverem ocupadas na máquina (por exemplo, por outro Caddy), troque `CADDY_HTTP_PORT` e `CADDY_HTTPS_PORT` no `.env`. O certificado HTTPS público exige que o domínio chegue pela porta 80/443, então, nesse caso, a saída é um domínio próprio em outra máquina ou um proxy único combinado com quem administra o servidor.
- Se o volume tiver outro nome (por exemplo, com prefixo do projeto), defina `PAINEL_DENGUE_VOLUME` no `.env` do datalake. Para conferir: `docker volume ls | grep painel_dengue`.
- Enquanto a DAG não gravar o arquivo, o app usa a cópia de reserva `dados_painel_bkp.RData`. Se a pasta do volume não existir na exportação, ela só avisa e segue (o `.RData` continua no MinIO, em `dataviz/painel_dengue/`).
