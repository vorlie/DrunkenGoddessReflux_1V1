local function log(msg)
    print("[DG1v1] " .. tostring(msg) .. "\n")
end

local ok_cfg, config = pcall(require, "config")
if not ok_cfg then
    log("Failed to load config.lua: " .. tostring(config))
    config = { mode = "inspect", auto_dump_on_boot = true, boot_dump_delay_ms = 4000 }
end

log(string.format("Drunken Goddess Reflux 1v1 Mod initialized (mode=%s, transport=%s)",
    tostring(config.mode), tostring(config.transport)))

local ok_insp, inspector = pcall(require, "inspector")
if ok_insp and inspector then
    local ok_setup, err_setup = pcall(inspector.setup, config)
    if not ok_setup then
        log("inspector.setup failed: " .. tostring(err_setup))
    end
else
    log("Failed to load inspector.lua: " .. tostring(inspector))
end

if config.enable_tracer then
    local ok_tr, tracer = pcall(require, "tracer")
    if ok_tr and tracer then
        local ok_ts, err_ts = pcall(tracer.setup, config)
        if not ok_ts then
            log("tracer.setup failed: " .. tostring(err_ts))
        end
    else
        log("Failed to load tracer.lua: " .. tostring(tracer))
    end
end

if config.mode == "host" or config.mode == "client" then
    local ok_sy, sync = pcall(require, "sync")
    if ok_sy and sync then
        local ok_ss, err_ss = pcall(sync.setup, config)
        if not ok_ss then
            log("sync.setup failed: " .. tostring(err_ss))
        end
    else
        log("Failed to load sync.lua: " .. tostring(sync))
    end
end
