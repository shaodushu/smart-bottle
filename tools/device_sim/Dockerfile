FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

ARG PIP_INDEX_URL=https://pypi.org/simple
COPY requirements.txt ./
RUN pip install --no-cache-dir --index-url "$PIP_INDEX_URL" -r requirements.txt

COPY sb_sim ./sb_sim

ENTRYPOINT ["python", "-m", "sb_sim"]
CMD ["run", "--device-id", "sim-dock-01", "--model", "desk-dock-s3", "--firmware", "1.0.0", "--mqtt-host", "mosquitto", "--mqtt-port", "1883", "--mqtt-username", "device", "--heartbeat-interval", "10", "--download-base-url", "http://backend:8080", "--exit-after-upgrade"]
