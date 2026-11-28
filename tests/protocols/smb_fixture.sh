#!/usr/bin/env bash
set -euo pipefail
fixture="$1"
port="$2"
user="$(id -un)"
prefix="$(brew --prefix samba)"
mkdir -p "$fixture"/{share/media,share/outside,private,state,cache,lock,pid}
python3 - "$fixture/share/media/fixture.bin" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(bytes(i % 251 for i in range(200_000)))
PY
cat > "$fixture/smb.conf" <<EOF
[global]
  server role = standalone server
  workgroup = WORKGROUP
  netbios name = VIDRANECI
  security = user
  map to guest = Never
  passdb backend = tdbsam
  server min protocol = SMB3_00
  server max protocol = SMB3
  server smb encrypt = required
  interfaces = 127.0.0.1
  bind interfaces only = yes
  smb ports = $port
  private dir = $fixture/private
  state directory = $fixture/state
  cache directory = $fixture/cache
  lock directory = $fixture/lock
  pid directory = $fixture/pid
  log file = $fixture/smb.log
  log level = 2
  disable netbios = yes
  load printers = no
  printing = bsd
  printcap name = /dev/null
[fixture]
  path = $fixture/share
  read only = no
  guest ok = no
  valid users = $user
  follow symlinks = no
  wide links = no
  smb encrypt = required
EOF
sudo "$prefix/bin/testparm" -s "$fixture/smb.conf" >/dev/null
printf '%s\n%s\n' vidrane-ci-only vidrane-ci-only | sudo "$prefix/bin/smbpasswd" -c "$fixture/smb.conf" -s -a "$user"
smbd="$prefix/sbin/samba-dot-org-smbd"
if [[ ! -x "$smbd" ]]; then smbd="$prefix/sbin/smbd"; fi
sudo "$smbd" -s "$fixture/smb.conf" -D
for attempt in {1..60}; do
    if "$prefix/bin/smbclient" -p "$port" -U "$user%vidrane-ci-only" --client-protection=encrypt //127.0.0.1/fixture -c 'ls media/*; get media/fixture.bin /dev/null; mkdir media/probe; rmdir media/probe' >/dev/null 2>&1; then
        exit 0
    fi
    sleep 1
done
echo "Samba fixture did not become ready" >&2
exit 1
