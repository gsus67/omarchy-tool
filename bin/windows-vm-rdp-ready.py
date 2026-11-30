"""Check whether the local Windows VM accepts RDP negotiation."""

import socket


def rdp_ready():
    # TPKT + X.224 Connection Request + RDP_NEG_REQ (TLS or CredSSP).
    request = bytes.fromhex("03 00 00 13 0e e0 00 00 00 00 00 01 00 08 00 03 00 00 00")
    try:
        with socket.create_connection(("127.0.0.1", 3389)) as connection, connection.makefile("rb") as response:
            connection.sendall(request)
            header = response.read(4)
            if len(header) != 4 or header[:2] != b"\x03\x00":
                return False
            length = int.from_bytes(header[2:], "big")
            if length not in (11, 19):
                return False
            confirm = response.read(length - 4)
    except OSError:
        return False

    # X.224 Connection Confirm, destination reference 0, class 0.
    if (len(confirm) != length - 4 or confirm[0] != length - 5
            or confirm[1:4] != b"\xd0\x00\x00" or confirm[6] != 0):
        return False
    if length == 11:
        return True
    # When present, negotiation must succeed with Standard RDP, TLS or CredSSP.
    return (confirm[7] == 2 and confirm[9:11] == b"\x08\x00"
            and int.from_bytes(confirm[11:], "little") in (0, 1, 2))


if __name__ == "__main__":
    raise SystemExit(0 if rdp_ready() else 1)
