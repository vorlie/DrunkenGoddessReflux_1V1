local M = {}

local trace_file_path = nil
local write_to_file = true
local registered_hooks = {}

local function resolve_trace_path()
    local info = debug.getinfo(1, "S")
    if info and type(info.source) == "string" and info.source:sub(1, 1) == "@" then
        local script_path = info.source:sub(2)
        local mod_dir = script_path:match("^(.*)[/\\]scripts[/\\][^/\\]+$")
        if mod_dir then
            return mod_dir .. "/trace.log"
        end
    end
    return "ue4ss/Mods/DrunkenGoddess1v1/trace.log"
end

local function log_trace(msg)
    local ts = os.date("%H:%M:%S")
    local line = string.format("[%s] [DG1v1:TRACE] %s", ts, tostring(msg))
    print(line .. "\n")
    if write_to_file and trace_file_path then
        local f = io.open(trace_file_path, "a")
        if f then
            f:write(line .. "\n")
            f:close()
        end
    end
end

local function unwrap(param)
    if param == nil then return nil end
    local ok, val = pcall(function() return param:get() end)
    if ok then return val end
    return param
end

local function safe_name(obj)
    if obj == nil then return "nil" end
    local ok_valid, valid = pcall(function() return obj:IsValid() end)
    if ok_valid and not valid then return "<invalid>" end
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then return name end
    local ok_s, s = pcall(tostring, obj)
    if ok_s then return s end
    return "<unprintable>"
end

local function safe_prop(obj, prop_name)
    if obj == nil then return nil end
    local ok, val = pcall(function() return obj[prop_name] end)
    if ok then return val end
    return nil
end

