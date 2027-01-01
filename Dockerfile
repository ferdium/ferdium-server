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

RUN pnpm build && rm -rf recipes

# ---- RECIPES BUILD STAGE -----------------------------------------------------
FROM node:22.18.0-alpine AS recipes-builder

WORKDIR /recipes

ENV CI=true

ARG RECIPES_REVISION=a0ea0575850c851fb3f6cb620102850bda999bee

RUN apk add --no-cache git

COPY recipes/package.json recipes/pnpm-lock.yaml recipes/.npmrc ./

RUN npm i -gf "pnpm@$(node -p 'require("./package.json").engines.pnpm')" && pnpm -v
RUN pnpm install --frozen-lockfile

COPY recipes/ .

RUN printf '%s\n' "${RECIPES_REVISION}" > .revision && pnpm package

# ---- RUNTIME IMAGE -----------------------------------------------------------
FROM node:24.22.1-alpine

WORKDIR /app

ARG RECIPES_REVISION=a0ea0575850c851fb3f6cb620102850bda999bee

LABEL maintainer="ferdium"
LABEL recipes.revision="${RECIPES_REVISION}"

# TODO: Shouldn't we set 'NODE_ENV=production' when running in production mode?
ENV HOST=0.0.0.0 PORT=3333 DATA_DIR="/data"

RUN apk add --no-cache sqlite-libs curl sqlite

COPY --from=builder /server-build /app
COPY --from=recipes-builder /recipes/all.json /app/build/recipes/all.json
COPY --from=recipes-builder /recipes/archives /app/build/recipes/archives
COPY --from=recipes-builder /recipes/.revision /app/build/recipes/REVISION

RUN ln -s build/recipes /app/recipes
RUN npm i -g @adonisjs/cli

HEALTHCHECK --start-period=5s --interval=30s --retries=5 --timeout=3s CMD curl -sSf http://localhost:${PORT}/health

COPY docker/entrypoint.sh /entrypoint.sh
COPY docker/.env /app/.env

ENTRYPOINT ["/entrypoint.sh"]
