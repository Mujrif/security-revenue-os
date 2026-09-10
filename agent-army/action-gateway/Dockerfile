FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN useradd \
    --create-home \
    --uid 10003 \
    actionuser

WORKDIR /app

COPY requirements.txt .

RUN pip install \
    --no-cache-dir \
    -r requirements.txt

COPY server.py .

USER actionuser

CMD ["uvicorn", "server:app", "--host", "0.0.0.0", "--port", "8790"]
