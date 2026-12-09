FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive container=docker

RUN apt-get update && apt-get install -y --no-install-recommends \
      systemd systemd-sysv openssh-server sudo python3 ca-certificates curl iproute2 \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /root/.ssh && chmod 700 /root/.ssh \
    && systemctl enable ssh

STOPSIGNAL SIGRTMIN+3
EXPOSE 22 8080
CMD ["/sbin/init"]
