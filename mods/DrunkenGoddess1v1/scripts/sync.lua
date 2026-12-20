local net = require("net")

local M = {}

local SELECTED_BOTH_PATH = "/Game/Bacchus/Gameplay/MainGame/State/GA_MainGameState_SelectedGlassBoth.GA_MainGameState_SelectedGlassBoth_C"
local SELECT_BARTENDER_PATH = "/Game/Bacchus/Gameplay/MainGame/State/GA_MainGameState_SelectGlassBartender.GA_MainGameState_SelectGlassBartender_C:K2_ActivateAbility"

local mode = "inspect"
local wait_for_remote_pick = true
local remote_glass_index = nil
local pending_round_glasses = nil
local is_injecting_select = false

local bartender_wait_hook_registered = false
local waiting_for_remote_pick = false
local last_bartender_asc = nil
local last_bartender_pawn = nil
local selected_both_class = nil
local current_state_name = ""

local function log(msg)
    print("[DG1v1:SYNC] " .. tostring(msg) .. "\n")
end

local function unwrap(param)
    if param == nil then return nil end
    local ok, val = pcall(function() return param:get() end)
    if ok then return val end
    return param
end

local function is_valid_obj(obj)
    if obj == nil then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

local function safe_name(obj)
    if obj == nil then return "nil" end
    if not is_valid_obj(obj) then return "<invalid>" end
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then return name end
    return tostring(obj)
end

local function safe_prop(obj, prop_name)
    if obj == nil then return nil end
    local ok, val = pcall(function() return obj[prop_name] end)
    if ok then return val end
    return nil
end

local function get_subsystem()
    if type(FindFirstOf) ~= "function" then return nil end
    local ok, sub = pcall(FindFirstOf, "BCS_MainGameSubsystem")
    if ok and is_valid_obj(sub) then
        return sub
    end
    return nil
end

local function get_display_index(handler, g)
    if not handler or not g then return nil end
    local ok, idx = pcall(function() return handler:GetDisplayIndex(g) end)
    if ok and type(idx) == "number" then return idx end
    return nil
end

