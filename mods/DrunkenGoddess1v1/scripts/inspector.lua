local M = {}

local MATCH_PATTERNS = {
    "/Script/Bacchus",
    "/Script/ChobiScript",
    "BP_MainGameDirector",
    "BP_GameMode_MainGame",
    "BP_PlayerController_MainGame",
    "BP_Board",
    "BP_Drink",
    "BP_Glass",
    "BP_Skill",
    "DA_Fam",
    "DA_MainGameRule",
    "GA_",
    "StateAbility",
    "MainGameState",
}

local function matches_target(full_name)
    for _, pat in ipairs(MATCH_PATTERNS) do
        if string.find(full_name, pat, 1, true) then
            return true
        end
    end
    return false
end

local function log(msg)
    print("[DG1v1] " .. tostring(msg) .. "\n")
end

local function resolve_default_output_path()
    local info = debug.getinfo(1, "S")
    if info and type(info.source) == "string" and info.source:sub(1, 1) == "@" then
        local script_path = info.source:sub(2)
        local mod_dir = script_path:match("^(.*)[/\\]scripts[/\\][^/\\]+$")
        if mod_dir then
            return mod_dir .. "/bacchus_dump.txt"
        end
    end
    return "ue4ss/Mods/DrunkenGoddess1v1/bacchus_dump.txt"
end

local function safe_full_name(obj)
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then
        return name
    end
    return nil
end

local function safe_super_name(cls)
    local ok, sup = pcall(function() return cls:GetSuperStruct() end)
    if ok and sup and sup:IsValid() then
        return safe_full_name(sup) or "<unknown>"
    end
    return nil
end

local function collect_class_details(cls, lines)
    local sup = safe_super_name(cls)
    if sup then
        lines[#lines + 1] = "  Super: " .. sup
    end

    if type(cls.ForEachProperty) == "function" then
        local props = {}
        local ok = pcall(function()
            cls:ForEachProperty(function(prop)
                local pname = "?"
                local ptype = "?"
                pcall(function() pname = prop:GetFName():ToString() end)
                pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
                props[#props + 1] = string.format("    %s : %s", pname, ptype)
            end)
        end)
        if ok and #props > 0 then
            lines[#lines + 1] = "  Properties:"
            for _, p in ipairs(props) do
                lines[#lines + 1] = p
            end
        end
    end

    if type(cls.ForEachFunction) == "function" then
        local funcs = {}
        local ok = pcall(function()
            cls:ForEachFunction(function(fn)
                local fname = "?"
                pcall(function() fname = fn:GetFName():ToString() end)
                funcs[#funcs + 1] = "    " .. fname
            end)
        end)
        if ok and #funcs > 0 then
            lines[#lines + 1] = "  Functions:"
            for _, f in ipairs(funcs) do
                lines[#lines + 1] = f
            end
        end
    end
end

function M.dump_bacchus_and_bps(output_path)
    output_path = output_path or resolve_default_output_path()
    log("Starting UObject dump -> " .. output_path)

    local classes = {}
    local structs = {}
    local enums = {}
    local functions = {}
    local seen = {}

    local ok_iter, err_iter = pcall(function()
        ForEachUObject(function(obj, _chunk_index, _object_index)
            if not obj then return end
            local full = safe_full_name(obj)
            if not full or not matches_target(full) then return end
            if seen[full] then return end
            seen[full] = true

            if string.find(full, "^Class ") or string.find(full, "^BlueprintGeneratedClass ") then
                classes[#classes + 1] = { name = full, obj = obj }
            elseif string.find(full, "^ScriptStruct ") then
                structs[#structs + 1] = { name = full, obj = obj }
            elseif string.find(full, "^Enum ") then
                enums[#enums + 1] = { name = full, obj = obj }
            elseif string.find(full, "^Function ") then
                functions[#functions + 1] = full
            end
        end)
    end)

    if not ok_iter then
        log("ForEachUObject failed: " .. tostring(err_iter))
        return false
    end

    table.sort(classes, function(a, b) return a.name < b.name end)
    table.sort(structs, function(a, b) return a.name < b.name end)
    table.sort(enums, function(a, b) return a.name < b.name end)
    table.sort(functions)

    local lines = {}
    lines[#lines + 1] = "# Drunken Goddess Reflux — Runtime UObject Dump"
    lines[#lines + 1] = string.format("# Classes: %d | Structs: %d | Enums: %d | Functions: %d",
        #classes, #structs, #enums, #functions)
    lines[#lines + 1] = ""

    lines[#lines + 1] = "## Classes"
    for _, entry in ipairs(classes) do
        lines[#lines + 1] = entry.name
        pcall(collect_class_details, entry.obj, lines)
        lines[#lines + 1] = ""
    end

    lines[#lines + 1] = "## Structs"
    for _, entry in ipairs(structs) do
        lines[#lines + 1] = entry.name
        pcall(collect_class_details, entry.obj, lines)
        lines[#lines + 1] = ""
    end

    lines[#lines + 1] = "## Enums"
    for _, entry in ipairs(enums) do
        lines[#lines + 1] = entry.name
    end
    lines[#lines + 1] = ""

    lines[#lines + 1] = "## Functions"
    for _, fname in ipairs(functions) do
        lines[#lines + 1] = fname
    end
    lines[#lines + 1] = ""

    local f, ferr = io.open(output_path, "w")
    if not f then
        log("Failed to open dump file '" .. output_path .. "': " .. tostring(ferr))
        return false
    end
    f:write(table.concat(lines, "\n"))
    f:close()

    log(string.format("Dump complete: %d classes, %d structs, %d enums, %d functions -> %s",
        #classes, #structs, #enums, #functions, output_path))
    return true
end

function M.setup(config)
    if type(RegisterKeyBind) == "function" and Key and Key.F9 then
        local ok, err = pcall(function()
            RegisterKeyBind(Key.F9, function()
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(function()
                        M.dump_bacchus_and_bps()
                    end)
                else
                    M.dump_bacchus_and_bps()
                end
            end)
        end)
        if ok then
            log("Registered F9 keybind for on-demand UObject dump.")
        else
            log("Failed to register F9 keybind: " .. tostring(err))
        end
    else
        log("RegisterKeyBind or Key.F9 unavailable; manual dump keybind skipped.")
    end

    if config and config.auto_dump_on_boot then
        local delay = config.boot_dump_delay_ms or 4000
        if type(ExecuteWithDelay) == "function" then
            local ok, err = pcall(function()
                ExecuteWithDelay(delay, function()
                    if type(ExecuteInGameThread) == "function" then
                        ExecuteInGameThread(function()
                            M.dump_bacchus_and_bps()
                        end)
                    else
                        M.dump_bacchus_and_bps()
                    end
                end)
            end)
            if ok then
                log(string.format("Scheduled auto-dump in %d ms.", delay))
            else
                log("Failed to schedule auto-dump: " .. tostring(err))
            end
        else
            log("ExecuteWithDelay unavailable; running dump immediately.")
            pcall(M.dump_bacchus_and_bps)
        end
    end
end

return M
