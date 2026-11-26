FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

COPY deps/apt-packages.txt /tmp/apt-packages.txt

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      $(grep -Ev '^[[:space:]]*(#|$)' /tmp/apt-packages.txt) && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb /var/cache/apt/archives/partial/* /var/cache/apt/*.bin /tmp/apt-packages.txt

RUN if getent passwd 1000 >/dev/null; then userdel -r "$(getent passwd 1000 | cut -d: -f1)"; fi && \
    if getent group 1000 >/dev/null; then groupdel "$(getent group 1000 | cut -d: -f1)"; fi && \
    groupadd -g 1000 builder && \
    useradd -m -u 1000 -g 1000 -s /bin/bash builder && \
    mkdir -p /work && \
    chown builder:builder /work

USER builder
WORKDIR /work
