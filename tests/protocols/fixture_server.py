"""Ephemeral loopback SSH/SFTP server; no access outside its temporary sandbox."""
import errno
import os
import pathlib
import socket
import sys
import threading
import time

import paramiko

base = pathlib.Path(sys.argv[1]).resolve()
base.mkdir(parents=True, exist_ok=True)
sandbox = base / "sandbox"
media = sandbox / "media"
media.mkdir(parents=True, exist_ok=True)
outside = sandbox / "outside"
outside.mkdir(exist_ok=True)
(media / "fixture.bin").write_bytes(bytes(i % 251 for i in range(200_000)))
(media / "outside-link").symlink_to(outside, target_is_directory=True)

def real_path(path):
    target = (sandbox / path.lstrip("/")).resolve()
    if target != sandbox and sandbox not in target.parents:
        raise OSError(errno.EACCES, "outside fixture")
    return target

def status(error):
    return paramiko.SFTPServer.convert_errno(error.errno or errno.EIO)

class Auth(paramiko.ServerInterface):
    def check_auth_password(self, username, password):
        return (paramiko.AUTH_SUCCESSFUL if (username, password) == ("fixture", "fixture-only")
                else paramiko.AUTH_FAILED)

    def get_allowed_auths(self, username):
        return "password"

    def check_channel_request(self, kind, chanid):
        return (paramiko.OPEN_SUCCEEDED if kind == "session"
                else paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED)

class FixtureHandle(paramiko.SFTPHandle):
    def stat(self):
        try:
            return paramiko.SFTPAttributes.from_stat(os.fstat(self.readfile.fileno()))
        except OSError as error:
            return status(error)

class FixtureSFTP(paramiko.SFTPServerInterface):
    def canonicalize(self, path):
        try:
            relative = real_path(path).relative_to(sandbox)
            return "/" + relative.as_posix() if relative.parts else "/"
        except OSError:
            return "/outside-fixture"

    def list_folder(self, path):
        try:
            rows = []
            for child in real_path(path).iterdir():
                attr = paramiko.SFTPAttributes.from_stat(child.lstat(), filename=child.name)
                rows.append(attr)
            return rows
        except OSError as error:
            return status(error)

    def stat(self, path):
        try:
            return paramiko.SFTPAttributes.from_stat(real_path(path).stat())
        except OSError as error:
            return status(error)

    def lstat(self, path):
        return self.stat(path)

    def open(self, path, flags, attr):
        try:
            fd = os.open(real_path(path), flags, 0o600)
            mode = "r+b" if flags & os.O_RDWR else "wb" if flags & os.O_WRONLY else "rb"
            file = os.fdopen(fd, mode)
            handle = FixtureHandle(flags)
            handle.readfile = file
            handle.writefile = file
            return handle
        except OSError as error:
            return status(error)

    def mkdir(self, path, attr):
        try:
            real_path(path).mkdir()
            return paramiko.SFTP_OK
        except OSError as error:
            return status(error)

    def rmdir(self, path):
        try:
            real_path(path).rmdir()
            return paramiko.SFTP_OK
        except OSError as error:
            return status(error)

    def remove(self, path):
        try:
            real_path(path).unlink()
            return paramiko.SFTP_OK
        except OSError as error:
            return status(error)

key = paramiko.ECDSAKey.generate()
wrong_key = paramiko.ECDSAKey.generate()
for name, item in [("host.pub", key), ("wrong.pub", wrong_key)]:
    (base / name).write_text(f"{item.get_name()} {item.get_base64()}\n", encoding="ascii")

def serve(sock):
    transport = paramiko.Transport(sock)
    try:
        transport.add_server_key(key)
        transport.set_subsystem_handler("sftp", paramiko.SFTPServer, FixtureSFTP)
        transport.start_server(server=Auth())
        while transport.is_active():
            time.sleep(0.1)
    except (EOFError, OSError, paramiko.SSHException):
        pass
    finally:
        transport.close()

with socket.socket() as listener:
    listener.bind(("127.0.0.1", 0))
    listener.listen(8)
    (base / "port").write_text(str(listener.getsockname()[1]), encoding="ascii")
    while True:
        connection, _ = listener.accept()
        threading.Thread(target=serve, args=(connection,), daemon=True).start()
