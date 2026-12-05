# One image for the client, the censor and the VPN server.
FROM alpine:3.22
RUN apk add --no-cache bash curl iproute2 iptables openssh tcpdump tinyproxy wireguard-tools \
    openssl
COPY censor.sh server.sh client.sh /usr/local/bin/
