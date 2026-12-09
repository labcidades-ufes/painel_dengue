# Implantação do painel de dengue

O painel roda no mesmo servidor do painel do Conecta Turismo
(`painel-conecta-turismo-app`), atrás do mesmo Caddy, em `/dengue/`.

```
DAG painel_dengue (exportacao) ──SFTP, rede do Data Lake──► sftp ──grava──► sftp-data/painel_dengue/
                                                                                │ somente leitura
                                  caddy (HTTPS) ──/dengue/──► painel-dengue ◄───┘
```

O app não tem senha nem rota para o MinIO. A cada execução da DAG, o
`dataviz_painel_dengue.RData` chega à pasta e o app o relê em até cinco minutos.

## Passos

1. **Clonar o app** ao lado do compose: `git clone https://github.com/labcidades-ufes/painel_dengue dengue/painel_dengue`.
2. **Chave do usuário SFTP** (no repositório `painel-conecta-turismo-app`):
   ```bash
   mkdir -p sftp-data/painel_dengue
   ssh-keygen -t ed25519 -f ssh-keys/painel_dengue -N "" -C "painel_dengue@sftp"
   ```
3. **docker-compose.yml**: aplicar `docker-compose.trecho.yml` (usuário `painel_dengue::1002`, volumes e o serviço `painel-dengue`). Montar também `permissoes-dengue.sh` em `/etc/sftp.d/` do serviço `sftp`.
4. **Caddyfile**: aplicar `Caddyfile.trecho`.
5. **Segredos da DAG** em `dags/painel_dengue/.segredos/` (fora do git):
   - `sftp_key` = conteúdo de `ssh-keys/painel_dengue`
   - e conferir o host do servidor SFTP: `sftp-painel-conecta-turismo`.
6. **Variáveis do Airflow/.env do datalake**:
   - `PAINEL_DENGUE_SFTP_HOST=sftp-painel-conecta-turismo`
   - `PAINEL_DENGUE_SEGREDOS_HOST_DIR=<caminho absoluto, no host Docker, de dags/painel_dengue/.segredos>`
7. Subir: `docker compose up -d --build painel-dengue sftp caddy`.
8. Rodar a DAG `painel_dengue` e abrir `https://<domínio>/dengue/`.

Sem `PAINEL_DENGUE_SFTP_HOST` a exportação só grava no MinIO e ignora o envio.
Enquanto nenhum arquivo chegar, o app usa a cópia de reserva `dados_painel_bkp.RData`.
