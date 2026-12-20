#include "dg_net.h"
#include "transport.h"

#include <memory>

#ifdef _WIN32
  #ifndef WIN32_LEAN_AND_MEAN
    #define WIN32_LEAN_AND_MEAN
  #endif
  #include <winsock2.h>
#endif

namespace {
std::unique_ptr<dg::ITransport> g_transport;
bool g_initialized = false;
} // namespace

extern "C" {

DG_NET_API int dg_net_init(void) {
    if (g_initialized) return 1;
#ifdef _WIN32
    WSADATA wsa_data{};
    if (WSAStartup(MAKEWORD(2, 2), &wsa_data) != 0) {
        return -1;
    }
#endif
    g_transport.reset(dg::create_tcp_transport());
    g_initialized = true;
    return 1;
}

DG_NET_API void dg_net_shutdown(void) {
    if (g_transport) {
        g_transport->close();
        g_transport.reset();
    }
#ifdef _WIN32
    if (g_initialized) {
        WSACleanup();
    }
#endif
    g_initialized = false;
}

DG_NET_API int dg_net_host_tcp(uint16_t port) {
    if (!g_initialized && dg_net_init() <= 0) return -1;
    return g_transport->host(port) ? 1 : -2;
}

DG_NET_API int dg_net_connect_tcp(const char* host, uint16_t port) {
    if (!g_initialized && dg_net_init() <= 0) return -1;
    return g_transport->connect(host, port) ? 1 : -2;
}

DG_NET_API int dg_net_is_connected(void) {
    if (!g_transport) return 0;
    return g_transport->is_connected() ? 1 : 0;
}

DG_NET_API int dg_net_send(const uint8_t* data, uint32_t len) {
    if (!g_transport) return -1;
    return g_transport->send(data, len);
}

DG_NET_API int dg_net_poll(uint8_t* out_buf, uint32_t buf_cap, uint32_t* out_len) {
    if (!g_transport) return -1;
    return g_transport->poll(out_buf, buf_cap, out_len);
}

} // extern "C"
