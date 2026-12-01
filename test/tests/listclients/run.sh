#!/bin/bash
set -e

[ -n "${DEBUG+x}" ] && set -x

OVPN_DATA="ovpn-listclients-data"
CLIENT="listclients-client"
IMG="kylemanna/openvpn"
SERV_IP="$(ip -4 -o addr show scope global  | awk '{print $4}' | sed -e 's:/.*::' | head -n1)"

#
# Initialize openvpn configuration and pki.
#
docker volume create --name $OVPN_DATA
docker run --rm -v $OVPN_DATA:/etc/openvpn $IMG ovpn_genconfig -u udp://$SERV_IP
docker run --rm -v $OVPN_DATA:/etc/openvpn -e "EASYRSA_BATCH=1" -e "EASYRSA_REQ_CN=Travis-CI Test CA" $IMG ovpn_initpki nopass

# Register clean-up function
function finish {
    docker volume rm -f $OVPN_DATA
}
trap finish EXIT

#
# Generate a client certificate and check that ovpn_listclients reports it
# as VALID.
#
docker run --rm -v $OVPN_DATA:/etc/openvpn -e "EASYRSA_BATCH=1" $IMG easyrsa build-client-full $CLIENT nopass

docker run --rm -v $OVPN_DATA:/etc/openvpn $IMG ovpn_listclients | grep -E "^${CLIENT},.*,VALID$" || {
    echo "Client '$CLIENT' not reported as VALID by ovpn_listclients." >&2
    exit 2
}

#
# The server certificate (OVPN_CN) must not be listed as a client.
#
if docker run --rm -v $OVPN_DATA:/etc/openvpn $IMG ovpn_listclients | grep -q "^${SERV_IP},"; then
    echo "Server certificate '$SERV_IP' is listed as a client." >&2
    exit 2
fi

#
# The temporary CA/CRL check file must not be left behind in the PKI dir.
#
if docker run --rm -v $OVPN_DATA:/etc/openvpn $IMG bash -c 'ls "$EASYRSA_PKI"/.cacheck.*' 2>/dev/null; then
    echo "Temporary CA/CRL check file was left behind in the PKI directory." >&2
    exit 2
fi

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
