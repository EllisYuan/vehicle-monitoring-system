# Node 构建阶段版本固定；pnpm 版本与仓库 pnpm-lock.yaml 对齐
FROM node:24.11.1-alpine AS build

WORKDIR /workspace
RUN npm install --global pnpm@10.16.1
COPY package.json pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY . .

# 天地图为构建期配置；key 由部署环境注入，不写入镜像仓库或文档
ARG VITE_WMTS_ROAD_URL=""
ARG VITE_WMTS_LABEL_URL=""
ARG VITE_WMTS_KEY=""
ARG VITE_WMTS_ROAD_LAYER="vec"
ARG VITE_WMTS_LABEL_LAYER="cva"
ARG VITE_WMTS_MATRIX_SET="w"
ARG VITE_WMTS_STYLE="default"
ARG VITE_WMTS_FORMAT="tiles"
ARG VITE_WMTS_ATTRIBUTION="天地图 · 国家地理信息公共服务平台"
ENV VITE_WMTS_ROAD_URL=${VITE_WMTS_ROAD_URL} \
    VITE_WMTS_LABEL_URL=${VITE_WMTS_LABEL_URL} \
    VITE_WMTS_KEY=${VITE_WMTS_KEY} \
    VITE_WMTS_ROAD_LAYER=${VITE_WMTS_ROAD_LAYER} \
    VITE_WMTS_LABEL_LAYER=${VITE_WMTS_LABEL_LAYER} \
    VITE_WMTS_MATRIX_SET=${VITE_WMTS_MATRIX_SET} \
    VITE_WMTS_STYLE=${VITE_WMTS_STYLE} \
    VITE_WMTS_FORMAT=${VITE_WMTS_FORMAT} \
    VITE_WMTS_ATTRIBUTION=${VITE_WMTS_ATTRIBUTION}

RUN pnpm build

FROM nginx:1.27.4-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /workspace/dist /usr/share/nginx/html

EXPOSE 80
