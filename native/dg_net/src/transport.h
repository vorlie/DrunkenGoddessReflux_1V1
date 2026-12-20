#pragma once

#include <stdint.h>

namespace dg {

static constexpr uint32_t kMaxFrameSize = 65536;

class ITransport {
public:
    virtual ~ITransport() = default;

    virtual bool host(uint16_t port) = 0;
    virtual bool connect(const char* host, uint16_t port) = 0;
    virtual bool is_connected() = 0;
    virtual int send(const uint8_t* data, uint32_t len) = 0;
    virtual int poll(uint8_t* out_buf, uint32_t buf_cap, uint32_t* out_len) = 0;
    virtual void close() = 0;
};

ITransport* create_tcp_transport();

} // namespace dg
