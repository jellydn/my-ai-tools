FROM oven/bun:1 AS build
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY package.json bun.lock ./
COPY packages/ ./packages/
RUN bun install --frozen-lockfile
COPY . .
ARG GITHUB_REPOSITORY=jellydn/my-ai-tools
ARG GITHUB_SOURCE_REF=main
ENV GITHUB_REPOSITORY=${GITHUB_REPOSITORY} GITHUB_SOURCE_REF=${GITHUB_SOURCE_REF}
# The cache mount stays on the Dokku host between builds. It holds the chunks
# the free embedding provider rejected, so later builds skip them (see
# scripts/index-repo.ts). `docker builder prune` clears it; the next build then
# finds the rejections again, which is slow.
RUN --mount=type=secret,id=OPENAI_API_KEY,env=OPENAI_API_KEY \
    --mount=type=cache,id=ai-tools-embedding-rejections,target=/var/cache/embedding-rejections \
    if [ -n "$OPENAI_API_KEY" ]; then \
      EMBEDDING_REJECTED_CACHE=/var/cache/embedding-rejections/rejected-chunks.json bun scripts/index-repo.ts && \
      bun scripts/index-browser.ts; \
    fi
# index-browser.ts is the only consumer. The running bot embeds through the API.
# A frozen install still unpacks every ONNX and sharp platform binary, and that
# extract filled the Dokku disk.
RUN rm -rf \
    node_modules/@huggingface \
    node_modules/onnxruntime-node \
    node_modules/onnxruntime-web \
    node_modules/sharp \
    node_modules/@img

FROM oven/bun:1-slim
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build --chown=bun:bun /app /app
RUN mkdir -p /var/lib/my-ai-bot /tmp/my-ai-bot && chown bun:bun /var/lib/my-ai-bot /tmp/my-ai-bot
ENV NODE_ENV=production BOT_DATA_DIR=/var/lib/my-ai-bot BOT_WORKSPACE_ROOT=/tmp/my-ai-bot
USER bun
VOLUME ["/var/lib/my-ai-bot"]
EXPOSE 3000
CMD ["bun", "run", "server.ts"]
