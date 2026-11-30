# Production image for la-carte: the API (REST + MCP on :8000) and the web app it serves at /app
# (spec 034). Deployed with Dokploy (docs/deploy.md). The build context is the repo root (the web
# app lives in web/); the root .dockerignore lets in only api/ and web/ sources.
#   docker build -f api/Dockerfile -t la-carte-api .
#   docker run -p 8000:8000 -e LA_CARTE_OWNER_EMAIL=... -e LA_CARTE_DB_KEY=... -v la-carte-data:/data la-carte-api
# The SQLCipher binding (sqlcipher3, spec 032a) is a manylinux wheel with SQLCipher and its crypto
# statically linked: no system package needed.

# --- web: build the Svelte app into /web/dist (spec 034; never committed) ---
# NODE_MAJOR must match web/.node-version (checked below): bump both together.
ARG NODE_MAJOR=26
FROM node:${NODE_MAJOR}-trixie-slim AS web
ARG NODE_MAJOR
WORKDIR /web
# Dependencies first (cached layer), then the sources.
COPY web/package.json web/package-lock.json web/.node-version ./
RUN test "$(node -p 'process.versions.node.split(".")[0]')" = "$(tr -d 'v \n' < .node-version | cut -d. -f1)" \
 || { echo "node:${NODE_MAJOR} does not match web/.node-version ($(cat .node-version))" >&2; exit 1; }
RUN --mount=type=cache,target=/root/.npm npm ci --no-audit --no-fund
COPY web/ ./
RUN npm run build

# --- build: resolve the locked dependencies into /app/.venv ---
FROM ghcr.io/astral-sh/uv:0.11-python3.13-trixie-slim AS build
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
WORKDIR /app
# Dependencies first (cached layer), then the project itself.
COPY api/pyproject.toml api/uv.lock api/.python-version ./
RUN --mount=type=cache,target=/root/.cache/uv uv sync --frozen --no-dev --no-install-project
COPY api/README.md ./
COPY api/src ./src
RUN --mount=type=cache,target=/root/.cache/uv uv sync --frozen --no-dev --no-editable

# --- runtime: same Python, no uv, no Node, non-root ---
FROM python:3.13-slim-trixie
RUN useradd --system --uid 10001 --no-create-home lacarte \
 && mkdir /data && chown lacarte:lacarte /data
COPY --from=build --chown=lacarte:lacarte /app/.venv /app/.venv
# Only the build output: no node_modules, no sources. Root-owned and read-only, so a compromised API
# process can't rewrite the JS it serves.
COPY --from=web --chown=root:root /web/dist /app/web
RUN chmod -R a-w /app/web
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    LA_CARTE_DATABASE_URL=sqlite:////data/la-carte.db \
    LA_CARTE_HOST=0.0.0.0 \
    LA_CARTE_PORT=8000 \
    LA_CARTE_WEB_DIR=/app/web \
    FORWARDED_ALLOW_IPS=*
# FORWARDED_ALLOW_IPS: trust X-Forwarded-* from the reverse proxy (Traefik). Safe because the port
# is only reachable on the Docker network, never published on the host in production.
USER lacarte
VOLUME /data
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)"]
CMD ["la-carte-api"]
