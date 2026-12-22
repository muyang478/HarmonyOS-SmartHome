FROM node:18-alpine

WORKDIR /app

# 安装依赖（仅生产依赖）
COPY package.json package-lock.json ./
RUN npm ci --production

# 复制源码
COPY server.js ./

EXPOSE 8443

CMD ["node", "server.js"]
