FROM node:22-slim

WORKDIR /app

COPY sdk-runner/package*.json ./
RUN npm install --omit=dev

COPY sdk-runner/run-sdk-scan.js ./

ENV AGENT_BASE_URL=http://private-agent-api
ENV SDK_AGENT=refunds
ENV SDK_MODE=deep
ENV SDK_CONCURRENCY=3
ENV SDK_MAX_TURNS=10

CMD ["node", "run-sdk-scan.js"]
