-- Golf Membership for GTA VI 1.0.2.1 (VISE, offline single-player)
--
-- Buy a membership at either private golf club with in-game cash.
-- Members can walk the grounds without club security treating them as
-- trespassers, and can have a golf cart brought to them.
--
-- Install: put this file in the game's `scripts` folder.
-- Use:     press the prompt at the club, or F8 anywhere on the grounds.

local GameUI = require("game_ui")
local PromptHub = require("prompt_hub")

-- ============================ Settings: edit these ===========================

local MENU_KEY = "F8"

-- days = in-game days. A tier with no `days` never expires.
local TIERS = {
    { id = "day", name = "Day pass", price = 500, days = 1 },
    { id = "month", name = "Monthly", price = 5000, days = 30 },
    { id = "lifetime", name = "Lifetime", price = 50000 },
}

-- desk   = where the prompt appears.
-- center = middle of the grounds; radius = how far (metres) the perks reach.
-- The positions come from VISE's own map catalog. The radii are estimates.
local CLUBS = {
    {
        id = "leaf_links",
        name = "Leaf Links",
        desk = { 753.5, 2343.4, 8.2 },
        center = { 763.9, 2308.8 },
        radius = 450,
    },
    {
        id = "mount_hailes",
        name = "Mount Hailes",
        desk = { -1147.3, 5338.4, 35.5 },
        center = { -1137.4, 5274.2 },
        radius = 500,
    },
}

local DESK_RANGE = 5 -- metres
local GUNFIRE_PENALTY_S = 120 -- shooting on the grounds loses protection this long
local CART_COOLDOWN_S = 60

-- =============================================================================

local WALLET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY
local BANK = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
-- The bank balance on screen is BANK plus this second account.
local BANK_SECONDARY = 0x3CC9BCDC
local ACCOUNTS = { WALLET, BANK, BANK_SECONDARY } -- the order money is taken in
local CART_MODEL = "0x7859CDC26928CE2D" -- caddy (Maibatsu Caddy)
local MODEL_TIMEOUT_S = 5
local MODEL_KEEP_S = 3
local SECONDS_PER_DAY = 86400

local LAW_FLAGS = {
    -- Guards ask trespassers to leave even when the law ignores them, so
    -- everyone on the grounds has to ignore the player too.
    "PLAYER::SET_EVERYONE_IGNORE_PLAYER",
    "LAW::_SET_ALL_PEDS_IGNORE_PED_CRIMES",
    "LAW::_SET_ALL_LAW_IGNORE_PED",
    "LAW::_SUPPRESS_LAW_REACTIONS_TO_PED",
}

local protected_ped = nil -- the ped whose law flags this script has set
local penalty_left = 0
local cart_cooldown = 0
local cart_order = nil
local refresh_left = 0
local was_dead = false
local away_for = 0
local announced = nil -- the last status the player was told

local function log(message)
    vise.log("golf_membership: " .. message)
end

local function say(title, body)
    local id, why = GameUI.hint(title, body, 6)
    if not id then
        log(title .. ": " .. body .. " (no hint box: " .. tostring(why) .. ")")
    end
end

-- Returns the native's first result, or nil if the call failed.
local function call(name, signature, ...)
    local ok, result = pcall(vise.native.call, name, signature, ...)
    if not ok then
        return nil
    end
    return result
end

local function dollars(amount)
    local text = tostring(amount)
    while true do
        local changed, count = string.gsub(text, "^(%d+)(%d%d%d)", "%1,%2")
        text = changed
        if count == 0 then
            return "$" .. text
        end
    end
end

-- ------------------------------- Membership ----------------------------------

local function today()
    local seconds = call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i32")
    if type(seconds) ~= "number" or seconds <= 0 then
        return nil
    end
    return seconds / SECONDS_PER_DAY
end

local function tier_by_id(id)
    for _, tier in ipairs(TIERS) do
        if tier.id == id then
            return tier
        end
    end
    return nil
end

