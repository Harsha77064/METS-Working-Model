# Build from the repository root: docker build -f apps/dashboard/Dockerfile .
FROM node:20-alpine AS build
WORKDIR /repo
COPY package.json package-lock.json ./
COPY packages ./packages
COPY apps/dashboard ./apps/dashboard
RUN npm ci --workspace @mets/dashboard --include-workspace-root=false
ARG VITE_API_BASE_URL=http://localhost:8000/api/v1
ENV VITE_API_BASE_URL=$VITE_API_BASE_URL
RUN npm run build -w @mets/dashboard

FROM nginx:1.27-alpine
COPY --from=build /repo/apps/dashboard/dist /usr/share/nginx/html
EXPOSE 80
