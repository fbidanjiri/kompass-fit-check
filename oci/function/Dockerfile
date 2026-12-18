# Build for the function shape's CPU: docker build --platform linux/amd64 (default shape) or linux/arm64.
# Add --provenance=false --sbom=false: OCI Functions expects a plain image, not an index with attestations.
FROM node:20-slim
WORKDIR /function
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY func.js ./
ENV NODE_ENV=production
CMD ["node", "func.js"]
