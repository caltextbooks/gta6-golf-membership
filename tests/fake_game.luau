
local G = { pos = {0,0,0}, ped = "A", cash = {}, store = {}, hints = {}, prompts = {}, law = {}, flags_by_ped = {A={},B={}},
    seconds = 800000000, wanted = 0, dead = false, shooting = false, model = true, carts = 0, key = false, savefail = false }
local native = {
    ["PLAYER::PLAYER_PED_ID"] = function(s) return G.ped end,
    ["ENTITY::GET_ENTITY_COORDS"] = function() return G.pos[1], G.pos[2], G.pos[3] end,
    ["ENTITY::GET_ENTITY_HEADING"] = function() return 1 end,
    ["CLOCK::_GET_SECONDS_SINCE_BASE_YEAR"] = function() return G.seconds end,
    ["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return G.wanted end,
    ["PLAYER::CLEAR_PLAYER_WANTED_LEVEL"] = function() G.wanted = 0 end,
    ["ENTITY::IS_ENTITY_DEAD"] = function() return G.dead end,
    ["PED::IS_PED_SHOOTING"] = function() return G.shooting end,
    ["STREAMING::REQUEST_MODEL"] = function() end,
    ["STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED"] = function() end,
    ["STREAMING::HAS_MODEL_LOADED"] = function() return G.model end,
    ["VISE::_CREATE_VEHICLE"] = function(m, x, y, z, h) assert(h); G.carts += 1; return 1 end,
    ["VISE::_ADD_CASH"] = function(b, d) G.cash[b] = math.clamp((G.cash[b] or 0) + d, 0, 999999999); return G.cash[b] end,
    ["VISE::_GET_BANK_BALANCE"] = function() return (G.cash[0x545AA73A] or 0) + (G.cash[0x3CC9BCDC] or 0) end,
}
for _, n in { "PLAYER::SET_EVERYONE_IGNORE_PLAYER", "LAW::_SET_ALL_PEDS_IGNORE_PED_CRIMES", "LAW::_SET_ALL_LAW_IGNORE_PED", "LAW::_SUPPRESS_LAW_REACTIONS_TO_PED" } do
    native[n] = function(ped, on) G.flags_by_ped[ped][n] = on; G.law = G.flags_by_ped[G.ped] end
end
local vise = {
    log = function(m) end,
    on_tick = function(f) G.tick = f end,
    on_unload = function(f) G.unload = f end,
    input = { just_pressed = function() return G.key end },
    storage = { get = function(k) return G.store[k] end, set = function(k, v) if G.savefail then return false end G.store[k] = v return true end },
    native = { available = function() return true end, handle_valid = function(h) return h ~= nil end, resolve = function(n) return native[n] and "0x1" end,
        call = function(n, sig, ...) return (native[n] or error("unknown native " .. n))(...) end },
}
local modules = {
    game_ui = { hint = function(t, b) table.insert(G.hints, t .. ": " .. b) return 1 end, update = function() end,
        menu = function(rows, opts) G.menu = { rows = rows, opts = opts } return true end,
        is_menu_open = function() return G.menu ~= nil end, close_menu = function() G.menu = nil end, close_all = function() end },
    prompt_hub = { register = function(s) table.insert(G.prompts, s) end, tick = function() end, clear = function() end },
}
local function require(n) return modules[n] or error("no module " .. n) end
