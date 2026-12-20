#include "transport.h"

#include <cstring>
#include <vector>

#ifdef _WIN32
  #ifndef WIN32_LEAN_AND_MEAN
    #define WIN32_LEAN_AND_MEAN
  #endif
  #include <winsock2.h>
  #include <ws2tcpip.h>
  using socket_t = SOCKET;
  static constexpr socket_t kInvalidSocket = INVALID_SOCKET;
  static inline int close_sock(socket_t s) { return closesocket(s); }
  static inline bool set_nonblocking(socket_t s) {
      u_long mode = 1;
      return ioctlsocket(s, FIONBIO, &mode) == 0;
  }
  static inline bool is_would_block() {
      int err = WSAGetLastError();
      return err == WSAEWOULDBLOCK || err == WSAEINPROGRESS;
  }
#else
  #include <arpa/inet.h>
  #include <cerrno>
  #include <fcntl.h>
  #include <netinet/in.h>
  #include <sys/socket.h>
  #include <unistd.h>
  using socket_t = int;
  static constexpr socket_t kInvalidSocket = -1;
  static inline int close_sock(socket_t s) { return ::close(s); }
  static inline bool set_nonblocking(socket_t s) {
      int flags = fcntl(s, F_GETFL, 0);
      if (flags < 0) return false;
      return fcntl(s, F_SETFL, flags | O_NONBLOCK) == 0;
  }
  static inline bool is_would_block() {
      return errno == EWOULDBLOCK || errno == EAGAIN || errno == EINPROGRESS;
  }
#endif

namespace dg {

class TcpTransport final : public ITransport {
public:
    ~TcpTransport() override { close(); }

    bool host(uint16_t port) override {
        close();
        listen_sock_ = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
        if (listen_sock_ == kInvalidSocket) return false;

        int yes = 1;
        setsockopt(listen_sock_, SOL_SOCKET, SO_REUSEADDR,
                   reinterpret_cast<const char*>(&yes), sizeof(yes));

        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
        addr.sin_port = htons(port);

        if (::bind(listen_sock_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
            close();
            return false;
        }
        if (::listen(listen_sock_, 1) != 0) {
            close();
            return false;
        }
        set_nonblocking(listen_sock_);
        return true;
    }

    bool connect(const char* host, uint16_t port) override {
        close();
        if (!host) return false;

        peer_sock_ = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
        if (peer_sock_ == kInvalidSocket) return false;

        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(port);
        if (::inet_pton(AF_INET, host, &addr.sin_addr) != 1) {
            close();
            return false;
        }

        set_nonblocking(peer_sock_);
        int rc = ::connect(peer_sock_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr));
        if (rc != 0 && !is_would_block()) {
            close();
            return false;
        }
        connected_ = (rc == 0);
        connecting_ = (rc != 0);
        return true;
    }

    bool is_connected() override {
        pump_connection();
        return connected_;
    }

    int send(const uint8_t* data, uint32_t len) override {
        pump_connection();
        if (!connected_ || peer_sock_ == kInvalidSocket) return 0;
        if (!data || len == 0 || len > kMaxFrameSize) return -1;

        uint8_t header[4];
        header[0] = static_cast<uint8_t>(len & 0xFF);
        header[1] = static_cast<uint8_t>((len >> 8) & 0xFF);
        header[2] = static_cast<uint8_t>((len >> 16) & 0xFF);
        header[3] = static_cast<uint8_t>((len >> 24) & 0xFF);

        std::vector<uint8_t> frame(4 + len);
        std::memcpy(frame.data(), header, 4);
        std::memcpy(frame.data() + 4, data, len);

        size_t sent_total = 0;
        while (sent_total < frame.size()) {
            int n = ::send(peer_sock_,
                           reinterpret_cast<const char*>(frame.data() + sent_total),
                           static_cast<int>(frame.size() - sent_total), 0);
            if (n > 0) {
                sent_total += static_cast<size_t>(n);
            } else if (n < 0 && is_would_block()) {
                continue;
            } else {
                close();
                return -2;
            }
        }
        return 1;
    }

    int poll(uint8_t* out_buf, uint32_t buf_cap, uint32_t* out_len) override {
        if (out_len) *out_len = 0;
        pump_connection();
        if (!connected_ || peer_sock_ == kInvalidSocket) return 0;

        uint8_t tmp[4096];
        for (;;) {
            int n = ::recv(peer_sock_, reinterpret_cast<char*>(tmp), sizeof(tmp), 0);
            if (n > 0) {
                recv_buf_.insert(recv_buf_.end(), tmp, tmp + n);
            } else if (n == 0) {
                close();
                return -2;
            } else {
                if (is_would_block()) break;
                close();
                return -3;
            }
        }

        if (recv_buf_.size() < 4) return 0;

        uint32_t frame_len =
            static_cast<uint32_t>(recv_buf_[0]) |
            (static_cast<uint32_t>(recv_buf_[1]) << 8) |
            (static_cast<uint32_t>(recv_buf_[2]) << 16) |
            (static_cast<uint32_t>(recv_buf_[3]) << 24);

        if (frame_len == 0 || frame_len > kMaxFrameSize) {
            close();
            return -4;
        }
        if (recv_buf_.size() < 4 + frame_len) return 0;
        if (!out_buf || buf_cap < frame_len) return -5;

        std::memcpy(out_buf, recv_buf_.data() + 4, frame_len);
        if (out_len) *out_len = frame_len;
        recv_buf_.erase(recv_buf_.begin(), recv_buf_.begin() + 4 + frame_len);
        return 1;
    }

    void close() override {
        if (peer_sock_ != kInvalidSocket) {
            close_sock(peer_sock_);
            peer_sock_ = kInvalidSocket;
        }
        if (listen_sock_ != kInvalidSocket) {
            close_sock(listen_sock_);
            listen_sock_ = kInvalidSocket;
        }
        connected_ = false;
        connecting_ = false;
        recv_buf_.clear();
    }

private:
    void pump_connection() {
        if (!connected_ && listen_sock_ != kInvalidSocket) {
            sockaddr_in client_addr{};
            socklen_t client_len = sizeof(client_addr);
            socket_t s = ::accept(listen_sock_,
                                  reinterpret_cast<sockaddr*>(&client_addr),
                                  &client_len);
            if (s != kInvalidSocket) {
                set_nonblocking(s);
                peer_sock_ = s;
                connected_ = true;
                close_sock(listen_sock_);
                listen_sock_ = kInvalidSocket;
            }
        }

        if (connecting_ && peer_sock_ != kInvalidSocket) {
            fd_set wfds;
            FD_ZERO(&wfds);
            FD_SET(peer_sock_, &wfds);
            timeval tv{0, 0};
            int sel = ::select(static_cast<int>(peer_sock_ + 1), nullptr, &wfds, nullptr, &tv);
            if (sel > 0) {
                int so_err = 0;
                socklen_t len = sizeof(so_err);
                if (::getsockopt(peer_sock_, SOL_SOCKET, SO_ERROR,
                                 reinterpret_cast<char*>(&so_err), &len) == 0 && so_err == 0) {
                    connected_ = true;
                    connecting_ = false;
                } else {
                    close();
                }
            }
        }
    }

    socket_t listen_sock_ = kInvalidSocket;
    socket_t peer_sock_ = kInvalidSocket;
    bool connected_ = false;
    bool connecting_ = false;
    std::vector<uint8_t> recv_buf_;
};

ITransport* create_tcp_transport() {
    return new TcpTransport();
}

} // namespace dg