local function get_raw_glasses_array(handler)
    local arr = safe_prop(handler, "GlassesOnBoard")
    if not arr then return {} end

    local glasses = {}
    local ok_iter = pcall(function()
        arr:ForEach(function(_idx, elem)
            local g = unwrap(elem)
            if is_valid_obj(g) then
                glasses[#glasses + 1] = g
            end
        end)
    end)

    if not ok_iter then
        local ok_len, len = pcall(function() return arr:GetArrayNum() end)
        if ok_len and type(len) == "number" then
            for i = 1, len do
                local g = unwrap(arr[i])
                if is_valid_obj(g) then
                    glasses[#glasses + 1] = g
                end
            end
        end
    end

    return glasses
end

local function get_glasses_on_board()
    local sub = get_subsystem()
    if not sub then return {}, nil end
    local handler = safe_prop(sub, "GlassPlacementHandler")
    if not handler then return {}, nil end

    local raw = get_raw_glasses_array(handler)
    if #raw == 0 then return {}, handler end

    -- Prefer visual Left / Center / Right ordering so #1=Left, #2=Center, #3=Right
    local lcr = {}
    local seen = {}
    for _, method in ipairs({ "GetGlassLeft", "GetGlassCenter", "GetGlassRight" }) do
        local ok, g = pcall(function() return handler[method](handler) end)
        if ok and is_valid_obj(g) then
            local nm = safe_name(g)
            if not seen[nm] then
                seen[nm] = true
                lcr[#lcr + 1] = g
            end
        end
    end

    if #lcr == #raw and #lcr > 0 then
        return lcr, handler
    end

    -- Fallback: sort raw GlassesOnBoard by GetDisplayIndex ascending
    local indexed = {}
    local all_have_idx = true
    for i, g in ipairs(raw) do
        local di = get_display_index(handler, g)
        if di == nil then all_have_idx = false end
        indexed[i] = { g = g, di = di or i, orig = i }
    end
    if all_have_idx then
        table.sort(indexed, function(a, b)
            if a.di ~= b.di then return a.di < b.di end
            return a.orig < b.orig
        end)
        local sorted = {}
        for i, item in ipairs(indexed) do sorted[i] = item.g end
        return sorted, handler
    end

    return raw, handler
end

local function find_glass_index(target_glass)
    local target_name = safe_name(target_glass)
    local glasses = get_glasses_on_board()
    for i, g in ipairs(glasses) do
        if safe_name(g) == target_name then
            return i, glasses
        end
    end
    return nil, glasses
end

local function read_glasses_payload(glasses)
    local out = {}
    for i, g in ipairs(glasses) do
        local dd = safe_prop(g, "DrinkData")
        out[i] = {
            index = i,
            drink_id = safe_prop(dd, "DrinkID") or 0,
            alcohol = safe_prop(dd, "Alcohol") or 0,
            final_alcohol = safe_prop(dd, "FinalAlcohol") or 0,
            tp = safe_prop(dd, "TP") or 0,
        }
    end
    return out
end

local function apply_glasses_payload(payload)
    if not payload or type(payload) ~= "table" then return end
    local glasses = get_glasses_on_board()
    if #glasses == 0 then
        log("Cannot apply ROUND_GLASSES yet (0 glasses on board); caching.")
        pending_round_glasses = payload
        return
    end

    local applied = 0
    for _, entry in ipairs(payload) do
        local idx = entry.index
        local g = idx and glasses[idx] or nil
        if g then
            local dd = safe_prop(g, "DrinkData")
            if dd then
                pcall(function() dd.Alcohol = entry.alcohol end)
                pcall(function() dd.FinalAlcohol = entry.final_alcohol end)
                pcall(function() dd.TP = entry.tp end)
                applied = applied + 1
            end
        end
    end
    pending_round_glasses = nil
    log(string.format("Applied ROUND_GLASSES to %d/%d glasses.", applied, #glasses))
end

local function is_player_drinker(name)
    return string.find(name, "BP_Drinker_Player", 1, true) ~= nil
        or string.find(name, "BP_PL", 1, true) ~= nil
end

local function is_bartender_drinker(name)
    return string.find(name, "BP_Drinker_Bartender", 1, true) ~= nil
        or string.find(name, "BP_BT", 1, true) ~= nil
end

local function activate_ability(asc, cls)
    local ok1, res1 = pcall(function()
        return asc:TryActivateAbilityByClass(cls, true)
    end)
    if ok1 and res1 == true then
        return true, "TryActivateAbilityByClass"
    end
    local ok2, res2 = pcall(function()
        return asc:K2_GiveAbilityAndActivateOnce(cls, 0, -1)
    end)
    if ok2 then
        return true, "K2_GiveAbilityAndActivateOnce(res=" .. tostring(res2) .. ")"
    end
    return false, string.format("Try=%s/%s GiveOnce=%s/%s",
        tostring(ok1), tostring(res1), tostring(ok2), tostring(res2))
end

local function find_first_unclaimed_index(glasses)
    for i, g in ipairs(glasses) do
        local sel_name = safe_name(safe_prop(g, "SelectedBy"))
        if not is_player_drinker(sel_name) then
            return i
        end
    end
    return nil
end

local function inject_remote_pick_and_advance(pick_idx, reason)
    local glasses = get_glasses_on_board()
    if #glasses == 0 then
        log("Cannot inject remote pick: 0 glasses on board.")
        return false
    end

    local target = pick_idx and glasses[pick_idx] or nil
    if not is_valid_obj(target) then
        log(string.format("Remote glass index #%s out of range (board has %d).", tostring(pick_idx), #glasses))
        return false
    end

    local target_sel = safe_name(safe_prop(target, "SelectedBy"))
    if is_player_drinker(target_sel) then
        log(string.format("Collision: glass #%d is already claimed by Player; waiting for another pick.", pick_idx))
        waiting_for_remote_pick = true
        return false
    end

    local sub = get_subsystem()
    local bartender = is_valid_obj(last_bartender_pawn) and last_bartender_pawn or (sub and safe_prop(sub, "Bartender"))
    if not is_valid_obj(bartender) then
        log("Cannot inject remote pick: Bartender pawn invalid.")
        return false
    end

    local asc = last_bartender_asc
    if not is_valid_obj(asc) and sub then
        local ok_d, dir = pcall(function() return sub.MainGameDirector end)
        if ok_d and is_valid_obj(dir) then
            local a = safe_prop(dir, "AbilitySystem")
            if is_valid_obj(a) then asc = a end
        end
    end
    if not is_valid_obj(asc) then
        log("Cannot inject remote pick: ASC invalid.")
        return false
    end

    -- Clear any stray Bartender selection before selecting the exact remote target
    is_injecting_select = true
    for _, g in ipairs(glasses) do
        local sn = safe_name(safe_prop(g, "SelectedBy"))
        if is_bartender_drinker(sn) and safe_name(g) ~= safe_name(target) then
            pcall(function() g:Deselect() end)
        end
    end
    local ok_sel, err_sel = pcall(function() target:Select(bartender) end)
    is_injecting_select = false

    if not ok_sel then
        log("Failed to call target:Select(bartender): " .. tostring(err_sel))
        return false
    end

    local both_cls = selected_both_class
    if not is_valid_obj(both_cls) and type(StaticFindObject) == "function" then
        local ok_f, obj = pcall(StaticFindObject, SELECTED_BOTH_PATH)
        if ok_f and is_valid_obj(obj) then
            both_cls = obj
            selected_both_class = obj
        end
    end
    if not is_valid_obj(both_cls) then
        log("Selected glass #" .. tostring(pick_idx) .. " for Bartender, but could not find SelectedGlassBoth class.")
        return false
    end

    local ok_adv, detail = activate_ability(asc, both_cls)
    log(string.format("Injected remote pick #%d directly (%s) -> SelectedGlassBoth (ok=%s, detail=%s)",
        pick_idx, tostring(reason), tostring(ok_adv), tostring(detail)))
    return ok_adv
end

local function ensure_bartender_wait_hook()
    if bartender_wait_hook_registered then return end
    local ok, err = pcall(function()
        -- UE4SS Blueprint script hooks take a single callback
        RegisterHook(SELECT_BARTENDER_PATH, function(self)
            if not wait_for_remote_pick then return end

            local ability = unwrap(self)
            if not is_valid_obj(ability) then return end

            local ok_asc, asc = pcall(function() return ability:GetBacchusAbilitySystemComponentFromActorInfo() end)
            if ok_asc and is_valid_obj(asc) then
                last_bartender_asc = asc
            end
            local ok_bt, bt = pcall(function() return ability:GetDrinkerBartender() end)
            if ok_bt and is_valid_obj(bt) then
                last_bartender_pawn = bt
            end
            local next_cls = safe_prop(ability, "NextStateAbilityClass")
            if is_valid_obj(next_cls) then
                selected_both_class = next_cls
            end

            -- Always cancel the AI ability immediately so Femme Soule never picks a random glass
            local ok_end, err_end = pcall(function() ability:K2_EndAbility() end)
            if not ok_end then
                log("Failed to cancel SelectGlassBartender via K2_EndAbility: " .. tostring(err_end))
                return
            end

            if remote_glass_index ~= nil then
                local idx = remote_glass_index
                remote_glass_index = nil
                waiting_for_remote_pick = false
                log("AI suppressed; injecting pre-queued remote pick #" .. tostring(idx) .. "...")
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(function() inject_remote_pick_and_advance(idx, "pre-queued") end)
                else
                    inject_remote_pick_and_advance(idx, "pre-queued")
                end
            else
                waiting_for_remote_pick = true
                log("AI suppressed; waiting cleanly for remote ACTION_SELECT_GLASS (0 Bartender glasses selected, F6 for fallback)...")
            end
        end)
    end)
    if ok then
        bartender_wait_hook_registered = true
        log("Hooked GA_MainGameState_SelectGlassBartender_C:K2_ActivateAbility (direct injection mode).")
    else
        log("Deferred GA_MainGameState_SelectGlassBartender_C hook (not loaded yet): " .. tostring(err))
    end
end

local function handle_incoming(msg)
    if type(msg) ~= "table" or not msg.type then return end

    if msg.type == "ROUND_GLASSES" then
        log("Received ROUND_GLASSES (count=" .. tostring(msg.glasses and #msg.glasses or 0) .. ")")
        if mode == "client" then
            apply_glasses_payload(msg.glasses)
        end
    elseif msg.type == "ACTION_SELECT_GLASS" then
        local idx = tonumber(msg.index)
        if idx and idx >= 1 then
            idx = math.floor(idx)
            if waiting_for_remote_pick then
                waiting_for_remote_pick = false
                remote_glass_index = nil
                log("Received remote ACTION_SELECT_GLASS -> injecting index #" .. tostring(idx))
                inject_remote_pick_and_advance(idx, "live")
            else
                remote_glass_index = idx
                log("Queued remote ACTION_SELECT_GLASS -> index #" .. tostring(remote_glass_index))
            end
        else
            log("Ignoring invalid ACTION_SELECT_GLASS index=" .. tostring(msg.index))
        end
    elseif msg.type == "PING" then
        net.send({ type = "PONG", ts = msg.ts or 0 })
    else
        log("Unhandled message type=" .. tostring(msg.type))
    end
end

local function dump_sync_state()
    local glasses, handler = get_glasses_on_board()
    log(string.format("STATE mode=%s wait=%s waiting=%s remote_glass_index=%s glasses=%d state=%s",
        tostring(mode), tostring(wait_for_remote_pick), tostring(waiting_for_remote_pick),
        tostring(remote_glass_index), #glasses, tostring(current_state_name)))
    for i, g in ipairs(glasses) do
        local dd = safe_prop(g, "DrinkData")
        local di = get_display_index(handler, g)
        log(string.format("  [%d] disp=%s %s drinkID=%s alc=%s/%s tp=%s sel=%s",
            i,
            tostring(di),
            safe_name(g):match("([^%. ]+)$") or "?",
            tostring(safe_prop(dd, "DrinkID")),
            tostring(safe_prop(dd, "Alcohol")),
            tostring(safe_prop(dd, "FinalAlcohol")),
            tostring(safe_prop(dd, "TP")),
            safe_name(safe_prop(g, "SelectedBy"))))
    end
end

function M.setup(config)
    mode = (config and config.mode) or "inspect"
    if config and config.wait_for_remote_pick == false then
        wait_for_remote_pick = false
    else
        wait_for_remote_pick = true
    end
    if mode ~= "host" and mode ~= "client" then
        log("Sync inactive (mode=" .. tostring(mode) .. ").")
        return
    end

    net.on_message(handle_incoming)
    net.start()

    -- Track state machine transitions so trick-card glass targeting is not sent as a turn pick
    pcall(function()
        RegisterHook("/Script/Bacchus.BCS_MainGameStateAbility:TransitionToNextState",
            function(self)
                local ab = unwrap(self)
                local next_cls = safe_prop(ab, "NextStateAbilityClass")
                current_state_name = safe_name(next_cls)
            end)
        log("Hooked BCS_MainGameStateAbility:TransitionToNextState for state tracking.")
    end)

    -- Board glass pool sync after shuffle
    pcall(function()
        RegisterHook("/Script/Bacchus.BCS_GlassPlacementHandler:Shuffle",
            function() end,
            function()
                current_state_name = "ShuffleDrinksOnBoard"
                remote_glass_index = nil
                waiting_for_remote_pick = false
                ensure_bartender_wait_hook()

                local glasses = get_glasses_on_board()
                if mode == "host" and #glasses > 0 then
                    local payload = read_glasses_payload(glasses)
                    net.send({ type = "ROUND_GLASSES", glasses = payload })
                    log(string.format("Sent ROUND_GLASSES (%d glasses, L/C/R ordered).", #payload))
                elseif mode == "client" and pending_round_glasses then
                    apply_glasses_payload(pending_round_glasses)
                end
            end)
        log("Hooked BCS_GlassPlacementHandler:Shuffle for glass pool sync.")
    end)

    -- Local player glass selection broadcast only (Bartender picks are injected directly)
    pcall(function()
        RegisterHook("/Script/Bacchus.BCS_Glass:Select",
            function() end,
            function(self)
                if is_injecting_select then return end
                local glass = unwrap(self)
                if not glass then return end
                local sel_by = safe_prop(glass, "SelectedBy")
                local sel_name = safe_name(sel_by)

                if is_player_drinker(sel_name) then
                    if string.find(current_state_name, "SelectTrickCard", 1, true)
                        and not string.find(current_state_name, "SelectGlassPlayer", 1, true) then
                        log("Ignored glass target during SelectTrickCard phase.")
                        return
                    end
                    local idx = find_glass_index(glass)
                    if idx then
                        net.send({ type = "ACTION_SELECT_GLASS", index = idx })
                        log(string.format("Sent local player pick -> ACTION_SELECT_GLASS index=#%d", idx))
                    else
                        log("Could not find index for player-selected glass: " .. safe_name(glass))
                    end
                end
            end)
        log("Hooked BCS_Glass:Select for player pick broadcast.")
    end)

    -- F7 live sync state dump
    if type(RegisterKeyBind) == "function" and Key and Key.F7 then
        pcall(function()
            RegisterKeyBind(Key.F7, function()
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(dump_sync_state)
                else
                    dump_sync_state()
                end
            end)
            log("Registered F7 keybind for sync state dump.")
        end)
    end

    -- F6 safety fallback: inject first unclaimed glass and advance to SelectedGlassBoth
    if type(RegisterKeyBind) == "function" and Key and Key.F6 then
        pcall(function()
            RegisterKeyBind(Key.F6, function()
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(function()
                        local glasses = get_glasses_on_board()
                        local pick = remote_glass_index or find_first_unclaimed_index(glasses)
                        remote_glass_index = nil
                        waiting_for_remote_pick = false
                        if pick then
                            inject_remote_pick_and_advance(pick, "F6 manual fallback")
                        else
                            log("F6 pressed, but no unclaimed glass found on board.")
                        end
                    end)
                end
            end)
            log("Registered F6 keybind for manual fallback injection.")
        end)
    end

    log("Sync active (mode=" .. mode .. ", wait_for_remote_pick=" .. tostring(wait_for_remote_pick) .. ", direct_inject=true).")
end

return M
