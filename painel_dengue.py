from datetime import datetime, timedelta
from airflow import DAG
from airflow.providers.docker.operators.docker import DockerOperator
import os

default_args = {
    'owner': 'airflow',
    'depends_on_past': False,
    'start_date': datetime(2024, 1, 1),
    'retries': 1,
    'retry_delay': timedelta(minutes=5),
}

docker_network = os.getenv('DOCKER_NETWORK')


# Envio do .RData ao servidor do painel por SFTP, como em painel_conecta_turismo:
# o servidor e o do painel na mesma maquina, alcancado pelo nome do container na
# rede Docker do Airflow. A chave fica em .segredos/ (fora do git) e entra na
# imagem de exportacao no build.
sftp_env = {
    'SFTP_HOST': os.getenv('PAINEL_DENGUE_SFTP_HOST', 'sftp-painel-conecta-turismo'),
    'SFTP_PORT': os.getenv('PAINEL_DENGUE_SFTP_PORT', '22'),
    'SFTP_USER': os.getenv('PAINEL_DENGUE_SFTP_USER', 'painel_dengue'),
}


def etapa(task_id, etapa_nome, horas=1, environment=None):
    return DockerOperator(
        task_id=task_id,
        image=f'painel_dengue-{etapa_nome}:latest',
        api_version='auto',
        auto_remove='success',
        docker_url='unix://var/run/docker.sock',
        network_mode=docker_network,
        mount_tmp_dir=False,
        execution_timeout=timedelta(hours=horas),
        environment=environment or {},
    )


with DAG(
    'painel_dengue',
    default_args=default_args,
    description='Cruza as Golds de buscas (base_dengue_trends) e casos (base_dengue_casos) e gera o arquivo do painel',
    schedule=None,
    catchup=False,
    max_active_runs=1,
    tags=['painel_dengue', 'dengue', 'gold', 'exportacao'],
) as dag:

    # Sem sensores: as DAGs de origem rodam em calendarios diferentes (diario e
    # semanal) e o sensor compara datas logicas iguais. O painel le sempre a
    # copia plana mais recente de cada Gold; dispare-o depois das duas bases.
    processamento = etapa('processamento', 'processamento')
    exportacao = etapa('exportacao', 'exportacao', environment=sftp_env)

    processamento >> exportacao
