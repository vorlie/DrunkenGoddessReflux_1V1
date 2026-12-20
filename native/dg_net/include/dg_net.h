#pragma once

#include <stdint.h>

#ifdef _WIN32
  #ifdef DG_NET_EXPORTS
    #define DG_NET_API __declspec(dllexport)
  #else
    #define DG_NET_API __declspec(dllimport)
  #endif
#else
  #define DG_NET_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Lifecycle
DG_NET_API int dg_net_init(void);
DG_NET_API void dg_net_shutdown(void);

// Local loopback / LAN TCP transport
DG_NET_API int dg_net_host_tcp(uint16_t port);
DG_NET_API int dg_net_connect_tcp(const char* host, uint16_t port);

// Connection state (returns 1 if connected, 0 otherwise)
DG_NET_API int dg_net_is_connected(void);

// Frame-based messaging (4-byte little-endian length prefix, max 64 KB)
// Returns 1 on success, 0 if not connected / would block, negative on error.
DG_NET_API int dg_net_send(const uint8_t* data, uint32_t len);
DG_NET_API int dg_net_poll(uint8_t* out_buf, uint32_t buf_cap, uint32_t* out_len);

#ifdef __cplusplus
}
#endif
