# Image Kestra du groupe Justice : l'image officielle + un environnement Python
# avec les dépendances du script d'ingestion et dbt-bigquery.
# Les flows lancent ces outils directement dans le conteneur Kestra (task runner « Process »),
# donc rien d'autre n'est à installer sur la machine.
ARG KESTRA_VERSION=latest
FROM kestra/kestra:${KESTRA_VERSION}

USER root

# Environnement séparé de celui de Kestra, pour éviter tout conflit de versions
COPY orchestration/scripts/requirements.txt /tmp/requirements-ingest.txt
COPY dbt/requirements.txt /tmp/requirements-dbt.txt
# uv (déjà présent dans l'image Kestra) crée l'environnement et installe les paquets
RUN uv venv /opt/pipeline-venv \
    && uv pip install --no-cache --python /opt/pipeline-venv/bin/python \
        -r /tmp/requirements-ingest.txt \
        -r /tmp/requirements-dbt.txt \
    && /opt/pipeline-venv/bin/dbt --version

ENV PATH="/opt/pipeline-venv/bin:${PATH}"
