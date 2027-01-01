#!/bin/bash
# Connects to real OpenVPN servers on this computer, with keys made for it:
#   OpenVPN/test/test.sh <folder with the client made by build.sh>
# Needs Linux, root, and the packages openvpn, openssl and iproute2.
set -euo pipefail
client=$(cd "$1" && pwd)/client
work=$(mktemp -d)
cd "$work"
room=lw$$
trap 'kill $(jobs -p) 2> /dev/null || true; ip netns del $room 2> /dev/null || true; rm -rf "$work"' EXIT

# The servers live in a room of their own, as if they were far away.
ip netns add $room
ip link add v$$ type veth peer name w$$
ip link set w$$ netns $room
ip addr add 198.18.77.2/24 dev v$$
ip link set v$$ up
ip -n $room addr add 198.18.77.1/24 dev w$$
ip -n $room link set w$$ up
ip -n $room link set lo up

{
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=Made up CA" -keyout ca.key -out ca.crt
  for who in server client; do
    openssl req -newkey rsa:2048 -nodes -subj "/CN=$who" -keyout $who.key -out $who.csr
    printf 'keyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=%sAuth\n' $who > $who.ext
    openssl x509 -req -in $who.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 -extfile $who.ext -out $who.crt
  done
  openvpn --genkey secret ta.key
  openvpn --genkey tls-crypt-v2-server v2.key
  openvpn --tls-crypt-v2 v2.key --genkey tls-crypt-v2-client v2client.key
} 2> make.txt || { cat make.txt; exit 1; }
printf '#!/bin/sh\n{ read -r user; read -r password; } < "$1"\n[ "$user" = made ] && [ "$password" = "up word" ]\n' > check.sh
chmod +x check.sh

# serve <name> <port> <net> <options…>
# Some computers in a cloud have no IPv6. Then the phone gets an address, and nobody answers there.
has_six=
ip -n $room addr add fd00:1::1/64 dev w$$ 2> /dev/null && has_six=yes
serve() {
  local name=$1 port=$2 net=$3; shift 3
  local six=(--push "ifconfig-ipv6 fd00:$net::1000/64 fd00:$net::1")
  [ -z "$has_six" ] || six=(--server-ipv6 fd00:$net::/64)
  ip netns exec $room openvpn --dev tun-$port --dev-type tun --port "$port" --server 10.$net.0.0 255.255.255.0 "${six[@]}" \
    --topology subnet --ca ca.crt --cert server.crt --key server.key --dh none --keepalive 5 20 --duplicate-cn --verb 3 --script-security 2 \
    --push "redirect-gateway def1 ipv6" --push "dhcp-option DNS 10.$net.0.1" --push "route 198.51.100.0 255.255.255.0" "$@" > "$name.log" 2>&1 &
}
serve udp 1194 21 --proto udp
serve tcp 1195 22 --proto tcp-server
serve login 1196 23 --proto udp --auth-user-pass-verify "$work/check.sh" via-file --verify-client-cert none --username-as-common-name
serve crypt 1197 24 --proto udp --tls-crypt ta.key
serve auth 1198 25 --proto udp --tls-auth ta.key 0 --auth SHA512
serve old 1199 26 --proto udp --data-ciphers AES-256-CBC --data-ciphers-fallback AES-256-CBC --tls-version-max 1.2 --auth SHA256
serve press 1200 27 --proto udp --comp-lzo no --allow-compression yes --push "comp-lzo no"
serve v2 1201 28 --proto udp --tls-crypt-v2 v2.key
serve small 1202 29 --proto udp --push "tun-mtu 1400"

# file <port> <proto> <key direction or nothing> -> a file like the ones people have
part() { printf '<%s>\n%s\n</%s>\n' "$1" "$(cat "$2")" "$1"; }
file() {
  printf 'client\ndev tun\nproto %s\nremote 198.18.77.1 %s\nnobind\nremote-cert-tls server\nresolv-retry infinite\n' "$2" "$1"
  part ca ca.crt
}
keys() { part cert client.crt; part key client.key; }
{ file 1194 udp; keys; } > udp.ovpn
{ file 1195 tcp; keys; } > tcp.ovpn
{ file 1196 udp; echo auth-user-pass; } > login.ovpn
{ file 1197 udp; keys; part tls-crypt ta.key; } > crypt.ovpn
{ file 1198 udp; keys; echo 'key-direction 1'; echo 'auth SHA512'; part tls-auth ta.key; } > auth.ovpn
{ file 1199 udp; keys; echo 'cipher AES-256-CBC'; echo 'auth SHA256'; } > old.ovpn
{ file 1200 udp; keys; echo comp-lzo; } > press.ovpn
{ file 1201 udp; keys; part tls-crypt-v2 v2client.key; } > v2.ovpn
{ file 1202 udp; keys; } > small.ovpn
{ file 1194 udp; part cert client.crt; } > nokey.ovpn
{ file 1194 udp | sed 's/remote-cert-tls server/remote-cert-tls client/'; keys; } > wrong.ovpn
echo 'hello' > nothing.ovpn
# The first port is dead, the second one answers.
{ file 1194 udp | sed 's/^remote .*/remote 198.18.77.1 9\nremote 198.18.77.1 1194/'; keys; echo 'server-poll-timeout 3'; } > second.ovpn
sleep 2

pids=()
names=()
# story <name> <file> <user> <password> <inside> <what to do> <what it must say>
story() {
  local name=$1; shift
  ( text=$(timeout 55 "$client" "$1.ovpn" "$2" "$3" "$4" "$5" 2> "$name.err") || true
    if [[ "$text" == $6* ]]; then echo "fine: $name"; else echo "FAILED: $name: $text"; tail -40 "$name.err"; exit 1; fi
    [ -z "${SHOW:-}" ] || echo "$text" ) &
  pids+=($!)
}
story udp udp "" "" 10.21.0.1 once fine
[ -z "$has_six" ] || story six udp "" "" fd00:21::1 once fine
story many udp "" "" 10.21.0.1 many fine
story tcp tcp "" "" 10.22.0.1 once fine
story login login made "up word" 10.23.0.1 once fine
story badlogin login made wrong 10.23.0.1 fatal "ended: AUTH_FAILED"
story crypt crypt "" "" 10.24.0.1 once fine
story auth auth "" "" 10.25.0.1 once fine
story old old "" "" 10.26.0.1 once fine
story press press "" "" 10.27.0.1 once fine
story v2 v2 "" "" 10.28.0.1 once fine
story small small "" "" 10.29.0.1 once fine
story second second "" "" 10.21.0.1 once fine
story pause udp "" "" 10.21.0.1 pause fine
story pausetcp tcp "" "" 10.22.0.1 pause fine
story reconnect udp "" "" 10.21.0.1 reconnect fine
story quick udp "" "" 10.21.0.1 quick fine
story offline udp "" "" 10.21.0.1 offline fine
story nokey nokey "" "" 10.21.0.1 refused refused
story nothing nothing "" "" 10.21.0.1 refused refused
story wrong wrong "" "" 10.21.0.1 fatal "ended: CERT_VERIFY_FAIL"
bad=0
for pid in "${pids[@]}"; do wait "$pid" || bad=1; done
[ -z "${KEEP:-}" ] || { mkdir -p "$KEEP"; cp ./*.err ./*.log "$KEEP"; }
exit $bad
