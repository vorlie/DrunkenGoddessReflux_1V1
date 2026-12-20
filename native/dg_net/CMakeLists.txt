cmake_minimum_required(VERSION 3.16)
project(dg_net LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(dg_net SHARED
    src/dg_net.cpp
    src/tcp_transport.cpp
)

target_include_directories(dg_net PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
)

target_compile_definitions(dg_net PRIVATE DG_NET_EXPORTS)

if (WIN32)
    target_link_libraries(dg_net PRIVATE ws2_32)
    set_target_properties(dg_net PROPERTIES PREFIX "")
endif()

add_executable(dg_net_bridge
    src/bridge_main.cpp
)

target_link_libraries(dg_net_bridge PRIVATE dg_net)

if (MINGW)
    target_link_options(dg_net PRIVATE -static-libgcc -static-libstdc++)
    target_link_options(dg_net_bridge PRIVATE -static-libgcc -static-libstdc++)
endif()
