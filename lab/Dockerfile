# One image for the client, the censor and the VPN server.
FROM alpine:3.22
RUN apk add --no-cache bash curl ethtool iproute2 iptables openssh tcpdump tinyproxy wireguard-tools \
    openssl openvpn python3 py3-scikit-learn
COPY censor.sh server.sh client.sh real-packets.sh /usr/local/bin/