-- Returns the saved membership if it is valid right now, otherwise nil.
local function active_membership()
    local saved = vise.storage.get("membership")
    if type(saved) ~= "table" then
        return nil
    end
    if saved.expires == nil then
        return saved -- lifetime
    end
    local now = today()
    -- The clock can go back (a checkpoint or an older save); that keeps the membership.
    if now == nil or now >= saved.expires then
        return nil
    end
    return saved
end

local function describe(membership)
    if membership.expires == nil then
        return "Lifetime member."
    end
    local days = membership.expires - (today() or membership.expires)
    if days < 2 then
        local hours = math.max(1, math.ceil(days * 24))
        return hours .. (if hours == 1 then " in-game hour left." else " in-game hours left.")
    end
    return math.ceil(days) .. " in-game days left."
end

-- ---------------------------------- Money ------------------------------------

local function add_cash(bucket, amount)
    local balance = call("VISE::_ADD_CASH", "u32,i64->i64", bucket, amount)
    if type(balance) ~= "number" or balance < 0 then
        return nil
    end
    return balance
end

-- Makes the bank balance on screen match after a payment or refund.
local function refresh_bank_display()
    call("VISE::_GET_BANK_BALANCE", "u32->i64", 1)
end

-- Puts back every payment in the list. Returns false if any of them failed.
local function refund(payments)
    local all_ok = true
    for _, payment in ipairs(payments) do
        if add_cash(payment.account, payment.amount) == nil then
            all_ok = false
            log("refund of " .. dollars(payment.amount) .. " failed")
        end
    end
    refresh_bank_display()
    return all_ok
end

-- Takes the price from the wallet first, then the bank, splitting it if needed.
-- Returns the list of payments, or nil and a reason.
local function charge(price)
    local balances = {}
    local total = 0
    local readable = false
    for i, account in ipairs(ACCOUNTS) do
        local balance = add_cash(account, 0)
        readable = readable or balance ~= nil
        balances[i] = balance or 0
        total += balances[i]
    end
    if not readable then
        return nil, "Your money can't be read right now. Try again in a moment."
    end
    if total < price then
        log("not enough money: wallet " .. balances[1] .. ", bank " .. balances[2] .. " + " .. balances[3])
        return nil, "That costs " .. dollars(price) .. ". You have " .. dollars(total) .. " in your wallet and bank."
    end

    local payments = {}
    local owed = price
    for i, account in ipairs(ACCOUNTS) do
        local amount = math.min(owed, balances[i])
        if amount > 0 then
            local after = add_cash(account, -amount)
            if after ~= balances[i] - amount then
                -- Give back whatever did leave this account, then the earlier ones.
                if after ~= nil and after < balances[i] then
                    table.insert(payments, { account = account, amount = balances[i] - after })
                end
                return nil, if refund(payments)
                    then "The payment didn't go through. You weren't charged."
                    else "The payment failed, and some of it couldn't be refunded."
            end
            table.insert(payments, { account = account, amount = amount })
            owed -= amount
        end
    end
    refresh_bank_display()
    return payments
end

local function buy(tier, club)
    local current = active_membership()
    if current ~= nil and current.expires == nil then
        say(club.name, "You're already a lifetime member.")
        return
    end

    local now = today()
    if now == nil then
        say(club.name, "The game clock can't be read right now. You weren't charged.")
        return
    end

    local record = { tier = tier.id, bought = now }
    if tier.days ~= nil then
        if current ~= nil then
            record.bought = current.bought
            record.expires = current.expires + tier.days -- renewing adds time
        else
            record.expires = now + tier.days
        end
    end

    local payments, why = charge(tier.price)
    if payments == nil then
        say(club.name, why)
        return
    end

    local ok, saved = pcall(vise.storage.set, "membership", record)
    if not ok or saved == false then
        local refunded = refund(payments)
        say(club.name, if refunded
            then "The membership couldn't be saved. You've been refunded."
            else "The membership couldn't be saved, and the refund failed.")
        log("saving the membership failed: " .. tostring(saved))
        return
    end

    announced = "active" -- the message below covers it
    refresh_left = 0
    say("Welcome to " .. club.name, tier.name .. " paid: " .. dollars(tier.price) .. ". " .. describe(record))
