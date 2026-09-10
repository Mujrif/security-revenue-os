FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV PIP_NO_CACHE_DIR=1

RUN useradd \
    --create-home \
    --uid 10002 \
    routeruser

WORKDIR /app

COPY requirements.txt .

RUN pip install \
    --no-cache-dir \
    -r requirements.txt

COPY server.py .

USER routeruser

CMD ["uvicorn", "server:app", "--host", "0.0.0.0", "--port", "8780"]
