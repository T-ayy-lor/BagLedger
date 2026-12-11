-- Bag Ledger: your bags as a spreadsheet. One row per item: how many, what it is, what a vendor pays
-- and what the auction house lists it for (each, and for the lot). Pinned items stay at the top.
-- This file: small helpers, the saved data, events.
--
-- BagLedgerDB.pins[itemID] = true      pinned items (every character)
-- BagLedgerDB.seen[character][itemID]  what the window has shown that character (anything else is new)
-- BagLedgerDB.held[character][itemID]  { n = how many carried, at = when that last went up }
-- BagLedgerDB.folds[itemID] = true     items whose stacks are folded into one line (every character)
-- BagLedgerDB.sorts[tab] = { key, desc, turned }   a tab sorted by a column (none: the tab's own order)
-- BagLedgerDB.tab                      the type tab last shown
-- BagLedgerDB.ui                       open, pos (the window), minimap (the button's place)
-- BagLedgerDB.bank                     the bank's window: pos, height, tab, sorts (nothing in the bank is saved)
-- BagLedgerDB.errors                   the addon's last 30 errors
-- BagLedgerDB.client                   facts about the running client: layers (the first row's frame levels), hovered (a row got the mouse),
--                                      bankBuy (the game's answers about buying bank bag slots)

local ADDON, ns = ...

ns.VERSION = "0.2.2"
ns.ICON = [[Interface\Icons\INV_Misc_Bag_08]]

local unpackSafe = unpack or table.unpack

-- True for a value addons are allowed to read (the game hides some values during combat).
function ns.Plain(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

-- Calls a game function safely. Returns nothing if it's missing or errors.
function ns.Try(f, ...)
  if type(f) ~= "function" then return nil end
  local function pack(...) return select("#", ...), { ... } end
  local n, r = pack(pcall(f, ...))
  if not r[1] then return nil end
  if issecretvalue then
    for i = 2, n do
      if r[i] ~= nil and issecretvalue(r[i]) then r[i] = nil end
    end
  end
  return unpackSafe(r, 2, n)
end

function ns.Print(text)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe6b85cBag Ledger:|r " .. text) end
end

----------------------------------------------------------------------
-- Money. The window shows coins ("1 [gold] 20 [silver]"); tests and chat get letters ("1g 20s").
----------------------------------------------------------------------

local COINS = {
  [[|TInterface\MoneyFrame\UI-GoldIcon:12:12:1:0|t]],
  [[|TInterface\MoneyFrame\UI-SilverIcon:12:12:1:0|t]],
  [[|TInterface\MoneyFrame\UI-CopperIcon:12:12:1:0|t]],
}
local LETTERS = { "g", "s", "c" }

-- The two largest coins that aren't zero: a spreadsheet cell has no room for three, and nobody misses
-- the copper on a gold piece. `coins` = draw coin pictures instead of letters.
function ns.Money(copper, coins)
  if type(copper) ~= "number" then return "" end
  copper = math.floor(copper + 0.5)
  if copper <= 0 then return coins and ("0" .. COINS[3]) or "0c" end
  local parts = { math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100 }
  local marks, out = coins and COINS or LETTERS, {}
  for i = 1, 3 do
    if parts[i] > 0 and #out < 2 then
      local n = tostring(parts[i])
      if i == 1 and parts[i] >= 1000 and BreakUpLargeNumbers then n = BreakUpLargeNumbers(parts[i]) end
      out[#out + 1] = n .. marks[i]
    elseif #out > 0 then
      break -- "1g 5c" would read as if the silver were missing: stop at the first gap
    end
  end
  return table.concat(out, " ")
end

-- Your own gold, in full: every coin down to the copper ("128g 45s 30c"), coin pictures as tall as the text.
function ns.Purse(copper, coins)
  if type(copper) ~= "number" then copper = 0 end
  copper = math.max(0, math.floor(copper + 0.5))
  local parts = { math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100 }
  local out = {}
  for i = 1, 3 do
    if parts[i] > 0 or #out > 0 or i == 3 then
      local n = tostring(parts[i])
      if i == 1 and parts[i] >= 1000 and BreakUpLargeNumbers then n = BreakUpLargeNumbers(parts[i]) end
      -- size 0 = as tall as the text it sits in: a size in numbers came out half again as big beside
      -- the large font and was cut off top and bottom (seen in game 2026-12-01)
      out[#out + 1] = n .. (coins and COINS[i]:gsub(":12:12:1:0", ":0:0:2:0") or LETTERS[i])
    end
  end
  return table.concat(out, coins and "  " or " ")
end

----------------------------------------------------------------------
-- Saved data
----------------------------------------------------------------------

function ns.InitDB()
  local db = BagLedgerDB
  if type(db) ~= "table" then db = {} end
  db.addonVersion = ns.VERSION
  db.pins = type(db.pins) == "table" and db.pins or {}
  db.seen = type(db.seen) == "table" and db.seen or {}
  db.held = type(db.held) == "table" and db.held or {}
  db.folds = type(db.folds) == "table" and db.folds or {}
  db.sorts = type(db.sorts) == "table" and db.sorts or {}
  db.sort = nil -- before 0.2: one sort for every tab
  -- before 0.2: characters were saved as "<first name>-<realm>", and Forever has no realms, so every
  -- character with the same first name shared one ("Name-"). Those can't be told apart: dropped.
  for _, section in ipairs({ db.seen, db.held }) do
    for key in pairs(section) do
      if type(key) == "string" and key:sub(-1) == "-" then section[key] = nil end
    end
  end
  db.errors = type(db.errors) == "table" and db.errors or {}
  db.ui = type(db.ui) == "table" and db.ui or {}
  db.client = type(db.client) == "table" and db.client or {}
  BagLedgerDB = db
  ns.db = db
end

-- Keeps the last 30 errors in the saved data and passes each to the game's error handler.
function ns.Error(where, err)
  if ns.db then
    local list = ns.db.errors
    list[#list + 1] = { at = time(), where = tostring(where), err = tostring(err), version = ns.VERSION }
    while #list > 30 do table.remove(list, 1) end
  end
  local handler = geterrorhandler and geterrorhandler()
  if handler then pcall(handler, "Bag Ledger (" .. tostring(where) .. "): " .. tostring(err)) end
end

function ns.Run(where, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then ns.Error(where, err) end
  return ok
end

----------------------------------------------------------------------
-- Events: ns.On("EVENT", function(event, ...) end). Events this client doesn't have are skipped.
----------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    pcall(frame.RegisterEvent, frame, event)
  end
  list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do ns.Run(event, list[i], event, ...) end
end)

-- Events come in bursts: each key runs once, a moment after the first call.
local pending = {}

function ns.Later(key, delay, fn)
  if pending[key] then
    pending[key] = fn
    return
  end
  pending[key] = fn
  C_Timer.After(delay, function()
    local f = pending[key]
    pending[key] = nil
    if f then ns.Run(key, f) end
  end)
end

ns.On("ADDON_LOADED", function(_, name)
  if name == ADDON then ns.InitDB() end
end)
