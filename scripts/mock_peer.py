#!/usr/bin/env python3
"""Minimal TCP mock peer for testing Drunken Goddess Reflux 1v1 glass sync."""

import argparse
import json
import random
import socket
import struct
import sys
import threading
import time


def send_frame(sock: socket.socket, obj: dict) -> None:
    payload = json.dumps(obj, separators=(",", ":")).encode("utf-8")
    header = struct.pack("<I", len(payload))
    sock.sendall(header + payload)


def recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("Peer closed connection")
        buf.extend(chunk)
    return bytes(buf)


def recv_frame(sock: socket.socket) -> dict:
    header = recv_exact(sock, 4)
    (length,) = struct.unpack("<I", header)
    if length == 0 or length > 65536:
        raise ValueError(f"Invalid frame length: {length}")
    payload = recv_exact(sock, length)
    return json.loads(payload.decode("utf-8"))


def main() -> int:
    ap = argparse.ArgumentParser(description="Mock peer for Drunken Goddess Reflux 1v1 TCP bridge.")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=27420)
    ap.add_argument("--auto-pick", choices=["1", "2", "3", "random"], default=None,
                    help="Automatically send ACTION_SELECT_GLASS when ROUND_GLASSES arrives.")
    ap.add_argument("--selftest", action="store_true",
                    help="Send a test ACTION_SELECT_GLASS, wait for 1 inbound message, and exit.")
    ap.add_argument("--timeout", type=float, default=5.0, help="Timeout in seconds for --selftest.")
    args = ap.parse_args()

    print(f"[mock_peer] Connecting to {args.host}:{args.port}...")
    sock = socket.create_connection((args.host, args.port), timeout=args.timeout if args.selftest else 10.0)
    sock.settimeout(args.timeout if args.selftest else None)
    print("[mock_peer] Connected.")

    if args.selftest:
        send_frame(sock, {"type": "ACTION_SELECT_GLASS", "index": 2})
        print("[mock_peer] Sent ACTION_SELECT_GLASS index=2")
        msg = recv_frame(sock)
        print(f"[mock_peer] Received frame: {msg}")
        sock.close()
        return 0

    stop = threading.Event()
    state = {"board_count": 3, "claimed_by_player": None}

    def available_glasses() -> list[int]:
        return [i for i in range(1, state["board_count"] + 1) if i != state["claimed_by_player"]]

    def reader() -> None:
        while not stop.is_set():
            try:
                msg = recv_frame(sock)
            except Exception as exc:
                print(f"\n[mock_peer] Reader stopped: {exc}")
                stop.set()
                return
            print(f"\n[mock_peer] <- {json.dumps(msg)}")
            mtype = msg.get("type")
            if mtype == "ROUND_GLASSES":
                state["board_count"] = max(1, len(msg.get("glasses") or []))
                state["claimed_by_player"] = None
            elif mtype == "ACTION_SELECT_GLASS":
                state["claimed_by_player"] = msg.get("index")
                avail = available_glasses()
                if args.auto_pick and avail:
                    if args.auto_pick == "random":
                        pick = random.choice(avail)
                    else:
                        desired = int(args.auto_pick)
                        pick = desired if desired in avail else avail[0]
                    send_frame(sock, {"type": "ACTION_SELECT_GLASS", "index": pick})
                    print(f"[mock_peer] -> auto-picked ACTION_SELECT_GLASS index={pick} (available={avail})")
                elif not args.auto_pick:
                    print(f"[mock_peer] Player took #{state['claimed_by_player']}. Available for Femme Soule: {avail}")
            if not args.auto_pick:
                print("pick [1/2/3/p(ing)/q(uit)]> ", end="", flush=True)

    t = threading.Thread(target=reader, daemon=True)
    t.start()

    try:
        if args.auto_pick:
            print(f"[mock_peer] Auto-pick mode active ({args.auto_pick}). Press Ctrl+C to quit.")
            while not stop.is_set():
                time.sleep(0.2)
        else:
            print("Type 1, 2, or 3 to pick Femme Soule's glass, 'p' to ping, or 'q' to quit.")
            while not stop.is_set():
                print("pick [1/2/3/p(ing)/q(uit)]> ", end="", flush=True)
                line = sys.stdin.readline()
                if not line:
                    break
                cmd = line.strip().lower()
                if cmd in ("q", "quit", "exit"):
                    break
                elif cmd in ("1", "2", "3"):
                    idx = int(cmd)
                    if idx == state["claimed_by_player"]:
                        print(f"[mock_peer] Glass #{idx} is already claimed by Player. Pick one of {available_glasses()}.")
                        continue
                    send_frame(sock, {"type": "ACTION_SELECT_GLASS", "index": idx})
                    print(f"[mock_peer] -> sent ACTION_SELECT_GLASS index={idx}")
                elif cmd in ("p", "ping"):
                    send_frame(sock, {"type": "PING", "ts": int(time.time())})
                    print("[mock_peer] -> sent PING")
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        sock.close()
        print("\n[mock_peer] Closed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
