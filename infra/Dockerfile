# syntax=docker/dockerfile:1.7

FROM python:3.12-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        libpq-dev \
    && rm -rf /var/lib/apt/lists/*

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:${PATH}"

COPY backend/pyproject.toml /build/backend/pyproject.toml
COPY backend/app /build/backend/app

RUN pip install --upgrade pip \
    && pip install --no-cache-dir /build/backend


FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:${PATH}" \
    ENVIRONMENT="production" \
    WEB_CONCURRENCY="2" \
    RUN_MIGRATIONS="true"

# Runtime libs only (PostgreSQL libpq + ca-certificates; no compilers or shells beyond /bin/sh)
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        libpq5 \
        tini \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system --gid 10001 plategrid \
    && useradd --system --uid 10001 --gid 10001 --home-dir /app --shell /usr/sbin/nologin plategrid

WORKDIR /app/backend

COPY --from=builder --chown=plategrid:plategrid /opt/venv /opt/venv
COPY --chown=plategrid:plategrid backend/alembic.ini /app/backend/alembic.ini
COPY --chown=plategrid:plategrid backend/alembic /app/backend/alembic
COPY --chown=plategrid:plategrid backend/app /app/backend/app
COPY --chown=plategrid:plategrid backend/pyproject.toml /app/backend/pyproject.toml
COPY --chown=plategrid:plategrid web_guest /app/web_guest
COPY --chown=plategrid:plategrid infra/docker-entrypoint.sh /app/infra/docker-entrypoint.sh

RUN chmod 0555 /app/infra/docker-entrypoint.sh \
    && chown -R plategrid:plategrid /app

USER 10001:10001

EXPOSE 8000

HEALTHCHECK --interval=15s --timeout=5s --start-period=20s --retries=4 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/readyz', timeout=4)"]

ENTRYPOINT ["/usr/bin/tini", "--", "/app/infra/docker-entrypoint.sh"]
