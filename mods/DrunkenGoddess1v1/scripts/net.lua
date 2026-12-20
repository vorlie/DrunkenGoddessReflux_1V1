local json = require("json")

local M = {}

local ipc_in_path = nil
local ipc_out_path = nil
local read_offset = 0
local handlers = {}
local started = false

local function log(msg)
    print("[DG1v1:NET] " .. tostring(msg) .. "\n")
end

local function resolve_mod_dir()
    local info = debug.getinfo(1, "S")
    if info and type(info.source) == "string" and info.source:sub(1, 1) == "@" then
        local script_path = info.source:sub(2)
        local mod_dir = script_path:match("^(.*)[/\\]scripts[/\\][^/\\]+$")
        if mod_dir then
            return mod_dir
        end
    end
    return "ue4ss/Mods/DrunkenGoddess1v1"
end

local function dispatch(msg)
    for _, cb in ipairs(handlers) do
        local ok, err = pcall(cb, msg)
        if not ok then
            log("Message handler error: " .. tostring(err))
        end
    end
end

local function poll_once()
    if not ipc_in_path then return end
    local f = io.open(ipc_in_path, "rb")
    if not f then return end

    local size = f:seek("end") or 0
    if size < read_offset then
        -- Bridge restarted and truncated ipc_in.jsonl
        read_offset = 0
    end
    if size == read_offset then
        f:close()
        return
    end

    f:seek("set", read_offset)
    local chunk = f:read("*a")
    f:close()
    if not chunk or #chunk == 0 then return end

    -- Only consume complete lines ending in '\n'
    local last_nl = chunk:match(".*()\n")
    if not last_nl then return end

    local complete = chunk:sub(1, last_nl)
    read_offset = read_offset + #complete

    for line in complete:gmatch("[^\r\n]+") do
        if #line > 0 then
            local msg, err = json.decode(line)
            if msg then
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(function() dispatch(msg) end)
                else
                    dispatch(msg)
                end
            else
                log("JSON decode error: " .. tostring(err) .. " line=" .. tostring(line))
            end
        end
    end
end

function M.on_message(cb)
    handlers[#handlers + 1] = cb
end

function M.send(tbl)
    if not ipc_out_path then
        local dir = resolve_mod_dir()
        ipc_out_path = dir .. "/ipc_out.jsonl"
    end
    local ok, encoded = pcall(json.encode, tbl)
    if not ok then
        log("JSON encode error: " .. tostring(encoded))
        return false
    end
    local f, err = io.open(ipc_out_path, "a")
    if not f then
        log("Failed to open ipc_out.jsonl: " .. tostring(err))
        return false
    end
    f:write(encoded .. "\n")
    f:close()
    return true
end

function M.start()
    if started then return end
    started = true

    local dir = resolve_mod_dir()
    ipc_in_path = dir .. "/ipc_in.jsonl"
    ipc_out_path = dir .. "/ipc_out.jsonl"
    read_offset = 0
    local existing = io.open(ipc_in_path, "rb")
    if existing then
        read_offset = existing:seek("end") or 0
        existing:close()
    end

    log("IPC initialized (in=" .. ipc_in_path .. ", out=" .. ipc_out_path .. ", offset=" .. tostring(read_offset) .. ")")

    if type(LoopAsync) == "function" then
        LoopAsync(50, function()
            pcall(poll_once)
            return false -- keep looping
        end)
        log("Started LoopAsync IPC poll (50ms).")
    else
        log("LoopAsync unavailable; incoming IPC polling disabled.")
    end
end

return M
