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
# scripts/index-repo.ts), and the last index that built successfully. When the
# embedding provider fails, the build reuses that index instead of failing the
# deploy. `docker builder prune` clears both; the next build then finds the
# rejections again, which is slow.
# A failed index still ends this step without an error, so Docker would cache
# the empty result and reuse it for every build with the same files. The deploy
# workflow sets INDEX_BUILD_ID to the commit SHA, so each deploy indexes again.
ARG INDEX_BUILD_ID
RUN --mount=type=secret,id=OPENAI_API_KEY,env=OPENAI_API_KEY \
    --mount=type=cache,id=ai-tools-embedding-rejections,target=/var/cache/embedding-rejections \
    echo "Index build: ${INDEX_BUILD_ID:-unset}"; \
    if [ -n "$OPENAI_API_KEY" ]; then \
      cache=/var/cache/embedding-rejections; \
      if EMBEDDING_REJECTED_CACHE="$cache/rejected-chunks.json" bun scripts/index-repo.ts; then \
        { cp data/index.json "$cache/last-good-index.json.tmp" && mv "$cache/last-good-index.json.tmp" "$cache/last-good-index.json"; } || \
          echo "WARNING: could not update the cached index" >&2; \
      elif mkdir -p data && cp "$cache/last-good-index.json" data/index.json 2>/dev/null; then \
        echo "WARNING: repository indexing failed; using the last good index from the build cache" >&2; \
      else \
        echo "WARNING: repository indexing failed and no cached index exists; /chat returns 503 until a build indexes successfully" >&2; \
      fi; \
      bun scripts/index-browser.ts || echo "WARNING: browser indexing failed; the browser chat has no index" >&2; \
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
