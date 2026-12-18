
local function frames(n, dt) for _ = 1, n do G.tick(dt or 0.1) end end
local function eq(a, b, what) if a ~= b then error(what .. ": got " .. tostring(a) .. ", wanted " .. tostring(b), 2) end end
local function has(s) for _, h in G.hints do if string.find(h, s, 1, true) then return true end end return false end
local function pick(text)
    for i, r in G.menu.rows do if string.find(r, text, 1, true) then
        local m = G.menu; G.menu = nil; m.opts.on_select(i); return end end
    error("no row " .. text .. " in " .. table.concat(G.menu.rows, "|"), 2)
end
local function openmenu() G.key = true; G.tick(0.1); G.key = false; assert(G.menu, "menu did not open") end
local function flag() return G.law["PLAYER::SET_EVERYONE_IGNORE_PLAYER"] == true and G.law["LAW::_SET_ALL_LAW_IGNORE_PED"] == true and G.law["LAW::_SUPPRESS_LAW_REACTIONS_TO_PED"] == true end
local W, B, B2 = 0x96F2DE61, 0x545AA73A, 0x3CC9BCDC
local n = 0
local function test(name, f) G.hints = {}; f(); n += 1; print("PASS " .. name) end

test("F8 does nothing away from a club", function() G.pos = {0,0,0}; G.key = true; G.tick(0.1); G.key = false; eq(G.menu, nil, "menu") end)
test("non-member isn't protected", function() G.pos = {760,2310,8}; frames(20); eq(flag(), false, "flag") end)
test("can't afford", function() G.cash[W] = 200; G.cash[B] = 299; openmenu(); pick("Day pass"); pick("Pay $500"); eq(G.cash[W], 200, "wallet"); eq(G.store.membership, nil, "saved"); assert(has("You have $499")) end)
test("cancel costs nothing", function() G.cash[W] = 60000; openmenu(); pick("Monthly"); pick("Cancel"); eq(G.cash[W], 60000, "wallet") end)
test("failed save refunds", function() G.savefail = true; openmenu(); pick("Day pass"); pick("Pay"); eq(G.cash[W], 60000, "wallet"); G.savefail = false; assert(has("refunded")) end)
test("unreadable clock doesn't charge", function() local s = G.seconds; G.seconds = 0; openmenu(); pick("Day pass"); pick("Pay"); eq(G.cash[W], 60000, "wallet"); G.seconds = s end)
test("day pass charges wallet and protects", function() openmenu(); pick("Day pass"); pick("Pay"); eq(G.cash[W], 59500, "wallet"); frames(15); eq(flag(), true, "flag") end)
test("leaving removes protection", function() G.pos = {0,0,0}; frames(1); eq(flag(), false, "flag") end)
test("other club honours it", function() G.pos = {-1137,5274,35}; frames(15); eq(flag(), true, "flag") end)
test("wanted level removes protection", function() G.wanted = 2; frames(15); eq(flag(), false, "flag"); G.wanted = 0; frames(15); eq(flag(), true, "flag") end)
test("one star for not leaving is forgiven", function() G.wanted = 1; frames(15); eq(G.wanted, 0, "wanted"); eq(flag(), true, "flag") end)
test("arriving with one star is not forgiven", function() local p = G.pos; G.pos = {0,0,0}; frames(2); G.wanted = 1; G.pos = p; frames(15); eq(G.wanted, 1, "wanted"); eq(flag(), false, "flag"); G.wanted = 0; frames(15); eq(flag(), true, "flag") end)
test("gunfire penalty then recovery", function() G.shooting = true; frames(1); G.shooting = false; eq(flag(), false, "flag"); frames(1000); eq(flag(), false, "flag"); frames(250); eq(flag(), true, "flag") end)
test("dying clears the flags, respawning restores them", function() G.shooting = true; frames(1); G.shooting = false; G.dead = true; frames(1); eq(flag(), false, "flag"); G.dead = false; frames(2); eq(flag(), true, "flag") end)
test("character switch moves flags", function() G.ped = "B"; frames(15); eq(G.flags_by_ped.A["LAW::_SET_ALL_LAW_IGNORE_PED"], false, "old ped"); eq(flag(), true, "flag") end)
test("cart: spawns once, cooldown", function() openmenu(); pick("cart"); frames(10); eq(G.carts, 1, "carts"); openmenu(); pick("cart"); frames(10); eq(G.carts, 1, "carts"); frames(700); openmenu(); pick("cart"); frames(10); eq(G.carts, 2, "carts") end)
test("cart model that never loads gives up", function() frames(700); G.model = false; openmenu(); pick("cart"); frames(60); assert(has("No cart")); G.model = true end)
test("renewal adds time", function() local e = G.store.membership.expires; openmenu(); pick("Monthly"); pick("Pay"); eq(G.store.membership.expires, e + 30, "expiry") end)
test("clock going back keeps the membership", function() G.seconds -= 5*86400; frames(15); eq(flag(), true, "flag"); G.seconds += 5*86400; frames(15); eq(flag(), true, "flag") end)
test("expires", function() G.hints = {}; G.seconds += 32*86400; frames(15); eq(flag(), false, "flag"); assert(has("expired")) end)
test("splits across wallet and both bank accounts, lifetime lasts", function() G.cash[W] = 10; G.cash[B] = 15000; G.cash[B2] = 35000; openmenu(); pick("Lifetime"); pick("Pay $50,000"); eq(G.cash[W], 0, "wallet"); eq(G.cash[B], 0, "bank"); eq(G.cash[B2], 10, "second account"); G.seconds += 9000*86400; frames(15); eq(flag(), true, "flag") end)
test("lifetime menu sells nothing more", function() openmenu(); eq(#G.menu.rows, 2, "rows"); G.menu = nil end)
test("desk prompts open the menu", function() for _, p in G.prompts do p.on_press(); assert(G.menu); G.menu = nil end eq(#G.prompts, 2, "prompts") end)
test("unload clears flags", function() G.unload("removed"); eq(flag(), false, "flag") end)
print(n .. " passed")