end

-- -------------------------------- Golf cart ----------------------------------

local function release_cart_model()
    call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", CART_MODEL)
end

local function order_cart(club)
    if cart_order ~= nil or cart_cooldown > 0 then
        say(club.name, "The valet is busy. Try again in a minute.")
        return
    end
    call("STREAMING::REQUEST_MODEL", "u64->", CART_MODEL)
    cart_order = { phase = "load", waited = 0, club = club }
end

local function update_cart(dt, ped, x, y, z)
    cart_cooldown = math.max(0, cart_cooldown - dt)
    local order = cart_order
    if order == nil then
        return
    end
    order.waited += dt

    if order.phase == "made" then
        -- Keep the model loaded until the cart has surely appeared.
        if order.waited > MODEL_KEEP_S then
            release_cart_model()
            cart_order = nil
        end
        return
    end

    local taken = 0
    if call("STREAMING::HAS_MODEL_LOADED", "u64->b", CART_MODEL) then
        local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
        taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", CART_MODEL,
            x - math.sin(heading) * 5, y + math.cos(heading) * 5, z + 0.5, heading)
    end

    if taken == 1 then
        order.phase = "made"
        order.waited = 0
        cart_cooldown = CART_COOLDOWN_S
        say(order.club.name, "Your cart is here.")
    elseif taken ~= 0 or order.waited > MODEL_TIMEOUT_S then
        release_cart_model()
        cart_order = nil
        say(order.club.name, "No cart is available right now.")
    end
end

-- ---------------------------------- Menus ------------------------------------

local function open_menu(rows, actions)
    local ok, why = GameUI.menu(rows, {
        on_select = function(row)
            local action = actions[row]
            if action ~= nil then
                action()
            end
        end,
    })
    if not ok then
        log("the menu didn't open: " .. tostring(why))
    end
end

local function open_confirm(tier, club)
    open_menu({ "Pay " .. dollars(tier.price), "Cancel" }, {
        function()
            buy(tier, club)
        end,
    })
end

local function open_club_menu(club)
    if GameUI.is_menu_open() then
        return
    end
    if vise.native.resolve("VISE::_ADD_CASH") == nil then
        say(club.name, "This version of VISE can't take payments. Please update it.")
        return
    end

    local rows, actions = {}, {}
    local membership = active_membership()

    if membership ~= nil then
        table.insert(rows, "Bring me a cart")
        table.insert(actions, function()
            order_cart(club)
        end)
    end
    if membership == nil or membership.expires ~= nil then
        for _, tier in ipairs(TIERS) do
            table.insert(rows, tier.name .. " - " .. dollars(tier.price))
            table.insert(actions, function()
                open_confirm(tier, club)
            end)
        end
    end
    table.insert(rows, "Leave")

    say(club.name, if membership ~= nil then describe(membership) else "Choose a membership.")
    open_menu(rows, actions)
end

-- -------------------------------- Protection ---------------------------------

local function set_law_flags(ped, on)
    for _, name in ipairs(LAW_FLAGS) do
        call(name, "h,b->", ped, on)
    end
end

local function stop_protection()
    if protected_ped ~= nil then
        set_law_flags(protected_ped, false)
        protected_ped = nil
    end
end

-- The wanted level, after forgiving one star picked up while already covered:
-- that is what the guards report for not leaving. Anyone who arrives wanted,
-- reaches two stars or fires a gun gets no such help. Returns nil if unreadable.
local function wanted_level(ped)
    local level = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
    if level == 1 and protected_ped == ped and penalty_left <= 0 and active_membership() ~= nil then
        call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
        log("cleared a one-star wanted level picked up by a covered member")
        return 0
    end
    return level
end

