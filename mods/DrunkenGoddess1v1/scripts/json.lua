-- Minimal pure-Lua JSON encoder/decoder (zero external dependencies).
local json = {}

local function escape_str(s)
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\b", "\\b")
    s = s:gsub("\f", "\\f")
    s = s:gsub("\n", "\\n")
    s = s:gsub("\r", "\\r")
    s = s:gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function is_array(tbl)
    local count = 0
    local max_idx = 0
    for k, _ in pairs(tbl) do
        if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
            return false, 0
        end
        count = count + 1
        if k > max_idx then max_idx = k end
    end
    return max_idx == count, count
end

local function encode_val(v)
    local t = type(v)
    if v == nil then
        return "null"
    elseif t == "boolean" then
        return v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        return tostring(v)
    elseif t == "string" then
        return escape_str(v)
    elseif t == "table" then
        local arr, len = is_array(v)
        local parts = {}
        if arr then
            for i = 1, len do
                parts[i] = encode_val(v[i])
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            for k, val in pairs(v) do
                parts[#parts + 1] = escape_str(tostring(k)) .. ":" .. encode_val(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

function json.encode(v)
    return encode_val(v)
end

-- Decoder
local function skip_ws(str, pos)
    local _, e = str:find("^[ \t\r\n]*", pos)
    return (e or pos - 1) + 1
end

local decode_val

local function decode_str(str, pos)
    -- pos points at opening quote
    pos = pos + 1
    local out = {}
    local len = #str
    while pos <= len do
        local c = str:sub(pos, pos)
        if c == '"' then
            return table.concat(out), pos + 1
        elseif c == "\\" then
            local nxt = str:sub(pos + 1, pos + 1)
            if nxt == '"' or nxt == "\\" or nxt == "/" then
                out[#out + 1] = nxt
            elseif nxt == "b" then out[#out + 1] = "\b"
            elseif nxt == "f" then out[#out + 1] = "\f"
            elseif nxt == "n" then out[#out + 1] = "\n"
            elseif nxt == "r" then out[#out + 1] = "\r"
            elseif nxt == "t" then out[#out + 1] = "\t"
            elseif nxt == "u" then
                local hex = str:sub(pos + 2, pos + 5)
                local cp = tonumber(hex, 16)
                if cp and cp < 128 then
                    out[#out + 1] = string.char(cp)
                else
                    out[#out + 1] = "?"
                end
                pos = pos + 4
            else
                out[#out + 1] = nxt
            end
            pos = pos + 2
        else
            out[#out + 1] = c
            pos = pos + 1
        end
    end
    error("Unterminated JSON string")
end

local function decode_num(str, pos)
    local s, e = str:find("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
    if not s then error("Invalid JSON number at " .. pos) end
    local num = tonumber(str:sub(s, e))
    if not num then error("Invalid JSON number at " .. pos) end
    return num, e + 1
end

local function decode_arr(str, pos)
    pos = skip_ws(str, pos + 1)
    local res = {}
    if str:sub(pos, pos) == "]" then return res, pos + 1 end
    while true do
        local val
        val, pos = decode_val(str, pos)
        res[#res + 1] = val
        pos = skip_ws(str, pos)
        local c = str:sub(pos, pos)
        if c == "]" then
            return res, pos + 1
        elseif c == "," then
            pos = skip_ws(str, pos + 1)
        else
            error("Expected ',' or ']' at " .. pos)
        end
    end
end

local function decode_obj(str, pos)
    pos = skip_ws(str, pos + 1)
    local res = {}
    if str:sub(pos, pos) == "}" then return res, pos + 1 end
    while true do
        if str:sub(pos, pos) ~= '"' then
            error("Expected string key at " .. pos)
        end
        local key
        key, pos = decode_str(str, pos)
        pos = skip_ws(str, pos)
        if str:sub(pos, pos) ~= ":" then
            error("Expected ':' at " .. pos)
        end
        pos = skip_ws(str, pos + 1)
        local val
        val, pos = decode_val(str, pos)
        res[key] = val
        pos = skip_ws(str, pos)
        local c = str:sub(pos, pos)
        if c == "}" then
            return res, pos + 1
        elseif c == "," then
            pos = skip_ws(str, pos + 1)
        else
            error("Expected ',' or '}' at " .. pos)
        end
    end
end

decode_val = function(str, pos)
    pos = skip_ws(str, pos)
    local c = str:sub(pos, pos)
    if c == '"' then return decode_str(str, pos)
    elseif c == "{" then return decode_obj(str, pos)
    elseif c == "[" then return decode_arr(str, pos)
    elseif c == "t" and str:sub(pos, pos + 3) == "true" then return true, pos + 4
    elseif c == "f" and str:sub(pos, pos + 4) == "false" then return false, pos + 5
    elseif c == "n" and str:sub(pos, pos + 3) == "null" then return nil, pos + 4
    else return decode_num(str, pos)
    end
end

function json.decode(str)
    if type(str) ~= "string" then return nil, "expected string" end
    local ok, val = pcall(decode_val, str, 1)
    if not ok then return nil, val end
    return val
end

return json
