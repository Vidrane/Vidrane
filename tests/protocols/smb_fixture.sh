#!/usr/bin/env bash
set -euo pipefail
fixture="$1"
port="$2"
user="$(id -un)"
prefix="$(brew --prefix samba)"
mkdir -p "$fixture"/{share/media,share/outside,private,state,cache,lock,pid}
# Use the runner account's POSIX ownership, not inherited host ACLs.
chmod -RN "$fixture/share"
chmod u+rwx "$fixture/share" "$fixture/share/media" "$fixture/share/outside"
chmod 700 "$fixture" "$fixture/private"
test -w "$fixture/share/media"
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
  idmap config * : backend = tdb
  idmap config * : range = 100000-199999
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
  force user = $user
  nt acl support = no
  # BSD/macOS filesystems may not implement the atomic no-replace rename
  # used by recent Samba's temporary-name mkdir path. This is fixture-only.
  vfs mkdir use tmp name = no
  follow symlinks = no
  wide links = no
  smb encrypt = required
EOF
sudo "$prefix/bin/testparm" -s "$fixture/smb.conf" >/dev/null
printf '%s\n%s\n' vidrane-ci-only vidrane-ci-only | sudo "$prefix/bin/smbpasswd" -c "$fixture/smb.conf" -s -a "$user"
smbd="$prefix/sbin/samba-dot-org-smbd"
if [[ ! -x "$smbd" ]]; then smbd="$prefix/sbin/smbd"; fi
sudo "$smbd" -s "$fixture/smb.conf" -D
client=("$prefix/bin/smbclient" -s "$fixture/smb.conf" -p "$port" -U "$user%vidrane-ci-only" --client-protection=encrypt //127.0.0.1/fixture)
ready=false
for attempt in {1..60}; do
    if "${client[@]}" -c 'ls media/*' >/dev/null 2>&1; then
        ready=true
        break
    fi
    sleep 1
done
test "$ready" = true
# smbclient can return success for a compound command with an earlier error.
# Verify the actual filesystem effects independently, never just exit status.
"${client[@]}" -c "get media/fixture.bin $fixture/probe.bin"
cmp "$fixture/share/media/fixture.bin" "$fixture/probe.bin"
"${client[@]}" -c 'mkdir media/probe' || exit 1
if ! test -d "$fixture/share/media/probe"; then
    echo "Samba did not create the probe directory" >&2
    exit 1
fi
"${client[@]}" -c 'rmdir media/probe' || exit 1
test ! -e "$fixture/share/media/probe"
