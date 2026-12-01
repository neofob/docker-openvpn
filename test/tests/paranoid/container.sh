#!/bin/bash
set -e

SERV_IP=$(ip -4 -o addr show scope global  | awk '{print $4}' | sed -e 's:/.*::' | head -n1)

#
# Generate a simple configuration, returns nonzero on error
#
ovpn_genconfig -u udp://$SERV_IP 2>/dev/null

export EASYRSA_BATCH=1
export EASYRSA_REQ_CN="Travis-CI Test CA"

#
# Initialize the certificate PKI state, returns nonzero on error
#
ovpn_initpki nopass 2>/dev/null

#
# Test back-up
#
ovpn_copy_server_files

# No stray 'ccd' directory may be created in the current working directory
[ ! -d ccd ] || { echo "ovpn_copy_server_files created a stray 'ccd' directory in $(pwd)" >&2; exit 1; }

# If the ccd directory is missing from the data dir, the backup must
# still contain one (and the failure, if any, must be loud).
rm -rf /etc/openvpn/ccd
ovpn_copy_server_files /tmp/backup-noccd
[ -d /tmp/backup-noccd/ccd ] || { echo "backup is missing the ccd directory" >&2; exit 1; }

#
# Test ovpn_getclient_all with no clients: it must stay silent and
# succeed instead of erroring on the unexpanded issued/*.crt glob.
#
rc=0
out=$(ovpn_getclient_all 2>&1) || rc=$?
if [ $rc -ne 0 ] || [ -n "$out" ]; then
    echo "ovpn_getclient_all with no clients failed (rc=$rc) or printed: $out" >&2
    exit 1
fi

#
# ovpn_listclients with an empty issued/ directory must print only the
# CSV header, not a garbage line for the unexpanded glob.
#
SCRATCH=/tmp/listclients-empty
mkdir -p "$SCRATCH/issued"
cp /etc/openvpn/pki/ca.crt "$SCRATCH/"
out=$(EASYRSA_PKI="$SCRATCH" ovpn_listclients 2>&1) || { echo "$out" >&2; exit 1; }
[ "$out" = "name,begin,end,status" ] || {
    echo "ovpn_listclients with empty issued/ must print only the header, got:" >&2
    echo "$out" >&2
    exit 1
}
