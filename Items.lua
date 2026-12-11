-- Bag Ledger, the list itself: what's in the bags, what kind of thing each item is, what it's worth,
-- which are pinned, and the order they're shown in. No windows here, so this runs outside the game.
--
--   I.Scan()                    reads the bags (call when they change)
--   I.ScanBank()                reads the bank (only while it is open: I.bankOpen); I.ForgetBank() empties it
--   I.BankSlots()               the bank's bag slots: which are bought, the bag in each, the next one's price
--   I.Rows(opts)                -> rows, totals. opts = { tab, search, sort = { key, desc }, place }. An item in
--                               several stacks is a line a stack (`part`, `whole`), unless folded; `fold` is
--                               "open" on the first of them, "shut" on a folded item's one line
--   I.Slots(place)              -> { free, total, groups = { { label, free, total }, ... } }
--   I.FreeSlot(id, place)       -> bag, slot of the first empty slot in an ordinary bag
--   I.BagState(), I.SortMoves(state, refused) -> the next pass of sorting the bags (see Sorting the bags)
--   `place` is "bank" for the bank's list; anything else (nil) is the bags'. The bank has no "New" section
--   and no order of acquiring: nothing is kept about it between visits.
--   I.Pinned(id), I.TogglePin(id)
--   I.HasAuctions()             Auctionator is installed (the auction columns exist only then)
--
-- A row: { key, id, link, name, icon, quality, count, stacks, bag, slot, bound, type, sub, class,
--          vendor, vendorTotal, auction, auctionTotal, auctionAge, pinned, new, starts, locked, loading }
-- `bag, slot` is the stack a click on the row acts on (the smallest, so part stacks go first); `stack` is
-- how many are in it.

local _, ns = ...
local Try = ns.Try

local I = {}
ns.Items = I

----------------------------------------------------------------------
-- Kinds of item. Forever uses Classic's item classes; these are the ones that matter while levelling.
-- `tab` is the tab a kind is listed under (besides All).
----------------------------------------------------------------------

I.TYPES = {
  { key = "gear", label = "Gear", tab = "gear", color = { 0.62, 0.80, 1.00 } },
  { key = "ammo", label = "Ammo", tab = "quiver", color = { 0.93, 0.77, 0.52 } },
  { key = "food", label = "Food & drink", tab = "use", color = { 0.62, 0.90, 0.52 } },
  { key = "potion", label = "Potion", tab = "use", color = { 1.00, 0.56, 0.62 } },
  { key = "bandage", label = "Bandage", tab = "use", color = { 1.00, 0.86, 0.72 } },
  { key = "scroll", label = "Scroll", tab = "use", color = { 0.95, 0.92, 0.70 } },
  { key = "consumable", label = "Consumable", tab = "use", color = { 0.86, 0.86, 0.86 } },
  { key = "reagent", label = "Reagent", tab = "craft", color = { 0.96, 0.80, 0.42 } },
  { key = "profession", label = "Profession", tab = "craft", color = { 0.80, 0.68, 1.00 } },
  { key = "quest", label = "Quest", tab = "quest", color = { 1.00, 0.90, 0.25 } },
  { key = "key", label = "Key", color = { 0.86, 0.86, 0.86 } },
  { key = "bag", label = "Bag", color = { 0.86, 0.86, 0.86 } },
  { key = "other", label = "Other", color = { 0.86, 0.86, 0.86 } },
  { key = "junk", label = "Junk", tab = "junk", color = { 0.62, 0.62, 0.62 } },
}
I.TYPE = {}
for order, t in ipairs(I.TYPES) do
  t.order = order
  I.TYPE[t.key] = t
end

I.TABS = {
  { key = "all", label = "All" },
  { key = "gear", label = "Gear" },
  { key = "use", label = "Consumables" },
  { key = "craft", label = "Crafting" },
  { key = "quest", label = "Quest" },
  -- arrows and bullets, just before Junk (the user, 2026-12-05); shown only to a character who has some, or
  -- a quiver; named after the bag: "Quiver" or "Ammo Pouch" (I.AmmoTabName)
  { key = "quiver", label = "Quiver" },
  { key = "junk", label = "Junk" },
}

-- Profession tools the game files under something else (a Mining Pick is an axe, a rod a trade good).
local TOOLS = {
  [2901] = "Mining", [7005] = "Skinning", [5956] = "Blacksmithing", [6219] = "Engineering", [10498] = "Engineering",
  [6218] = "Enchanting", [6339] = "Enchanting", [11130] = "Enchanting", [11145] = "Enchanting", [16207] = "Enchanting",
  [9149] = "Alchemy", [4471] = "Campfire",
}

local POTIONS = { [1] = "Potion", [2] = "Elixir", [3] = "Flask" }
local MISC = { [2] = "Pet", [3] = "Holiday", [5] = "Mount" }

-- The kind of an item and a word that narrows it ("Gear", "Chest"; "Potion", "Elixir").
-- `subName` is the game's own name for the item's subclass, `slotName` the slot it's worn in.
-- `sells`: a vendor pays for it, it isn't bound and it starts no quest. The game files some old drops
-- under Quest that are only vendor fodder (Soft Bushy Tail: 7s 45c, stacks of 5); those are Junk (the
-- user, 2026-12-05). Real quest items are bound or worth nothing to a vendor.
function I.TypeOf(id, class, sub, quality, isQuest, name, subName, slotName, sells)
  if subName == "" then subName = nil end
  if slotName == "" then slotName = nil end
  if sells and class == 12 then return "junk", nil end
  if isQuest or class == 12 then return "quest", nil end
  if TOOLS[id] then return "profession", TOOLS[id] end
  if type(name) == "string" and (name:find("^Waylaid Crate") or name:find("^Sealed .*Crate")) then return "profession", "Crate" end
  if quality == 0 then return "junk", (class == 2 or class == 4) and (slotName or subName) or nil end
  if class == 2 then
    if sub == 20 then return "profession", "Fishing" end
    return "gear", subName or slotName
  end
  if class == 4 then return "gear", slotName or subName end
  if class == 6 then return "ammo", subName end
  if class == 0 then
    if sub == 5 then return "food", nil end
    if POTIONS[sub] then return "potion", sub ~= 1 and POTIONS[sub] or nil end
    if sub == 7 then return "bandage", nil end
    if sub == 4 then return "scroll", nil end
    if sub == 6 then return "consumable", "Enhancement" end
    if sub == 0 or sub == 14 or sub == 15 then return "consumable", "Device" end
    return "consumable", nil
  end
  if class == 7 or class == 5 then return "reagent", class == 7 and subName or nil end
  if class == 9 then
    if sub == 0 then return "other", "Book" end
    return "profession", subName or "Recipe"
  end
  if class == 1 or class == 11 then return "bag", (class == 11 or (sub and sub > 0)) and subName or nil end
  if class == 13 then return "key", nil end
  if class == 15 then
    if sub == 1 then return "reagent", nil end
    return "other", MISC[sub]
  end
  return "other", nil
