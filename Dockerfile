FROM node:24.22.1-alpine AS builder

WORKDIR /server-build

RUN apk add --no-cache python3 make gcc g++ libc-dev sqlite-dev

ENV CI=true

COPY package*.json ./
COPY .npmrc ./
COPY pnpm-workspace.yaml ./
COPY patches ./patches

RUN npm i -gf "pnpm@$(node -p 'require("./package.json").engines.pnpm')" && pnpm -v
RUN pnpm install --config.build-from-source=sqlite --config.sqlite=/usr/local

COPY . .

RUN pnpm build

# ---- RUNTIME IMAGE ----------------------------------------------------------
FROM node:24.22.1-alpine

WORKDIR /app
LABEL maintainer="ferdium"

ENV HOST=0.0.0.0 PORT=3333 DATA_DIR="/data" NODE_ENV=production

RUN apk add --no-cache sqlite-libs curl sqlite git

COPY --from=builder /server-build /app

RUN npm i -g "pnpm@$(node -p 'require("./package.json").engines.pnpm')"
RUN mkdir -p /data /app/build/recipes \
 && ln -sfn /tmp/ferdium-server /app/tmp \
 && ln -sfn /tmp/ferdium-server /app/build/tmp \
 && mkdir -p /tmp/ferdium-server/uploads /tmp/ferdium-server/recipe /tmp/ferdium-server/sessions \
 && chown node:node /data /app/build/recipes /tmp/ferdium-server

HEALTHCHECK --start-period=5s --interval=30s --retries=5 --timeout=3s CMD curl -sSf http://localhost:${PORT}/health

COPY docker/entrypoint.sh /entrypoint.sh
COPY docker/.env /app/.env

USER node

ENTRYPOINT ["/entrypoint.sh"]
