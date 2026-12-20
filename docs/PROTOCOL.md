# 1v1 Multiplayer Protocol Draft

## Design Principles

- **Host-Authoritative:** The Host is the single source of truth for round initialization, RNG outcomes, deck shuffling, and drink/glass assignments.
- **Mirror-Perspective:** Both peers play from the standard local player seat. A remote player's actions are injected locally as Femme Soule's actions on the receiving peer.
- **Transport-Agnostic:** Messages are carried over a length-prefixed frame stream (`dg_net.dll`), initially loopback TCP and later Steamworks P2P (`ISteamNetworkingMessages` / `ISteamNetworkingSockets`).

## Frame Format

```
+-------------------+-----------------------------------+
| uint32_le length  | payload bytes (UTF-8 JSON or bin) |
+-------------------+-----------------------------------+
```

- Maximum payload size: `65536` bytes (64 KB).
- Little-endian byte order.

## Message Types (Draft)

All messages carry:
- `type` (string)
- `seq` (uint32 monotonic sequence number)
- `round` (uint32 current round index)

### 1. Handshake
- `HELLO`: `{ "type": "HELLO", "proto": 1, "mod_version": "0.1.0", "role": "host"|"client" }`
- `HELLO_ACK`: `{ "type": "HELLO_ACK", "proto": 1, "accepted": true }`

### 2. Round Initialization (Host -> Client)
- `ROUND_INIT`:
  - `seed`: uint32 RNG seed for deterministic cosmetic effects (optional).
  - `drinks`: array of drink IDs / glass indices (host-canonical order).
  - `player_cards`: array of card/item IDs dealt to the Host.
  - `opponent_cards`: array of card/item IDs dealt to the Client.
  - `first_turn`: `"host"` | `"client"`.

### 3. Turn Actions (Active Player -> Remote Peer)
- `ACTION_SELECT_GLASS`: `{ "type": "ACTION_SELECT_GLASS", "glass_index": int }`
- `ACTION_USE_CARD`: `{ "type": "ACTION_USE_CARD", "card_slot": int, "target": int|null }`
- `ACTION_USE_ITEM`: `{ "type": "ACTION_USE_ITEM", "item_slot": int, "target": int|null }`

### 4. RNG / Resolution Sync (Host -> Client)
- `RNG_OVERRIDE`: `{ "type": "RNG_OVERRIDE", "context": string, "result": int }` (e.g., coin flip results, random card swap, random TP).

### 5. Turn Handoff
- `TURN_END`: `{ "type": "TURN_END", "next_turn": "host"|"client" }`

### 6. Keepalive / Control
- `PING` / `PONG`: `{ "type": "PING", "ts": uint64 }`
- `DISCONNECT`: `{ "type": "DISCONNECT", "reason": string }`
