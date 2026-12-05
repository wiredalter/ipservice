# syntax=docker/dockerfile:1

# === Stage 1: Install target-architecture dumb-init ===
FROM dhi.io/node:26-alpine-dev@sha256:51010031c9526a10022806ec5813ff626a81f658fcfba88e554376211df791f0 AS dumb-init
RUN apk add --no-cache dumb-init

# === Stage 2: Install dependencies and build assets natively on host arch ===
FROM --platform=$BUILDPLATFORM dhi.io/node:26-alpine-dev@sha256:51010031c9526a10022806ec5813ff626a81f658fcfba88e554376211df791f0 AS builder

WORKDIR /usr/src/app

# Install Dependencies (cache mount avoids re-downloading tarballs across builds)
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci

# Copy App Code, build platform-independent assets, and prune dev dependencies
COPY . .
RUN npm run build && rm -f views/input.css views/app.js && npm prune --omit=dev

# === Stage 3: Create minimal runtime image ===
FROM dhi.io/node:26-alpine@sha256:0602b71a3821bebcf3b4e621a977b970275eaf9f455ae25229ee18c95c33d975

ENV NODE_ENV=production

WORKDIR /app

# Copy target-arch dumb-init from Stage 1
COPY --from=dumb-init /usr/bin/dumb-init /usr/bin/dumb-init

# Copy production dependencies and app files in separate layers
COPY --from=builder --chown=node:node /usr/src/app/node_modules ./node_modules
COPY --from=builder --chown=node:node /usr/src/app/package.json /usr/src/app/server.js ./
COPY --from=builder --chown=node:node /usr/src/app/src ./src
COPY --from=builder --chown=node:node /usr/src/app/views ./views
COPY --from=builder --chown=node:node /usr/src/app/public ./public

# Expose Port 4040 (IP Echo Service)
EXPOSE 4040

# Healthcheck
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD ["node", "-e", "fetch('http://127.0.0.1:4040/health').then(res => process.exit(res.ok ? 0 : 1)).catch(() => process.exit(1))"]

# Start with dumb-init for proper signal handling
CMD ["dumb-init", "node", "server.js"]