end

----------------------------------------------------------------------
-- The game
----------------------------------------------------------------------

local function Container() return type(C_Container) == "table" and C_Container or {} end

local function ItemInfo(what)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  return Try(f, what)
end

local function ItemInstant(what)
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  return Try(f, what)
end

----------------------------------------------------------------------
-- Professions: which one a crafting item belongs to. Professions.lua (generated) lists, for every item
-- a recipe uses, the professions that use it, the one it matters most to first. Of those, one the
-- character HAS comes first: Linen Cloth is Tailoring's, but First Aid's for someone with no Tailoring.
----------------------------------------------------------------------

local mine           -- [skill line] = true: the character's own professions
local profNames = {} -- [skill line] = name, in the game's language where it gives one

local function Mine()
  if mine then return mine end
  local out, any = {}, false
  if GetProfessions and GetProfessionInfo then
    local found = { Try(GetProfessions) }
    for i = 1, 6 do
      if found[i] then
        local name, _, _, _, _, _, line = Try(GetProfessionInfo, found[i])
        if type(line) == "number" then
          out[line], any = true, true
          if type(name) == "string" and name ~= "" then profNames[line] = name end
        end
      end
    end
  end
  if any then mine = out end -- an empty answer isn't kept (the game can answer empty while loading)
  return out
end

-- The character's professions are read again (a profession learned or dropped).
function I.ForgetProfessions() mine = nil end

function I.ProfessionName(line)
  if profNames[line] then return profNames[line] end
  local name = C_TradeSkillUI and Try(C_TradeSkillUI.GetTradeSkillDisplayName, line)
  if type(name) ~= "string" or name == "" then name = ns.PROFESSIONS and ns.PROFESSIONS[line] end
  profNames[line] = name
  return name
end

-- For a trade good no recipe in the data uses: the profession its kind ("Leather", "Herb") goes to.
local BY_KIND = { [1] = 202, [2] = 202, [3] = 202, [5] = 197, [6] = 165, [7] = 186, [8] = 185, [9] = 171, [12] = 333 }

