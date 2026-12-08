FROM python:3.12-slim-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1
WORKDIR /app
COPY backend/requirements.txt backend/requirements.txt
COPY deploy/requirements.txt deploy/requirements.txt
RUN pip install --no-cache-dir -r deploy/requirements.txt && groupadd --system nova && useradd --system --gid nova --no-create-home nova
COPY backend/ backend/
WORKDIR /app/backend
USER nova
CMD ["python","-u","worker.py"]
