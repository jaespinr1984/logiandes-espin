# Una sola imagen para los 5 servicios; docker-compose elige cuál ejecutar con "command".
FROM python:3.12-slim
WORKDIR /app
ENV PYTHONUNBUFFERED=1
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
