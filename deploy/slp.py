#!/usr/bin/env python3
"""Minecraft Server List Ping: python3 slp.py <host> <port>. Prints the status JSON; exits 1 on failure."""
import socket
import sys


def varint(n):
    out = b""
    while True:
        b = n & 0x7F
        n >>= 7
        out += bytes([b | (0x80 if n else 0)])
        if not n:
            return out


def read_varint(sock):
    n = shift = 0
    while True:
        b = sock.recv(1)
        if not b:
            raise ConnectionError("connection closed")
        n |= (b[0] & 0x7F) << shift
        if not b[0] & 0x80:
            return n
        shift += 7
        if shift > 35:
            raise ValueError("varint too long")


def packet(body):
    return varint(len(body)) + body


def status(host, port, timeout=15):
    with socket.create_connection((host, port), timeout=timeout) as s:
        h = host.encode()
        # Handshake (id 0, protocol -1 as unsigned varint, next state 1 = status), then status request.
        s.sendall(packet(b"\x00" + varint(0xFFFFFFFF) + varint(len(h)) + h + port.to_bytes(2, "big") + b"\x01"))
        s.sendall(packet(b"\x00"))
        length = read_varint(s)
        data = b""
        while len(data) < length:
            chunk = s.recv(length - len(data))
            if not chunk:
                raise ConnectionError("short read")
            data += chunk
    i = 1  # skip packet id 0
    n = shift = 0
    while True:  # string length varint
        b = data[i]
        i += 1
        n |= (b & 0x7F) << shift
        shift += 7
        if not b & 0x80:
            break
    return data[i:i + n].decode()


if __name__ == "__main__":
    assert varint(300) == b"\xac\x02" and varint(0xFFFFFFFF) == b"\xff\xff\xff\xff\x0f"
    try:
        print(status(sys.argv[1], int(sys.argv[2])))
    except Exception as e:
        print(f"slp failed: {e!r}", file=sys.stderr)
        sys.exit(1)
