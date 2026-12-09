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
   - a chave entra na imagem de exportação no build (como em `painel_conecta_turismo`); depois de colocá-la, reconstrua `painel_dengue-exportacao`.
6. **Servidor SFTP**: o padrão é `sftp-painel-conecta-turismo`, o mesmo da DAG `painel_conecta_turismo`. Para outro servidor, defina `PAINEL_DENGUE_SFTP_HOST`, `PAINEL_DENGUE_SFTP_PORT` e `PAINEL_DENGUE_SFTP_USER` no `.env` do datalake.
7. Subir: `docker compose up -d --build painel-dengue sftp caddy`.
8. Rodar a DAG `painel_dengue` e abrir `https://<domínio>/dengue/`.

Sem a chave em `.segredos/sftp_key`, o envio falha e a exportação termina com erro (o `.RData` já estará no MinIO).
Enquanto nenhum arquivo chegar, o app usa a cópia de reserva `dados_painel_bkp.RData`.