-- Why the player is or isn't protected on the grounds.
local function protection_status(ped)
    if vise.storage.get("membership") == nil then
        return "none"
    end
    if today() == nil then
        return "unknown"
    end
    if active_membership() == nil then
        return "expired"
    end
    if penalty_left > 0 then
        return "gunfire"
    end
    -- A membership never hides you from a police chase that's already on.
    local level = wanted_level(ped)
    if level == nil then
        return "unknown"
    end
    if level > 0 then
        return "wanted"
    end
    return "active"
end

-- Says the status once on arrival, and again whenever it changes.
local function announce(status, club)
    if status == announced then
        return
    end
    announced = status
    log(club.name .. ": protection status is " .. status)
    if status == "active" then
        say(club.name, describe(active_membership()) .. " Security will leave you alone.")
    elseif status == "expired" then
        say(club.name, "Your membership has expired. Renew it with " .. MENU_KEY .. ".")
    elseif status == "gunfire" then
        say(club.name, "Members don't shoot on the course. Security is off your side for now.")
    elseif status == "wanted" then
        say(club.name, "Your membership won't help while you're wanted.")
    end
end

local function update_protection(dt, ped, club)
    if call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true then
        if not was_dead then
            log("player died; protection will be set again after respawning")
        end
        was_dead = true
        stop_protection()
        return
    end
    if was_dead then
        -- Start clean after a death, so the flags are switched on afresh.
        was_dead = false
        stop_protection()
        penalty_left = 0
        refresh_left = 0
        announced = nil
    end

    penalty_left = math.max(0, penalty_left - dt)
    if club == nil then
        stop_protection()
        refresh_left = 0
        away_for += dt
        if away_for > 10 then
            announced = nil
        end
        return
    end
    away_for = 0

    if call("PED::IS_PED_SHOOTING", "h->b", ped) == true then
        penalty_left = GUNFIRE_PENALTY_S
        refresh_left = 0
    end
    if protected_ped ~= nil and protected_ped ~= ped then
        stop_protection()
        refresh_left = 0
    end

    refresh_left -= dt
    if refresh_left > 0 then
        return
    end
    refresh_left = 1

    local status = protection_status(ped)
    if status == "active" then
        set_law_flags(ped, true)
        protected_ped = ped
    else
        stop_protection()
    end
    announce(status, club)
end

-- ---------------------------------- Loop -------------------------------------

local function club_at(x, y)
    for _, club in ipairs(CLUBS) do
        local dx, dy = x - club.center[1], y - club.center[2]
        if dx * dx + dy * dy <= club.radius * club.radius then
            return club
        end
    end
    return nil
end

for _, club in ipairs(CLUBS) do
    PromptHub.register({
        id = "golf_membership_" .. club.id,
        pos = club.desk,
        range = DESK_RANGE,
        text = "GOLF MEMBERSHIP",
        cooldown_s = 1,
        when = function()
            return not GameUI.is_menu_open()
        end,
        on_press = function()
            open_club_menu(club)
        end,
    })
end

local menu_was_ours = false

vise.on_tick(function(dt)
    if not vise.native.available() then
        return
    end
    GameUI.update()
    PromptHub.tick(dt)

    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ped == nil or not vise.native.handle_valid(ped) then
        protected_ped = nil
        return
    end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not ok then
        return
    end

    local club = club_at(x, y)
    if club ~= nil and vise.input.just_pressed(MENU_KEY) then
        open_club_menu(club)
    end
    menu_was_ours = menu_was_ours or (club ~= nil and GameUI.is_menu_open())
    if club == nil and menu_was_ours then
        GameUI.close_menu()
        menu_was_ours = false
    end

    update_protection(dt, ped, club)
    update_cart(dt, ped, x, y, z)
end)

vise.on_unload(function()
    stop_protection()
    if cart_order ~= nil then
        release_cart_model()
    end
    PromptHub.clear()
    GameUI.close_all()
end)

log("loaded; visit a golf club, or press " .. MENU_KEY .. " on the grounds")
