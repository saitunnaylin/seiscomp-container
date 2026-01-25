# Dockerfile for scautopick service
ARG BASE_IMAGE=seiscomp-base:latest
FROM --platform=linux/amd64 ${BASE_IMAGE}

WORKDIR /opt/seiscomp

# Environment variables
ENV SC7_DB_HOST=db
ENV SC7_DB_PORT=5432
ENV SC7_DB_NAME=seiscomp
ENV SEISCOMP_ROOT=/opt/seiscomp
ENV SC7_SERVICE=scautopick
ENV SC7_MESSAGING_HOST=scmaster
ENV SC7_MESSAGING_QUEUE=production

# Copy common entrypoint script
COPY scripts/entrypoint-common.sh /usr/local/bin/entrypoint-common.sh
RUN chmod +x /usr/local/bin/entrypoint-common.sh

# Copy module-specific entrypoint
COPY entrypoints/scautopick-entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

CMD ["/usr/local/bin/entrypoint.sh"]
