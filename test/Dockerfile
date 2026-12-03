# A stand-in for CT 147, where test/ct.sh runs deploy/remote-setup.sh and the three services of a built release. There is no
# systemd in a container: systemctl is a stub.
FROM debian:12
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl && rm -rf /var/lib/apt/lists/*
RUN printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/systemctl && chmod 755 /usr/local/bin/systemctl && mkdir -p /etc/systemd/system
