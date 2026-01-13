# Use the base image with SeisComP pre-installed
# IMPORTANT: Build the base image first with: docker-compose build base
# Use --platform to ensure we use the local image, not pull from Docker Hub
ARG BASE_IMAGE=seiscomp-base:latest
FROM --platform=linux/amd64 ${BASE_IMAGE}

WORKDIR /opt/seiscomp

# Environment variables
ENV SC7_DB_HOST=db
ENV SC7_DB_PORT=5432
ENV SC7_DB_USER=seiscomp
ENV SC7_DB_PASS=seiscomp
ENV SC7_DB_NAME=seiscomp
ENV USE_GSM=1
ENV GSM_PACKAGES=seiscomp
ENV SEISCOMP_ROOT=/opt/seiscomp
ENV PYTHON3=/usr/bin/python3
ENV PYTHON=/usr/bin/python3

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

CMD ["/usr/local/bin/entrypoint.sh"]