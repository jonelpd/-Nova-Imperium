FROM python:3.12-slim-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1
WORKDIR /app
COPY backend/requirements.txt backend/requirements.txt
COPY deploy/requirements.txt deploy/requirements.txt
RUN pip install --no-cache-dir -r deploy/requirements.txt && groupadd --system nova && useradd --system --gid nova --create-home --home-dir /home/nova nova
COPY backend/ backend/
WORKDIR /app/backend
USER nova
EXPOSE 8080
CMD ["gunicorn","--bind","0.0.0.0:8080","--workers","1","--threads","2","--worker-class","gthread","--timeout","30","--graceful-timeout","20","--max-requests","1000","--max-requests-jitter","100","--error-logfile","-","api:application"]