-- The profession a material belongs to (its skill line), whether the character has it, and every
-- profession that uses it. Nil for one no profession uses.
function I.ProfessionOf(id, class, sub)
  local lines = {}
  local text = ns.usedIn and ns.usedIn[id]
  if text then
    for line in text:gmatch("%d+") do lines[#lines + 1] = tonumber(line) end
  end
  if #lines == 0 and class == 7 and BY_KIND[sub] then lines[1] = BY_KIND[sub] end
  if #lines == 0 then return nil end
  local own = Mine()
  for _, line in ipairs(lines) do
    if own[line] then return line, true, lines end
  end
  return lines[1], false, lines
end

-- A profession by its English name (the tools' list above): its name here, and whether it's the character's.
local function ByEnglish(word)
  for line, name in pairs(ns.PROFESSIONS or {}) do
    if name == word then return I.ProfessionName(line), Mine()[line] == true end
  end
  return word, false
end

-- The bags that count: the backpack and the four bags, then the reagent bag when there is one.
function I.Bags()
  local out = { 0, 1, 2, 3, 4 }
  local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if type(reagent) == "number" and reagent > 4 then out[#out + 1] = reagent end
  return out, reagent
end

----------------------------------------------------------------------
-- Prices
----------------------------------------------------------------------

local function Api()
  local addon = _G.Auctionator
  local api = type(addon) == "table" and type(addon.API) == "table" and addon.API.v1
  return type(api) == "table" and api or nil
end

function I.HasAuctions()
  local api = Api()
  return api ~= nil and (api.GetAuctionPriceByItemLink ~= nil or api.GetAuctionPriceByItemID ~= nil)
end

local auctionCache, auctionCacheAt = {}, 0
I.PRICE_CACHE = 30 -- seconds a looked-up auction price is kept

function I.ForgetPrices() auctionCache = {} end

-- The lowest price Auctionator has seen for one, and how many days ago it saw it.
function I.Auction(link, id)
  local api = Api()
  if not api then return nil end
  local now = (GetTime and GetTime()) or 0
  if now - auctionCacheAt > I.PRICE_CACHE then auctionCache, auctionCacheAt = {}, now end
  local key = link or id
  local hit = auctionCache[key]
  if hit then return hit[1] or nil, hit[2] or nil end
  local price, age
  if link and api.GetAuctionPriceByItemLink then
    price = Try(api.GetAuctionPriceByItemLink, "BagLedger", link)
    if price and api.GetAuctionAgeByItemLink then age = Try(api.GetAuctionAgeByItemLink, "BagLedger", link) end
  end
  if not price and id and api.GetAuctionPriceByItemID then
    price = Try(api.GetAuctionPriceByItemID, "BagLedger", id)
    if price and api.GetAuctionAgeByItemID then age = Try(api.GetAuctionAgeByItemID, "BagLedger", id) end
  end
  if type(price) ~= "number" or price <= 0 then price = nil end
  if type(age) ~= "number" then age = nil end
  auctionCache[key] = { price or false, age or false }
  return price, age
end

----------------------------------------------------------------------
-- Pins
----------------------------------------------------------------------

function I.Pinned(id)
  return id ~= nil and ns.db ~= nil and ns.db.pins[id] == true
end

function I.TogglePin(id)
  if not (id and ns.db) then return false end
  if ns.db.pins[id] then ns.db.pins[id] = nil else ns.db.pins[id] = true end
  I.pinTurn = (I.pinTurn or 0) + 1 -- pinned rows go first: the window sorts afresh
  return ns.db.pins[id] == true
end

----------------------------------------------------------------------
-- Stacks. An item carried in several stacks is listed a line a stack, together, unless it has been
-- folded into one line (the arrow on its first line): BagLedgerDB.folds[itemID] = true, every character.
----------------------------------------------------------------------

function I.Folded(id)
  return id ~= nil and ns.db ~= nil and type(ns.db.folds) == "table" and ns.db.folds[id] == true
end

function I.ToggleFold(id)
  if not (id and ns.db) then return false end
  ns.db.folds = type(ns.db.folds) == "table" and ns.db.folds or {}
  if ns.db.folds[id] then ns.db.folds[id] = nil else ns.db.folds[id] = true end
  return ns.db.folds[id] == true
end

----------------------------------------------------------------------
-- New: what has come into the bags since the window last showed them. BagLedgerDB.seen[character][itemID]
-- = true for everything the window has shown (and what was worn then: gear taken off isn't news). An item
-- not in it is new, and stays new until the window is closed. One that leaves the bags is forgotten, so
-- the next one is new again. More of an item already carried isn't new.
----------------------------------------------------------------------

-- This character, as "First-Surname". Forever has no realms: every character has a first name and a
-- surname, and the name functions hand the surname back where retail puts the realm (or join it onto the
-- name). By first name alone, two characters named alike would share one record.
local function CharKey()
  local name, surname = Try(UnitFullName, "player")
  if type(name) ~= "string" or name == "" then name, surname = Try(UnitName, "player") end
  if type(name) ~= "string" or name == "" then return nil end
  if type(surname) ~= "string" then surname = nil end
  local first, joined = name:match("^(%S+)[%s%-]+(.+)$")
  if first then
    name = first
    if not surname or surname == "" then surname = joined end
  end
  if not surname or surname == "" then return name end
  return name .. "-" .. surname
end

-- This character's seen items. Nil until its bags have been read once: the first time, everything
-- carried counts as seen (I.Scan), so the section starts empty.
local function Seen(make)
  if not ns.db then return nil end
  local key = CharKey()
  if not key then return nil end
  ns.db.seen = type(ns.db.seen) == "table" and ns.db.seen or {}
  if make and type(ns.db.seen[key]) ~= "table" then ns.db.seen[key] = {} end
  return ns.db.seen[key]
end

local function Worn(into)
  if not GetInventoryItemID then return end
  for slot = 1, 19 do
    local id = Try(GetInventoryItemID, "player", slot)
    if type(id) == "number" then into[id] = true end
  end
end

function I.IsNew(id)
  local seen = Seen()
  return seen ~= nil and id ~= nil and seen[id] ~= true
end

local scan = { rows = {}, slots = { free = 0, total = 0, groups = {}, open = {} } }

-- Everything in the bags now has been seen (the window was closed). Nothing is done with bags that
-- read as empty of slots: the game hasn't loaded them.
function I.MarkSeen()
  if scan.slots.total == 0 then return end
  local seen = Seen(true)
  if not seen then return end
  for id in pairs(seen) do seen[id] = nil end
  for _, row in ipairs(scan.rows) do
    seen[row.id] = true
    row.new = false
  end
  Worn(seen)
end

-- Whether the game has loaded the bags: the backpack has slots, and so has every bag that is worn.
-- Before that a count means nothing.
local function BagsLoaded()
  local C = Container()
  local n = Try(C.GetContainerNumSlots, 0)
  if type(n) ~= "number" or n <= 0 then return false end
  for bag = 1, 4 do
    local inv = Try(C.ContainerIDToInventoryID, bag)
    local worn = inv and GetInventoryItemID and Try(GetInventoryItemID, "player", inv)
    if worn and (Try(C.GetContainerNumSlots, bag) or 0) <= 0 then return false end
  end
  return true
end

-- When each item was last acquired. BagLedgerDB.held[character][itemID] = { n = how many are carried,
-- at = when that count last went up (0: carried before this was first counted) }. A light count of the
-- bags (item and stack size only, no item data or prices), taken whenever they change, window open or
-- not. An item gone from the bags is dropped, and forgotten as seen (unless it's worn now), so getting
-- it again is news.
function I.Track()
  -- Not in the first seconds after login (the window sets I.settled): bags that are only partly there
  -- would read as items gone, and the rest as just got.
  if not ns.db or not I.settled then return end
  local key = CharKey()
  if not key or not BagsLoaded() then return end
  local C = Container()
  local counts = {}
  for _, bag in ipairs(I.Bags()) do
    for slot = 1, Try(C.GetContainerNumSlots, bag) or 0 do
      local info = Try(C.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and type(info.itemID) == "number" then
        counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
      end
    end
  end
  ns.db.held = type(ns.db.held) == "table" and ns.db.held or {}
  local held = ns.db.held[key]
  local first = type(held) ~= "table"
  if first then
    held = {}
    ns.db.held[key] = held
  end
  local now = time and time() or 0
  for id, n in pairs(counts) do
    local h = held[id]
    if type(h) ~= "table" then
      held[id] = { n = n, at = first and 0 or now }
    else
      if n > (h.n or 0) then h.at = now end
      h.n = n
    end
  end
  local seen, worn = Seen(), nil
  for id in pairs(held) do
    if not counts[id] then
      held[id] = nil
      if seen and seen[id] then
        if not worn then
          worn = {}
          Worn(worn)
        end
        if not worn[id] then seen[id] = nil end
      end
    end
  end
end

-- When the item was last acquired (0 when that isn't known).
function I.Got(id)
  local key = ns.db and type(ns.db.held) == "table" and CharKey()
  local h = key and ns.db.held[key] and ns.db.held[key][id]
  return type(h) == "table" and h.at or 0
end

----------------------------------------------------------------------
-- Reading the bags
----------------------------------------------------------------------


-- What a special bag holds ("Quiver", "Herb Bag"), from the bag item itself.
local function BagKind(bag, reagent)
  if bag == reagent then return "Reagent bag" end
  local C = Container()
  local inv = Try(C.ContainerIDToInventoryID, bag)
  local link = inv and Try(GetInventoryItemLink, "player", inv)
  if link then
    local _, _, subName = ItemInstant(link)
    if type(subName) == "string" and subName ~= "" then return subName end
  end
  return "Special bag"
end

local function NameFromLink(link)
  return type(link) == "string" and link:match("%[(.-)%]") or nil
end

local function Empty()
  return { rows = {}, slots = { free = 0, total = 0, groups = {}, open = {}, ammoBags = {} } }
end

-- Reads a list of containers into rows and free slots. `kindOf(bag, reagent)` names a special bag.
local function Read(bags, reagent, kindOf)
  local C = Container()
  local byKey, rows = {}, {}
  local slots = { free = 0, total = 0, groups = {}, open = {} } -- open: every free slot of the ordinary bags, { bag, slot }
  slots.ammoBags = {} -- [bag] = 1 (a quiver: arrows) or 2 (an ammo pouch: bullets)
  local groups = {}
  local loading = false
  for _, bag in ipairs(bags) do
    local n = Try(C.GetContainerNumSlots, bag) or 0
    if n > 0 then
      local _, family = Try(C.GetContainerNumFreeSlots, bag)
      local special = bag == reagent or (type(family) == "number" and family ~= 0)
      local group
      if family == 1 or family == 2 then slots.ammoBags[bag] = family end
      if special then
        local label = kindOf(bag, reagent)
        group = groups[label]
        if not group then
          -- a quiver (family 1: arrows) or an ammo pouch (2: bullets) takes only that
          group = { label = label, free = 0, total = 0, open = {}, ammo = (family == 1 or family == 2) and family or nil }
          groups[label] = group
          slots.groups[#slots.groups + 1] = group
        end
      end
      for slot = 1, n do
        local info = Try(C.GetContainerItemInfo, bag, slot)
        if type(info) == "table" and info.itemID then
          local id, link = info.itemID, info.hyperlink
          local key = (link or tostring(id)) .. (info.isBound and "|b" or "")
          local row = byKey[key]
          if not row then
            local name, _, quality, _, _, _, _, stackSize, _, _, sell = ItemInfo(link or id)
            local _, _, subName, equipLoc, icon, class, sub = ItemInstant(id)
            local missing = name == nil
            if missing then
              loading = true
              if C_Item and C_Item.RequestLoadItemDataByID then Try(C_Item.RequestLoadItemDataByID, id) end
            end
            quality = info.quality or quality or 1
            local questInfo = Try(C.GetContainerItemQuestInfo, bag, slot)
            local isQuest = type(questInfo) == "table" and (questInfo.isQuestItem or questInfo.questID ~= nil) or false
            -- an item that starts a quest you haven't accepted (the game's own bags mark it with a "!")
            local starts = type(questInfo) == "table" and type(questInfo.questID) == "number" and questInfo.questID > 0
              and not questInfo.isActive
            name = name or NameFromLink(link) or ("Item " .. id)
            local slotName = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or nil
            local sells = not info.isBound and not info.hasNoValue and type(sell) == "number" and sell > 0
              and not (type(questInfo) == "table" and type(questInfo.questID) == "number" and questInfo.questID > 0)
            local kind, narrow = I.TypeOf(id, class, sub, quality, isQuest, name, subName, type(slotName) == "string" and slotName or nil, sells)
            -- crafting items: the profession they belong to and every one that uses them (for the tooltip and
            -- the search). A material's Type is just "Reagent" (the user, 2026-12-04): no word after it.
            local prof, profMine, profs
            if kind == "reagent" then
              local line, own, lines = I.ProfessionOf(id, class, sub)
              if line then
                prof, profMine = I.ProfessionName(line), own
                if #lines > 1 then
                  profs = {}
                  for i = 1, math.min(#lines, 6) do profs[i] = I.ProfessionName(lines[i]) end
                end
              end
              narrow = nil
            elseif kind == "profession" then
              if narrow == "Crate" then prof = "Crates"
              elseif TOOLS[id] or narrow == "Fishing" then prof, profMine = ByEnglish(narrow)
              elseif narrow ~= "Recipe" then
                prof = narrow -- a recipe: the game's own word for its profession
                for line in pairs(Mine()) do
                  if I.ProfessionName(line) == prof then profMine = true end
                end
              end
            end
            row = {
              key = key, id = id, link = link, name = name, icon = info.iconFileID or icon, quality = quality,
              count = 0, stacks = {}, bound = info.isBound and true or false, type = kind, sub = narrow,
              class = type(subName) == "string" and subName or nil, -- the game's own word for it ("Leather", "Mail"): the order within a kind
              vendor = (not info.hasNoValue and type(sell) == "number" and sell > 0) and sell or nil,
              pinned = I.Pinned(id), loading = missing, starts = starts and true or false,
              prof = prof, profMine = profMine and true or false, profs = profs,
              maxStack = type(stackSize) == "number" and stackSize > 1 and stackSize or nil, -- how many fit in one slot
            }
            if not row.bound and kind ~= "quest" then row.auction, row.auctionAge = I.Auction(link, id) end
            byKey[key] = row
            rows[#rows + 1] = row
          end
          local count = info.stackCount or 1
          row.count = row.count + count
          row.stacks[#row.stacks + 1] = { bag = bag, slot = slot, count = count, locked = info.isLocked and true or false }
        else
          if special then
            group.free = group.free + 1
            group.open[#group.open + 1] = { bag, slot }
          else
            slots.free = slots.free + 1
            slots.open[#slots.open + 1] = { bag, slot }
          end
        end
      end
      if special then group.total = group.total + n else slots.total = slots.total + n end
    end
  end
  for _, row in ipairs(rows) do
    -- the stack a click acts on: the smallest, then the first
    local pick = row.stacks[1]
    for _, s in ipairs(row.stacks) do
      if s.count < pick.count then pick = s end
    end
    row.bag, row.slot, row.locked, row.stack = pick.bag, pick.slot, pick.locked, pick.count
    row.vendorTotal = row.vendor and row.vendor * row.count or nil
    row.auctionTotal = row.auction and row.auction * row.count or nil
  end
  return { rows = rows, slots = slots, loading = loading }
end

function I.Scan()
  I.Track()
  local bags, reagent = I.Bags()
  scan = Read(bags, reagent, BagKind)
  if scan.slots.total > 0 then
    local seen = Seen()
    if not seen then
      I.MarkSeen() -- the first time for this character: what's carried already isn't news
    else
      Worn(seen)
    end
  end
  return scan
end

----------------------------------------------------------------------
-- The bank. Forever's bank is the game's tabbed one used the old way: the first tab is the bank itself,
-- every other tab is a bag slot, which holds nothing until a bag is put in it. The slots are bought in
-- order. Its containers can be read only while the bank is open (I.bankOpen, set by the window), and
-- nothing about it is kept afterwards.
----------------------------------------------------------------------

local bankScan = Empty()

local function BankType()
  return Enum and Enum.BankType and Enum.BankType.Character
end

-- The bank's containers: the bank itself, then its bag slots.
function I.BankBags()
  local out = {}
  local index = Enum and Enum.BagIndex
  if type(index) ~= "table" then return out end
  for i = 1, 9 do
    local bag = index["CharacterBankTab_" .. i]
    if type(bag) == "number" then out[#out + 1] = bag end
  end
  return out
end

-- The container whose slots are the bank's bag slots (its slot n holds the bag of tab n).
local function BagHolder()
  local index = Enum and Enum.BagIndex
  return type(index) == "table" and index.Characterbanktab or nil
end

local function BankBagKind(bag)
  local holder, first = BagHolder(), I.BankBags()[1]
  local link = holder and first and Try(Container().GetContainerItemLink, holder, bag - first + 1)
  if link then
    local _, _, subName = ItemInstant(link)
    if type(subName) == "string" and subName ~= "" then return subName end
  end
  return "Special bag"
end

function I.ScanBank()
  if not I.bankOpen then return bankScan end
  bankScan = Read(I.BankBags(), nil, BankBagKind)
  return bankScan
end

function I.ForgetBank() bankScan = Empty() end

-- The bank's bag slots, for the strip under its list:
--   { slots = { { n, bought, bag (its container), holder, id, icon, link, quality, total, free }, ... },
--     bought, max, and, when another slot can be bought: cost, canAfford, next (which slot that is) }
function I.BankSlots()
  local out = { slots = {}, bought = 0, max = 0 }
  local B, kind = type(C_Bank) == "table" and C_Bank or nil, BankType()
  if not (B and kind ~= nil) then return out end
  local C = Container()
  local max = Try(B.FetchMaxNumBankTabs, kind)
  local tabs = Try(B.FetchPurchasedBankTabData, kind)
  if type(max) ~= "number" or type(tabs) ~= "table" then return out end
  local holder, first = BagHolder(), I.BankBags()[1]
  out.max, out.bought = max, #tabs
  for n = 2, max do -- slot 1 is the bank itself
    local slot = { n = n, bought = tabs[n] ~= nil, bag = first and first + n - 1 or nil, holder = holder }
    if slot.bought and holder then
      local info = Try(C.GetContainerItemInfo, holder, n)
      if type(info) == "table" then
        slot.id, slot.icon, slot.link, slot.quality = info.itemID, info.iconFileID, info.hyperlink, info.quality
      end
      local total = slot.bag and Try(C.GetContainerNumSlots, slot.bag)
      local free = slot.bag and Try(C.GetContainerNumFreeSlots, slot.bag)
      slot.total = type(total) == "number" and total or 0
      slot.free = type(free) == "number" and free or 0
    end
    out.slots[#out.slots + 1] = slot
  end
  -- Another slot can be bought while fewer than the most are bought: the game's own bank window asks
  -- nothing more (`OnShowOrHideBagCost` in Forever's BankFrame.lua). Up to 0.2.1 this also asked
  -- `C_Bank.CanPurchaseBankTab`, and in game the buy button never showed (the user, 2026-12-11: "there's
  -- now way to buy a bank slot??"). Its answer is only noted (`out.can`).
  local count = Try(B.FetchNumPurchasedBankTabs, kind)
  if type(count) ~= "number" then count = #tabs end
  out.can = Try(B.CanPurchaseBankTab, kind)
  out.bought = count
  if count < max then
    -- None bought: the first bank slot (the game's word; it holds the bank's own slots) is free, and the game's own window buys it when it
    -- shows, but Bag Ledger keeps that window parked out of sight, so it never does (the user, 2026-12-11,
    -- at a bank for the first time: "I HAVE NO BANK ACCOUNT"). `first`: the buy button buys that one.
    out.next, out.first = count + 1, count == 0
    local data = Try(B.FetchNextPurchasableBankTabData, kind)
    if type(data) == "table" and type(data.tabCost) == "number" then
      out.cost, out.canAfford = data.tabCost, data.canAfford ~= false
    else
      out.canAfford = true -- no price given: the game's question will say it
    end
  end
  return out
end

local function ScanOf(place)
  if place == "bank" then return bankScan end
  return scan
end

function I.Slots(place) return ScanOf(place).slots end
function I.Loading(place) return ScanOf(place).loading == true end

-- A quiver or ammo pouch among the bags (with `free`: one with room).
function I.Quiver(free)
  for _, g in ipairs(scan.slots.groups) do
    if g.ammo and (not free or g.open[1]) then return g end
  end
  return nil
end

-- Which kind of ammo bag an item belongs in: 1 (a quiver) for arrows, 2 (an ammo pouch) for bullets.
local function AmmoFamily(id)
  if not id then return nil end
  local _, _, _, _, _, class, sub = ItemInstant(id)
  return class == 6 and (sub == 2 and 1 or sub == 3 and 2) or nil
end

-- The ammo tab's name (the user, 2026-12-05: "relative to whether its a quiver or pouch"): the ammo bag
-- carried, else what the ammo is (bullets: "Ammo Pouch"); "Quiver" when nothing says.
function I.AmmoTabName(place)
  if place ~= "bank" then
    local g = I.Quiver()
    if g then return g.ammo == 2 and "Ammo Pouch" or "Quiver" end
  end
  local arrows, bullets = 0, 0
  for _, row in ipairs(ScanOf(place).rows) do
    local f = AmmoFamily(row.id)
    if f == 1 then arrows = arrows + row.count elseif f == 2 then bullets = bullets + row.count end
  end
  return bullets > arrows and "Ammo Pouch" or "Quiver"
end

-- Where arrows or bullets (`id`, the item held) belong: a free slot in a quiver or ammo pouch of their
-- kind. Nil for anything else, and with no room there.
function I.QuiverSlot(id)
  local want = AmmoFamily(id)
  if not want then return nil end
  for _, g in ipairs(scan.slots.groups) do
    if g.ammo == want and g.open[1] then return g.open[1][1], g.open[1][2] end
  end
  return nil
end

----------------------------------------------------------------------
-- Sorting the bags (the user, 2026-12-05: "a sort bag feature, that puts stuff in there optimal spots /
-- stacks stuff. ammo in ammo bag. stacks on stacks"). I.BagState() reads every slot; I.SortMoves(state,
-- refused) (no game calls) gives the moves of the next pass, { { fromBag, fromSlot, toBag, toSlot, id },
-- ... }: no slot is in two of them, so they can all go in one frame. The window sends them, waits until
-- the game lets go of the items, and asks again until nothing is left. Each pass does the first of these
-- that has something to do:
--   1. stacks: part stacks of one item go together, onto the one in a special bag if there is one (a
--      quiver's arrows never leave it), else the emptiest onto the fullest;
--   2. special bags: what a quiver, ammo pouch or profession bag takes (by the game's item family), or
--      the reagent bag (crafting reagents), goes from the ordinary bags into its free slots;
--   3. order: the ordinary bags in the list's own order of kinds (gear, ammo, food ... junk), then by
--      name, from the backpack's first slot on; the empty slots end up last.
-- Nothing in a special bag is moved out of it, and while anything is locked (a move the game hasn't
-- answered yet) there are no moves: the second value, `waiting`, says so.
----------------------------------------------------------------------

local function HasBit(mask, flag) return math.floor(mask / flag) % 2 == 1 end
local function Low(s) return type(s) == "string" and s:lower() or "" end

-- Whether an item of the game's item family `item` (a bit mask) goes in a bag of family `bag`.
local function FitsFamily(item, bag)
  if type(item) ~= "number" or type(bag) ~= "number" or item <= 0 or bag <= 0 then return false end
  local flag = 1
  while flag <= bag do
    if HasBit(bag, flag) and HasBit(item, flag) then return true end
    flag = flag * 2
  end
  return false
end
I.FitsFamily = FitsFamily

local facts = {} -- [itemID] = what sorting needs to know of it; kept once its data has loaded

local function SortFacts(id)
  local f = facts[id]
  if f then return f end
  local name, _, quality, _, _, _, _, stack, _, _, sell, _, _, _, _, _, isReagent = ItemInfo(id)
  local _, _, subName, equipLoc, _, class, sub = ItemInstant(id)
  local family = C_Item and C_Item.GetItemFamily and Try(C_Item.GetItemFamily, id) or (GetItemFamily and Try(GetItemFamily, id))
  if type(family) ~= "number" or family == 0 then family = AmmoFamily(id) or 0 end -- arrows a quiver's, bullets a pouch's
  local slotName = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or nil
  local kind, narrow = I.TypeOf(id, class, sub, quality or 1, false, name, subName, type(slotName) == "string" and slotName or nil,
    type(sell) == "number" and sell > 0) -- as the list files it (whether it's bound isn't known here)
  f = {
    id = id, max = type(stack) == "number" and stack > 0 and stack or 1, family = family,
    reagent = isReagent == true, container = class == 1 or class == 11, -- a bag is never put in a bag
    rank = I.TYPE[kind].order, sub = Low(narrow), class = Low(subName), quality = quality or 1, name = Low(name),
  }
  if name then facts[id] = f end -- not loaded yet: ask again next time
  return f
end

-- Every slot of the carried bags: { bags = { { bag, size, family, reagent, special }, ... },
-- slots = { [bag] = { [slot] = { id, count, locked, facts } } } }.
function I.BagState()
  local C = Container()
  local list, reagentBag = I.Bags()
  local state = { bags = {}, slots = {} }
  for _, bag in ipairs(list) do
    local n = Try(C.GetContainerNumSlots, bag) or 0
    if n > 0 then
      local _, family = Try(C.GetContainerNumFreeSlots, bag)
      family = type(family) == "number" and family or 0
      local b = { bag = bag, size = n, family = family, reagent = bag == reagentBag and family == 0 }
      b.special = family ~= 0 or b.reagent
      state.bags[#state.bags + 1] = b
      local slots = {}
      state.slots[bag] = slots
      for slot = 1, n do
        local info = Try(C.GetContainerItemInfo, bag, slot)
        if type(info) == "table" and type(info.itemID) == "number" then
          slots[slot] = { id = info.itemID, count = info.stackCount or 1, locked = info.isLocked and true or false, facts = SortFacts(info.itemID) }
        end
      end
    end
  end
  return state
end

-- Whether a special bag takes this item.
local function Takes(b, f)
  if f.container then return false end
  if b.reagent then return f.reagent end
  return FitsFamily(f.family, b.family)
end

-- 1. Part stacks together.
local function Merges(state)
  local groups, order = {}, {}
  for _, b in ipairs(state.bags) do
    for slot = 1, b.size do
      local it = state.slots[b.bag][slot]
      if it and it.facts.max > 1 and it.count < it.facts.max then
        local g = groups[it.id]
        if not g then
          g = {}
          groups[it.id] = g
          order[#order + 1] = it.id
        end
        g[#g + 1] = { bag = b.bag, slot = slot, count = it.count, home = b.special and 1 or 0 }
      end
    end
  end
  local moves = {}
  for _, id in ipairs(order) do
    local g = groups[id]
    if #g >= 2 then
      -- sources from the start, targets from the end: a stack in a special bag is always a target
      table.sort(g, function(a, b)
        if a.home ~= b.home then return a.home < b.home end
        if a.count ~= b.count then return a.count < b.count end
        if a.bag ~= b.bag then return a.bag > b.bag end
        return a.slot > b.slot
      end)
      local lo, hi = 1, #g
      while lo < hi do
        local from, to = g[lo], g[hi]
        if from.home <= to.home then moves[#moves + 1] = { from.bag, from.slot, to.bag, to.slot, id } end
        lo, hi = lo + 1, hi - 1
      end
    end
  end
  return moves
end

-- 2. Into the special bags.
local function Routes(state, refused)
  local moves, used = {}, {}
  for _, home in ipairs(state.bags) do
    if home.special then
      local free = {}
      for slot = 1, home.size do
        if not state.slots[home.bag][slot] then free[#free + 1] = slot end
      end
      if free[1] then
        local loose = {}
        for _, b in ipairs(state.bags) do
          if not b.special then
            for slot = 1, b.size do
              local it = state.slots[b.bag][slot]
              local key = b.bag .. ":" .. slot
              if it and not used[key] and not refused[it.id] and Takes(home, it.facts) then
                loose[#loose + 1] = { bag = b.bag, slot = slot, count = it.count, id = it.id, key = key }
              end
            end
          end
        end
        table.sort(loose, function(a, b) -- the biggest stacks first, then bag order
          if a.count ~= b.count then return a.count > b.count end
          if a.bag ~= b.bag then return a.bag < b.bag end
          return a.slot < b.slot
        end)
        for i = 1, math.min(#free, #loose) do
          local l = loose[i]
          used[l.key] = true
          moves[#moves + 1] = { l.bag, l.slot, home.bag, free[i], l.id }
        end
      end
    end
  end
  return moves
end

-- The order of the ordinary bags: kind, the word that narrows it, the game's word, rarest first, name,
-- the item, the bigger stack; the same item in two places keeps the one that's further up first.
local function Before(a, b)
  local fa, fb = a.it.facts, b.it.facts
  if fa.rank ~= fb.rank then return fa.rank < fb.rank end
  if fa.sub ~= fb.sub then return fa.sub < fb.sub end
  if fa.class ~= fb.class then return fa.class < fb.class end
  if fa.quality ~= fb.quality then return fa.quality > fb.quality end
  if fa.name ~= fb.name then return fa.name < fb.name end
  if a.it.id ~= b.it.id then return a.it.id < b.it.id end
  if a.it.count ~= b.it.count then return a.it.count > b.it.count end
  return a.pos < b.pos
end

-- 3. The ordinary bags in order. Item i belongs in place i. Each pass moves every item it can straight
-- to its place, swapping with what stands there, with no place touched twice; what's left waits for the
-- next pass.
local function Order(state)
  local spots, items = {}, {}
  for _, b in ipairs(state.bags) do
    if not b.special then
      for slot = 1, b.size do
        spots[#spots + 1] = { b.bag, slot }
        local it = state.slots[b.bag][slot]
        if it then items[#items + 1] = { it = it, pos = #spots } end
      end
    end
  end
  table.sort(items, Before)
  local at = {} -- place -> index in items, as the moves leave things
  for i, d in ipairs(items) do at[d.pos] = i end
  local touched, moves = {}, {}
  for i = 1, #items do
    local d = items[i]
    if d.pos ~= i then
      local j = at[i]
      local other = j and items[j]
      if other and j > i and other.it.id == d.it.id then
        -- the same item already stands there: it takes this place in the order, and this one takes its
        items[i], items[j] = other, d
        at[i], at[d.pos] = i, j
      elseif other and other.it.id == d.it.id then
        -- the same item, further up: swapping them changes nothing
      elseif not touched[d.pos] and not touched[i] then
        touched[d.pos], touched[i] = true, true
        moves[#moves + 1] = { spots[d.pos][1], spots[d.pos][2], spots[i][1], spots[i][2], d.it.id }
        if j then
          other.pos = d.pos
          at[d.pos] = j
        else
          at[d.pos] = nil
        end
        at[i] = i
        d.pos = i
      end
    end
  end
  return moves
end

-- The moves of the next pass, and what they're for ("stack", "special", "order"). No moves: done, or
-- `waiting` (true) for the game to let go of something locked.
function I.SortMoves(state, refused)
  refused = refused or {}
  for _, b in ipairs(state.bags) do
    for slot = 1, b.size do
      local it = state.slots[b.bag][slot]
      if it and it.locked then return {}, true end
    end
  end
  local moves = Merges(state)
  if moves[1] then return moves, false, "stack" end
  moves = Routes(state, refused)
  if moves[1] then return moves, false, "special" end
  moves = Order(state)
  if moves[1] then return moves, false, "order" end
  return {}, false
end

-- Emptying the quiver or ammo pouch, to swap it (the user, 2026-12-06: "a special button that removes the
-- ammo from the bag, for when im swapping"): everything in a carried ammo bag (family 1 or 2) goes to the
-- ordinary bags, onto a part stack of the same ammo with room for all of it, else into a free slot.
-- Returns the moves of the next pass, `waiting` (something locked), and how many stacks have nowhere to go.
function I.EmptyMoves(state, refused)
  refused = refused or {}
  local ammo, plain = {}, {}
  for _, b in ipairs(state.bags) do
    for slot = 1, b.size do
      local it = state.slots[b.bag][slot]
      if it and it.locked then return {}, true, 0 end
    end
    if b.family == 1 or b.family == 2 then ammo[#ammo + 1] = b elseif not b.special then plain[#plain + 1] = b end
  end
  local moves, used, stuck = {}, {}, 0
  local function Target(it)
    for _, b in ipairs(plain) do -- a part stack of the same with room for it all
      for slot = 1, b.size do
        local there, key = state.slots[b.bag][slot], b.bag .. ":" .. slot
        if there and not used[key] and there.id == it.id and there.count + it.count <= (it.facts.max or 1) then
          used[key] = true
          return b.bag, slot
        end
      end
    end
    for _, b in ipairs(plain) do
      for slot = 1, b.size do
        local key = b.bag .. ":" .. slot
        if not state.slots[b.bag][slot] and not used[key] then
          used[key] = true
          return b.bag, slot
        end
      end
    end
  end
  for _, b in ipairs(ammo) do
    for slot = 1, b.size do
      local it = state.slots[b.bag][slot]
      if it then
        local bag, to = nil, nil
        if not refused[it.id] then bag, to = Target(it) end
        if bag then moves[#moves + 1] = { b.bag, slot, bag, to, it.id } else stuck = stuck + 1 end
      end
    end
  end
  return moves, false, stuck
end

-- Whether a carried quiver or ammo pouch holds anything (for the button that empties it).
function I.AmmoBagHolds()
  for _, g in ipairs(scan.slots.groups) do
    if g.ammo and g.total > g.free then return true end
  end
  return false
end

-- The free slot an item would go to: the first one in the ordinary bags; arrows and bullets (`id`) to
-- their quiver first.
function I.FreeSlot(id, place)
  if place == "bank" then
    local spot = bankScan.slots.open[1]
    if spot then return spot[1], spot[2] end
    return nil
  end
  local bag, slot = I.QuiverSlot(id)
  if bag then return bag, slot end
  local first = scan.slots.open[1]
  if first then return first[1], first[2] end
  return nil
end

-- Every free slot the list shows as an empty line, { bag, slot } each: the ordinary bags'; on the Quiver
-- tab the quiver's own (a character with ammo but no quiver gets the bags').
function I.OpenSlots(tab, place)
  if place == "bank" then return bankScan.slots.open end
  if tab == "quiver" and I.Quiver() then
    local out = {}
    for _, g in ipairs(scan.slots.groups) do
      if g.ammo then
        for _, spot in ipairs(g.open) do out[#out + 1] = spot end
      end
    end
    return out
  end
  return scan.slots.open
end

-- The junk stack a vendor pays the least for: what you'd throw away first to free a slot. Greys only,
-- never a pinned item, never a stack the game has locked. Same worth: the smaller stack, then the first.
function I.CheapestJunk()
  local best
  for _, row in ipairs(scan.rows) do
    if row.type == "junk" and row.quality == 0 and not row.pinned then
      for _, s in ipairs(row.stacks) do
        local value = (row.vendor or 0) * s.count
        if not s.locked and (not best or value < best.value or (value == best.value and s.count < best.count)) then
          best = { bag = s.bag, slot = s.slot, count = s.count, value = value, id = row.id, link = row.link, name = row.name, icon = row.icon }
        end
      end
    end
  end
  return best
end

----------------------------------------------------------------------
-- The list: filtered, sorted, new ones first, then pinned ones
----------------------------------------------------------------------

-- `recent` isn't a column: it is the All tab's own order, the item acquired last first.
I.SORTS = { type = true, name = true, count = true, vendor = true, vendorTotal = true, auction = true, auctionTotal = true, recent = true }
I.DEFAULT_SORT = "type"

-- A tab's own order: All by what was acquired last, the others by kind of item. The bank's are all by
-- kind: when something was put there isn't known.
function I.DefaultSort(tab, place)
  if place ~= "bank" and (tab == nil or tab == "all") then return { key = "recent", desc = true } end
  return { key = I.DEFAULT_SORT, desc = false }
end

local function Lower(s) return type(s) == "string" and s:lower() or "" end

-- What a row is compared by for a sort key; nil sorts last whichever way the column runs.
local function Value(row, key)
  if key == "name" then return Lower(row.name) end
  if key == "type" then return I.TYPE[row.type].order end
  if key == "recent" then return row.got or 0 end
  return row[key]
end

local function Tie(a, b)
  -- within the same value: kind, then rarest first, then name, then the bigger pile
  local ta, tb = I.TYPE[a.type].order, I.TYPE[b.type].order
  if ta ~= tb then return ta < tb end
  local sa, sb = Lower(a.sub), Lower(b.sub)
  if sa ~= sb then return sa < sb end
  local ca, cb = Lower(a.class), Lower(b.class) -- the game's own word for it: cloth with cloth, leather with leather
  if ca ~= cb then return ca < cb end
  if a.quality ~= b.quality then return a.quality > b.quality end
  local na, nb = Lower(a.name), Lower(b.name)
  if na ~= nb then return na < nb end
  if a.count ~= b.count then return a.count > b.count end
  return a.key < b.key
end

-- The search finds only what the line itself says: the item's name, or the words in its Type cell
-- ("Reagent", "Ammo Arrow", "Profession Skinning"). Nothing hidden counts (the user, 2026-12-04: "typing
-- in leather pulls up simple wood": Leatherworking is one of the professions that use it, and the search
-- used to look through those, and through the game's own word for the item's kind).
function I.Matches(row, tab, search)
  if tab and tab ~= "all" and I.TYPE[row.type].tab ~= tab then return false end
  if search and search ~= "" then
    local s = search:lower()
    local cell = I.TYPE[row.type].label:lower()
    if row.sub then cell = cell .. " " .. Lower(row.sub) end
    if not (Lower(row.name):find(s, 1, true) or cell:find(s, 1, true)) then return false end
  end
  return true
end

function I.Rows(opts)
  opts = opts or {}
  local sort = opts.sort and I.SORTS[opts.sort.key] and opts.sort or I.DefaultSort(opts.tab, opts.place)
  local key, desc = sort.key, sort.desc and true or false
  local out = {}
  local from, bank = ScanOf(opts.place), opts.place == "bank"
  local totals = { count = 0, items = 0, vendor = 0, auction = 0, pinned = 0, new = 0, all = #from.rows }
  for _, row in ipairs(from.rows) do
    row.pinned = I.Pinned(row.id)
    row.new = not bank and I.IsNew(row.id)
    row.got = bank and 0 or I.Got(row.id)
    if I.Matches(row, opts.tab, opts.search) then
      out[#out + 1] = row
      totals.items = totals.items + 1
      totals.count = totals.count + row.count
      totals.vendor = totals.vendor + (row.vendorTotal or 0)
      totals.auction = totals.auction + (row.auctionTotal or 0)
      if row.pinned then totals.pinned = totals.pinned + 1 end
      if row.new then totals.new = totals.new + 1 end
    end
  end
  table.sort(out, function(a, b)
    if a.new ~= b.new then return a.new end -- what's new, then what's pinned, then the rest
    if not a.new and a.pinned ~= b.pinned then return a.pinned end
    local va, vb = Value(a, key), Value(b, key)
    if va ~= vb then
      if va == nil then return false end
      if vb == nil then return true end
      if desc then return va > vb end
      return va < vb
    end
    return Tie(a, b)
  end)
  -- `keep` (item key -> place in the list last time): items already listed keep their order, so a stack
  -- sold or used doesn't make the lines jump (the user, 2026-12-06: "i dont like how stacks of items jump
  -- around as i'm vendoring them"). An item new to the list takes its sorted place among them.
  local keep = opts.keep
  if keep then
    local at, kept = {}, {}
    for i, row in ipairs(out) do
      if keep[row.key] then
        at[#at + 1] = i
        kept[#kept + 1] = row
      end
    end
    table.sort(kept, function(a, b) return keep[a.key] < keep[b.key] end)
    for n, i in ipairs(at) do out[i] = kept[n] end
  end
  totals.ranks = {}
  for i, row in ipairs(out) do totals.ranks[row.key] = i end
  -- an item in several stacks: a line a stack, together, unless it's folded into one
  local list = {}
  for _, row in ipairs(out) do
    local n = #row.stacks
    row.parts, row.part = n, nil
    if n > 1 and not I.Folded(row.id) then
      row.fold = nil
      for i, st in ipairs(row.stacks) do
        list[#list + 1] = setmetatable({
          count = st.count, stack = st.count, bag = st.bag, slot = st.slot, locked = st.locked,
          vendorTotal = row.vendor and row.vendor * st.count or false,
          auctionTotal = row.auction and row.auction * st.count or false,
          part = i, fold = i == 1 and "open" or false, whole = row,
        }, { __index = row })
      end
    else
      row.fold = n > 1 and "shut" or nil
      list[#list + 1] = row
    end
  end
  return list, totals
end

-- How many rows each tab would list (for greying out an empty tab).
function I.TabCounts(place)
  local from = ScanOf(place)
  local counts = { all = #from.rows }
  for _, row in ipairs(from.rows) do
    local tab = I.TYPE[row.type].tab
    if tab then counts[tab] = (counts[tab] or 0) + 1 end
  end
  return counts
end
