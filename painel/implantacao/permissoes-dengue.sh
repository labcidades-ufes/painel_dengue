#!/bin/sh
# Dá ao usuario SFTP painel_dengue (UID 1002) permissao de escrita na pasta de
# upload. Monte em /etc/sftp.d/permissoes-dengue.sh no servico sftp.
chown 1002:1002 /home/painel_dengue/upload
