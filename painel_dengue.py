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


# O painel publico roda na mesma maquina e le o volume Docker abaixo em somente
# leitura. A exportacao grava o .RData nele; nao ha senha nem chave. O nome do
# volume e fixo (declarado com name: no docker-compose do painel).
VOLUME_PAINEL = os.getenv('PAINEL_DENGUE_VOLUME', 'painel_dengue_dados')
mounts_painel = [Mount(source=VOLUME_PAINEL, target='/publicado', type='volume')]


def etapa(task_id, etapa_nome, horas=1, mounts=None):
    return DockerOperator(
        task_id=task_id,
        image=f'painel_dengue-{etapa_nome}:latest',
        api_version='auto',
        auto_remove='success',
        docker_url='unix://var/run/docker.sock',
        network_mode=docker_network,
        mount_tmp_dir=False,
        execution_timeout=timedelta(hours=horas),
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
    exportacao = etapa('exportacao', 'exportacao', mounts=mounts_painel)

    processamento >> exportacao