local function safe_array_len(arr)
    if arr == nil then return "?" end
    local ok, n = pcall(function() return arr:GetArrayNum() end)
    if ok and type(n) == "number" then return tostring(n) end
    local ok2, n2 = pcall(function() return #arr end)
    if ok2 and type(n2) == "number" then return tostring(n2) end
    return "?"
end

local function safe_hook(func_path, label, pre_cb, post_cb)
    if type(RegisterHook) ~= "function" then
        log_trace("RegisterHook unavailable; cannot hook " .. label)
        return false
    end

    local ok, pre_id, post_id = pcall(function()
        if post_cb then
            return RegisterHook(func_path, pre_cb or function() end, post_cb)
        else
            return RegisterHook(func_path, pre_cb or function() end)
        end
    end)

    if ok then
        registered_hooks[#registered_hooks + 1] = { path = func_path, pre = pre_id, post = post_id }
        log_trace("Hooked " .. label .. " (" .. func_path .. ")")
        return true
    else
        log_trace("FAILED to hook " .. label .. " (" .. func_path .. "): " .. tostring(pre_id))
        return false
    end
end

local function format_status_comp(drinker)
    if not drinker then return "nil" end
    local ok_v, valid = pcall(function() return drinker:IsValid() end)
    if ok_v and not valid then return "<invalid>" end
    local status = safe_prop(drinker, "DrinkerStatus")
    if not status then return safe_name(drinker) end
    local cur = safe_prop(status, "AlcoholCurrent")
    local mx = safe_prop(status, "AlcoholMax")
    local tp = safe_prop(status, "TotalTP")
    local busted = safe_prop(status, "bBusted")
    return string.format("%s(alc=%s/%s, tp=%s, busted=%s)",
        tostring(safe_name(drinker)):match("([^%. ]+)$") or "?",
        tostring(cur), tostring(mx), tostring(tp), tostring(busted))
end

local function describe_subsystem(sub)
    if not sub then return "<no subsystem>" end
    local phase = safe_prop(sub, "CurrentPhase")
    local turn = safe_prop(sub, "CurrentTurn")
    local coin = safe_prop(sub, "bWonCoinFlip")
    local rev = safe_prop(sub, "bIsReverseGlassSelect")
    local deck_len = safe_array_len(safe_prop(sub, "DrinkDeck"))
    local hand_len = safe_array_len(safe_prop(sub, "PlayerDrinkHand"))
    local played_len = safe_array_len(safe_prop(sub, "PlayerDrinksPlayedThisRound"))
    local player = safe_prop(sub, "Player")
    local bartender = safe_prop(sub, "Bartender")
    local round_num = "?"
    pcall(function() round_num = tostring(sub:GetCurrentRoundNumber()) end)
    return string.format(
        "round=%s phase=%s turn=%s coin=%s rev=%s deck=%s hand=%s played=%s player=%s bartender=%s",
        round_num, tostring(phase), tostring(turn), tostring(coin), tostring(rev),
        deck_len, hand_len, played_len,
        format_status_comp(player), format_status_comp(bartender)
    )
end

function M.snapshot_state()
    if type(FindFirstOf) ~= "function" then
        log_trace("FindFirstOf unavailable for snapshot.")
        return
    end
    local ok, sub = pcall(FindFirstOf, "BCS_MainGameSubsystem")
    if ok and sub and pcall(function() return sub:IsValid() end) and sub:IsValid() then
        log_trace("SNAPSHOT: " .. describe_subsystem(sub))
    else
        log_trace("SNAPSHOT: No active BCS_MainGameSubsystem found.")
    end
end

function M.setup(config)
    write_to_file = (config == nil) or (config.trace_to_file ~= false)
    trace_file_path = resolve_trace_path()
    log_trace("Tracer initialized -> " .. tostring(trace_file_path))

    -- BCS_MainGameSubsystem lifecycle & turn state
    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:Start", "MainGame:Start",
        function(self)
            log_trace("MainGame:Start -> " .. describe_subsystem(unwrap(self)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:End", "MainGame:End",
        function(self)
            log_trace("MainGame:End -> " .. describe_subsystem(unwrap(self)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:AddCurrentTurn", "MainGame:AddCurrentTurn",
        function(self)
            local s = unwrap(self)
            log_trace("MainGame:AddCurrentTurn (pre) turn=" .. tostring(safe_prop(s, "CurrentTurn")))
        end,
        function(self)
            local s = unwrap(self)
            log_trace("MainGame:AddCurrentTurn (post) -> " .. describe_subsystem(s))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:ResetCurrentTurn", "MainGame:ResetCurrentTurn",
        function(self)
            log_trace("MainGame:ResetCurrentTurn -> " .. describe_subsystem(unwrap(self)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:RestartRoundForDraw", "MainGame:RestartRoundForDraw",
        function(self)
            log_trace("MainGame:RestartRoundForDraw -> " .. describe_subsystem(unwrap(self)))
        end)

    -- Deck & Glass setup
    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:InitDrinkDeck", "MainGame:InitDrinkDeck",
        function(self)
            log_trace("MainGame:InitDrinkDeck (pre)")
        end,
        function(self)
            log_trace("MainGame:InitDrinkDeck (post) deck=" .. safe_array_len(safe_prop(unwrap(self), "DrinkDeck")))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:SetupDrinkDeck", "MainGame:SetupDrinkDeck",
        function(self)
            log_trace("MainGame:SetupDrinkDeck (pre)")
        end,
        function(self)
            log_trace("MainGame:SetupDrinkDeck (post) deck=" .. safe_array_len(safe_prop(unwrap(self), "DrinkDeck")))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:ShuffleDrinkDeck", "MainGame:ShuffleDrinkDeck",
        function(self)
            log_trace("MainGame:ShuffleDrinkDeck deck=" .. safe_array_len(safe_prop(unwrap(self), "DrinkDeck")))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:TakeDrinkFromDeck", "MainGame:TakeDrinkFromDeck",
        function(self, ...)
            log_trace("MainGame:TakeDrinkFromDeck (pre) deck=" .. safe_array_len(safe_prop(unwrap(self), "DrinkDeck")))
        end,
        function(self, ...)
            local args = { ... }
            local ret = args[#args]
            log_trace("MainGame:TakeDrinkFromDeck (post) result=" .. safe_name(unwrap(ret)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:AddDrinkToPlayerHand", "MainGame:AddDrinkToPlayerHand",
        function(self, drink)
            log_trace("MainGame:AddDrinkToPlayerHand drink=" .. safe_name(unwrap(drink)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:PlayPlayerDrinkToBoard", "MainGame:PlayPlayerDrinkToBoard",
        function(self, drink, ...)
            log_trace("MainGame:PlayPlayerDrinkToBoard drink=" .. safe_name(unwrap(drink)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:AddGlassToBoard", "MainGame:AddGlassToBoard",
        function(self, ...)
            local args = { ... }
            local desc = {}
            for i = 1, #args do desc[i] = safe_name(unwrap(args[i])) end
            log_trace("MainGame:AddGlassToBoard args=[" .. table.concat(desc, ", ") .. "]")
        end)

    -- Femme Soule skills / tricks
    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:SelectRandomFamSkillItem", "MainGame:SelectRandomFamSkillItem",
        function(self)
            log_trace("MainGame:SelectRandomFamSkillItem (pre)")
        end,
        function(self, ...)
            local args = { ... }
            local ret = args[#args]
            log_trace("MainGame:SelectRandomFamSkillItem (post) result=" .. safe_name(unwrap(ret)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:ApplyFamSkill", "MainGame:ApplyFamSkill",
        function(self, skill, ...)
            log_trace("MainGame:ApplyFamSkill skill=" .. safe_name(unwrap(skill)))
        end)

    safe_hook("/Script/Bacchus.BCS_MainGameSubsystem:NotifyTrickUsed", "MainGame:NotifyTrickUsed",
        function(self, ...)
            local args = { ... }
            local desc = {}
            for i = 1, #args do desc[i] = safe_name(unwrap(args[i])) end
            log_trace("MainGame:NotifyTrickUsed args=[" .. table.concat(desc, ", ") .. "]")
        end)

    -- AI Glass Picker & Glass Selection
    safe_hook("/Script/Bacchus.BCS_BartenderSelectGlassAlgorithmDataAsset:SelectGlass", "AI:SelectGlass",
        function(self, ...)
            local args = { ... }
            local desc = {}
            for i = 1, #args do desc[i] = safe_name(unwrap(args[i])) end
            log_trace("AI:SelectGlass (pre) args=[" .. table.concat(desc, ", ") .. "]")
        end,
        function(self, ...)
            local args = { ... }
            local ret = args[#args]
            log_trace("AI:SelectGlass (post) chosen=" .. safe_name(unwrap(ret)))
        end)

    safe_hook("/Script/Bacchus.BCS_ChobiCommand_WaitSelectGlass:HandleGlassSelected", "WaitSelectGlass:HandleGlassSelected",
        function(self, glass, ...)
            local cmd = unwrap(self)
            local cand_len = safe_array_len(safe_prop(cmd, "CandidateGlasses"))
            log_trace(string.format("WaitSelectGlass:HandleGlassSelected glass=%s candidates=%s",
                safe_name(unwrap(glass)), cand_len))
        end)

    -- Drinker status & skill activation
    safe_hook("/Script/Bacchus.BCS_DrinkerStatusComponent:Drink", "DrinkerStatus:Drink",
        function(self, ...)
            local comp = unwrap(self)
            local owner = safe_prop(comp, "OwnerDrinker")
            log_trace(string.format("DrinkerStatus:Drink (pre) owner=%s alc=%s/%s",
                safe_name(owner),
                tostring(safe_prop(comp, "AlcoholCurrent")),
                tostring(safe_prop(comp, "AlcoholMax"))))
        end,
        function(self, ...)
            local comp = unwrap(self)
            local owner = safe_prop(comp, "OwnerDrinker")
            log_trace(string.format("DrinkerStatus:Drink (post) owner=%s alc=%s/%s",
                safe_name(owner),
                tostring(safe_prop(comp, "AlcoholCurrent")),
                tostring(safe_prop(comp, "AlcoholMax"))))
        end)

    safe_hook("/Script/Bacchus.BCS_DrinkerStatusComponent:Bust", "DrinkerStatus:Bust",
        function(self)
            local comp = unwrap(self)
            log_trace("DrinkerStatus:Bust owner=" .. safe_name(safe_prop(comp, "OwnerDrinker")))
        end)

    safe_hook("/Script/Bacchus.BCS_DrinkerSkillComponent:ActivateSkillItem", "DrinkerSkill:ActivateSkillItem",
        function(self, skill, ...)
            local comp = unwrap(self)
            local ok_o, owner = pcall(function() return comp:GetOwner() end)
            log_trace(string.format("DrinkerSkill:ActivateSkillItem owner=%s skill=%s",
                ok_o and safe_name(owner) or "?",
                safe_name(unwrap(skill))))
        end)

    -- State machine & glass selection/placement hooks
    safe_hook("/Script/Bacchus.BCS_MainGameStateAbility:TransitionToNextState", "StateAbility:TransitionToNextState",
        function(self)
            local ab = unwrap(self)
            local state_name = safe_prop(ab, "StateName")
            local ok_t, sn_str = pcall(function() return state_name:ToString() end)
            local next_cls = safe_prop(ab, "NextStateAbilityClass")
            log_trace(string.format("StateAbility:TransitionToNextState self=%s state=%s next=%s",
                safe_name(ab),
                ok_t and tostring(sn_str) or tostring(state_name),
                safe_name(next_cls)))
        end)

    safe_hook("/Script/Bacchus.BCS_Glass:Select", "Glass:Select",
        function(self, ...)
            local g = unwrap(self)
            local args = { ... }
            local desc = {}
            for i = 1, #args do desc[i] = safe_name(unwrap(args[i])) end
            log_trace(string.format("Glass:Select (pre) glass=%s drink=%s selectedBy=%s args=[%s]",
                safe_name(g),
                safe_name(safe_prop(g, "DrinkData")),
                safe_name(safe_prop(g, "SelectedBy")),
                table.concat(desc, ", ")))
        end,
        function(self, ...)
            local g = unwrap(self)
            log_trace(string.format("Glass:Select (post) glass=%s drink=%s selectedBy=%s",
                safe_name(g),
                safe_name(safe_prop(g, "DrinkData")),
                safe_name(safe_prop(g, "SelectedBy"))))
        end)

    safe_hook("/Script/Bacchus.BCS_GlassPlacementHandler:Shuffle", "GlassPlacement:Shuffle",
        function(self)
            local h = unwrap(self)
            log_trace("GlassPlacement:Shuffle (pre) count=" .. safe_array_len(safe_prop(h, "GlassesOnBoard")))
        end,
        function(self)
            local h = unwrap(self)
            log_trace("GlassPlacement:Shuffle (post) count=" .. safe_array_len(safe_prop(h, "GlassesOnBoard")))
        end)

    safe_hook("/Script/Bacchus.BCS_GlassPlacementHandler:TakeSelectedGlass", "GlassPlacement:TakeSelectedGlass",
        function(self, ...)
            local args = { ... }
            local desc = {}
            for i = 1, #args do desc[i] = safe_name(unwrap(args[i])) end
            log_trace("GlassPlacement:TakeSelectedGlass (pre) args=[" .. table.concat(desc, ", ") .. "]")
        end,
        function(self, ...)
            local args = { ... }
            local ret = args[#args]
            log_trace("GlassPlacement:TakeSelectedGlass (post) result=" .. safe_name(unwrap(ret)))
        end)

    -- F8 on-demand live state snapshot
    if type(RegisterKeyBind) == "function" and Key and Key.F8 then
        local ok, err = pcall(function()
            RegisterKeyBind(Key.F8, function()
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(M.snapshot_state)
                else
                    M.snapshot_state()
                end
            end)
        end)
        if ok then
            log_trace("Registered F8 keybind for live BCS_MainGameSubsystem snapshot.")
        else
            log_trace("Failed to register F8 keybind: " .. tostring(err))
        end
    end
end

return M
