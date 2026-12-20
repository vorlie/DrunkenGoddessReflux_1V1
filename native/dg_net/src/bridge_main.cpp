#include "dg_net.h"

#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

namespace fs = std::filesystem;

namespace {

volatile std::sig_atomic_t g_running = 1;

void handle_signal(int) {
    g_running = 0;
}

void print_usage(const char* argv0) {
    std::cerr << "Usage: " << argv0
              << " --mode <host|client> [--host <ip>] [--port <port>] [--ipc-dir <dir>]\n";
}

bool truncate_file(const fs::path& path) {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    return out.is_open();
}

} // namespace

int main(int argc, char** argv) {
    std::string mode;
    std::string host = "127.0.0.1";
    uint16_t port = 27420;
    std::string ipc_dir = "mods/DrunkenGoddess1v1";

    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--mode" && i + 1 < argc) {
            mode = argv[++i];
        } else if (arg == "--host" && i + 1 < argc) {
            host = argv[++i];
        } else if (arg == "--port" && i + 1 < argc) {
            int p = std::atoi(argv[++i]);
            if (p <= 0 || p > 65535) {
                std::cerr << "[dg_net_bridge] Invalid port: " << p << "\n";
                return 2;
            }
            port = static_cast<uint16_t>(p);
        } else if (arg == "--ipc-dir" && i + 1 < argc) {
            ipc_dir = argv[++i];
        } else if (arg == "-h" || arg == "--help") {
            print_usage(argv[0]);
            return 0;
        } else {
            std::cerr << "[dg_net_bridge] Unknown argument: " << arg << "\n";
            print_usage(argv[0]);
            return 2;
        }
    }

    if (mode != "host" && mode != "client") {
        std::cerr << "[dg_net_bridge] --mode must be 'host' or 'client'\n";
        print_usage(argv[0]);
        return 2;
    }

    std::signal(SIGINT, handle_signal);
    std::signal(SIGTERM, handle_signal);

    fs::path dir_path(ipc_dir);
    std::error_code ec;
    fs::create_directories(dir_path, ec);
    if (ec) {
        std::cerr << "[dg_net_bridge] Failed to create ipc-dir '" << ipc_dir << "': " << ec.message() << "\n";
        return 1;
    }

    const fs::path ipc_in = dir_path / "ipc_in.jsonl";
    const fs::path ipc_out = dir_path / "ipc_out.jsonl";
    if (!truncate_file(ipc_in) || !truncate_file(ipc_out)) {
        std::cerr << "[dg_net_bridge] Failed to initialize IPC files in " << ipc_dir << "\n";
        return 1;
    }

    if (dg_net_init() <= 0) {
        std::cerr << "[dg_net_bridge] dg_net_init() failed\n";
        return 1;
    }

    if (mode == "host") {
        if (dg_net_host_tcp(port) <= 0) {
            std::cerr << "[dg_net_bridge] dg_net_host_tcp(" << port << ") failed\n";
            dg_net_shutdown();
            return 1;
        }
        std::cout << "[dg_net_bridge] Hosting TCP on 0.0.0.0:" << port
                  << " (ipc-dir=" << ipc_dir << ")\n" << std::flush;
    } else {
        if (dg_net_connect_tcp(host.c_str(), port) <= 0) {
            std::cerr << "[dg_net_bridge] dg_net_connect_tcp(" << host << ":" << port << ") failed\n";
            dg_net_shutdown();
            return 1;
        }
        std::cout << "[dg_net_bridge] Connecting TCP to " << host << ":" << port
                  << " (ipc-dir=" << ipc_dir << ")\n" << std::flush;
    }

    bool was_connected = false;
    std::uintmax_t out_offset = 0;
    std::string pending_out;
    std::vector<uint8_t> recv_buf(65536);

    while (g_running) {
        const bool connected = (dg_net_is_connected() == 1);
        if (connected != was_connected) {
            was_connected = connected;
            std::cout << "[dg_net_bridge] " << (connected ? "Peer connected" : "Peer disconnected")
                      << "\n" << std::flush;
        }

        // Read newly appended lines from ipc_out.jsonl (Lua -> Network)
        std::error_code fsize_ec;
        const auto cur_size = fs::file_size(ipc_out, fsize_ec);
        if (!fsize_ec) {
            if (cur_size < out_offset) {
                out_offset = 0;
                pending_out.clear();
            }
            if (cur_size > out_offset) {
                std::ifstream in(ipc_out, std::ios::binary);
                if (in.is_open()) {
                    in.seekg(static_cast<std::streamoff>(out_offset));
                    std::string chunk(static_cast<size_t>(cur_size - out_offset), '\0');
                    in.read(&chunk[0], static_cast<std::streamsize>(chunk.size()));
                    const auto read_count = static_cast<std::uintmax_t>(in.gcount());
                    out_offset += read_count;
                    pending_out.append(chunk.data(), static_cast<size_t>(read_count));

                    size_t nl = 0;
                    while ((nl = pending_out.find('\n')) != std::string::npos) {
                        std::string line = pending_out.substr(0, nl);
                        pending_out.erase(0, nl + 1);
                        while (!line.empty() && (line.back() == '\r' || line.back() == '\n')) {
                            line.pop_back();
                        }
                        if (!line.empty() && connected) {
                            const int rc = dg_net_send(
                                reinterpret_cast<const uint8_t*>(line.data()),
                                static_cast<uint32_t>(line.size()));
                            if (rc < 0) {
                                std::cerr << "[dg_net_bridge] dg_net_send failed: " << rc << "\n" << std::flush;
                            }
                        }
                    }
                }
            }
        }

        // Poll incoming network frames and append to ipc_in.jsonl (Network -> Lua)
        for (;;) {
            uint32_t out_len = 0;
            const int rc = dg_net_poll(recv_buf.data(), static_cast<uint32_t>(recv_buf.size()), &out_len);
            if (rc == 1 && out_len > 0) {
                std::ofstream out(ipc_in, std::ios::binary | std::ios::app);
                if (out.is_open()) {
                    out.write(reinterpret_cast<const char*>(recv_buf.data()), static_cast<std::streamsize>(out_len));
                    out.put('\n');
                    out.flush();
                }
            } else {
                break;
            }
        }

        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }

    dg_net_shutdown();
    std::cout << "[dg_net_bridge] Shutdown complete.\n" << std::flush;
    return 0;
}
