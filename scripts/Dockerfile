FROM node:26-slim
RUN apt-get update && apt-get install -y --no-install-recommends git curl ca-certificates ripgrep jq procps \
 && rm -rf /var/lib/apt/lists/*
RUN npm i -g openclaw@2026.12.2 && npm cache clean --force
ENV OLLAMA_API_KEY=ollama-local HOME=/home/node
USER node
WORKDIR /home/node
EXPOSE 18789
CMD ["openclaw","gateway","run"]
