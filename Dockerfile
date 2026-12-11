# syntax=docker/dockerfile:1

# === Stage 1: Install target-architecture dumb-init ===
FROM dhi.io/node:26-alpine-dev@sha256:61a7547b392a0961c8094f23a909e75dccb670fc06bd5e01a5887c3c36a32c78 AS dumb-init
RUN apk add --no-cache dumb-init

# === Stage 2: Install dependencies and build assets natively on host arch ===
FROM --platform=$BUILDPLATFORM dhi.io/node:26-alpine-dev@sha256:61a7547b392a0961c8094f23a909e75dccb670fc06bd5e01a5887c3c36a32c78 AS builder

WORKDIR /usr/src/app

# Install Dependencies (cache mount avoids re-downloading tarballs across builds)
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci

# Copy App Code, build platform-independent assets, and prune dev dependencies
COPY . .
RUN npm run build && rm -f views/input.css views/app.js && npm prune --omit=dev

# === Stage 3: Create minimal runtime image ===
FROM dhi.io/node:26-alpine@sha256:0ca3d0b6df7c59b6b3145673df12fde368efddc98a412f6ec515b97184409576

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
