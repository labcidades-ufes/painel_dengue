from datetime import datetime, timedelta
from airflow import DAG
from airflow.providers.docker.operators.docker import DockerOperator
from docker.types import Mount
import os

default_args = {
    'owner': 'airflow',
    'depends_on_past': False,
    'start_date': datetime(2024, 1, 1),
    'retries': 1,
    'retry_delay': timedelta(minutes=5),
}

docker_network = os.getenv('DOCKER_NETWORK')


# Envio do .RData ao servidor do painel (SFTP). A pasta .segredos/ guarda a chave
# privada (sftp_key) e fica fora do git. O caminho precisa ser o do HOST Docker,
# porque o DockerOperator monta a pasta pelo socket do Docker.
segredos_host = os.getenv('PAINEL_DENGUE_SEGREDOS_HOST_DIR')
sftp_env = {
    'SFTP_HOST': os.getenv('PAINEL_DENGUE_SFTP_HOST', ''),
    'SFTP_PORT': os.getenv('PAINEL_DENGUE_SFTP_PORT', '22'),
    'SFTP_USER': os.getenv('PAINEL_DENGUE_SFTP_USER', 'painel_dengue'),
    'SFTP_KEY_PATH': '/app/.segredos/sftp_key',
}
segredos_mounts = (
    [Mount(source=segredos_host, target='/app/.segredos', type='bind', read_only=True)]
    if segredos_host else []
)


def etapa(task_id, etapa_nome, horas=1, environment=None, mounts=None):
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
        mounts=mounts or [],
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
    exportacao = etapa('exportacao', 'exportacao', environment=sftp_env, mounts=segredos_mounts)

    processamento >> exportacao
