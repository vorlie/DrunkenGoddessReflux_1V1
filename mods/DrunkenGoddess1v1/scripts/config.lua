local config = {
    -- "inspect" | "host" | "client"
    mode = "host",

    -- "tcp" | "steam"
    transport = "tcp",

    host_addr = "127.0.0.1",
    host_port = 27420,

    -- Automatically dump /Script/Bacchus and core Blueprints after boot
    auto_dump_on_boot = true,
    boot_dump_delay_ms = 4000,

    -- Live round/turn/action tracer hooking /Script/Bacchus functions
    enable_tracer = true,
    trace_to_file = true,

    -- Pause Femme Soule until remote ACTION_SELECT_GLASS arrives (F6 forces AI fallback)
    wait_for_remote_pick = true,

    debug_log = true,
}

return config
