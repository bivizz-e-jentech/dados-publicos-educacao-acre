FROM python:3.12-slim

WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

# bsdtar: extrai os .rar publicados pelo Inep (resultados do Saeb 2023)
RUN apt-get update && apt-get install -y --no-install-recommends libarchive-tools \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY coletores/ coletores/
COPY orquestracao/ orquestracao/
COPY sql/ sql/

CMD ["python", "-m", "orquestracao.executar"]
