FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    curl \
    ffmpeg \
    r-base \
    r-cran-jsonlite \
    r-cran-ggplot2 \
    r-cran-readxl \
    r-cran-psych \
    && Rscript -e "install.packages('moments', repos='https://cloud.r-project.org')" \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

RUN mkdir -p /app/app/data_lake /models

WORKDIR /app/app

EXPOSE 8001

# Single worker is intentional: DuckDB uses a single-writer file lock.
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8001", "--workers", "1"]
