#!/bin/bash
set -e

[ -n "${DEBUG+x}" ] && set -x

OVPN_BIND="ovpn-bindmount"
IMG="kylemanna/openvpn"
SERV_IP="$(ip -4 -o addr show scope global  | awk '{print $4}' | sed -e 's:/.*::' | head -n1)"
HOST_DIR="$(mktemp -d)"

#
# A bind-mounted /etc/openvpn hides the image contents at that path,
# including the update-resolv-conf script that openvpn.conf references
# as up/down script. The server must still start in that case.
#
function finish {
    docker rm -f $OVPN_BIND >/dev/null 2>&1 || true
    # The container runs as root, so the files it leaves behind in the
    # bind mount may not be removable by a non-root test runner. Clean
    # the contents as root (in a throw-away container), then remove the
    # now-empty directory from the host.
    if [ -n "$(ls -A "$HOST_DIR" 2>/dev/null)" ]; then
        docker run --rm -v "$HOST_DIR":/data $IMG sh -c 'rm -rf /data/*' 2>/dev/null || true
    fi
    rm -rf "$HOST_DIR" 2>/dev/null || true
}
trap finish EXIT

docker run --rm -v $HOST_DIR:/etc/openvpn $IMG ovpn_genconfig -u udp://$SERV_IP
docker run --rm -v $HOST_DIR:/etc/openvpn -e "EASYRSA_BATCH=1" -e "EASYRSA_REQ_CN=Travis-CI Test CA" $IMG ovpn_initpki nopass

# sanity: the bind mount really does hide the script from the image
if [ -f "$HOST_DIR/update-resolv-conf" ]; then
    echo "Unexpected: update-resolv-conf already present in bind mount" >&2
    exit 2
fi

docker run -d --name $OVPN_BIND --cap-add NET_ADMIN -v $HOST_DIR:/etc/openvpn $IMG

up=
for i in $(seq 15); do
    logs="$(docker logs $OVPN_BIND 2>&1)"
    if grep -q 'Options error' <<< "$logs"; then
        echo "Server failed to start with bind-mounted /etc/openvpn:" >&2
        tail -5 <<< "$logs" >&2
        exit 2
    fi
    if grep -q 'Initialization Sequence Completed' <<< "$logs"; then
        up=1
        break
    fi
    sleep 1
done

[ -n "$up" ] || { docker logs $OVPN_BIND 2>&1 | tail -20 >&2; exit 2; }

#
# Celebrate
#
cat <<EOF
 ___________
< it worked >
 -----------
        \   ^__^
         \  (oo)\_______
            (__)\       )\/\
                ||----w |
                ||     ||
EOF
