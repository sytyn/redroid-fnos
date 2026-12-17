FROM node:16-bullseye AS node16

FROM node:20-bookworm-slim

RUN if [ -f /etc/apt/sources.list.d/debian.sources ]; then \
      sed -i 's|deb.debian.org|mirrors.ustc.edu.cn|g; s|security.debian.org|mirrors.ustc.edu.cn|g' /etc/apt/sources.list.d/debian.sources; \
    fi \
 && apt-get -o Acquire::ForceIPv4=true update \
 && apt-get -o Acquire::ForceIPv4=true install -y --no-install-recommends \
      adb ca-certificates tini libstdc++6 iproute2 util-linux \
 && rm -rf /var/lib/apt/lists/*

# ws-scrcpy 运行时用 Node 16（node-pty 0.10 的 ABI）
COPY --from=node16 /usr/local/bin/node /opt/node16/node

WORKDIR /app
COPY index.js ./
COPY public ./public
COPY fake-wifi-setup.sh ./
COPY wss /wss

ENV NODE_ENV=production
ENTRYPOINT ["/usr/bin/tini","--"]
CMD ["node","index.js"]
