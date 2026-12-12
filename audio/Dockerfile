# Imagen del detector acústico para Cloud Run (sin probar todavía).
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg libsndfile1 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY audio_core.py integrations.py audio_service.py ./
COPY models/audio_rf.joblib models/audio_rf.joblib
ENV STORE=firestore PORT=8080
CMD exec uvicorn audio_service:app --host 0.0.0.0 --port ${PORT}
