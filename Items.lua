-- Bag Ledger, the list itself: what's in the bags, what kind of thing each item is, what it's worth,
-- which are pinned, and the order they're shown in. No windows here, so this runs outside the game.
--
--   I.Scan()                    reads the bags (call when they change)
--   I.Rows(opts)                -> rows, totals. opts = { tab, search, sort = { key, desc } }
--   I.Slots()                   -> { free, total, groups = { { label, free, total }, ... } }
--   I.FreeSlot()                -> bag, slot of the first empty slot in an ordinary bag
--   I.Pinned(id), I.TogglePin(id)
--   I.HasAuctions()             Auctionator is installed (the auction columns exist only then)
--
-- A row: { key, id, link, name, icon, quality, count, stacks, bag, slot, bound, type, sub, class,
--          vendor, vendorTotal, auction, auctionTotal, auctionAge, pinned, locked, loading }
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
  { key = "ammo", label = "Ammo", tab = "use", color = { 0.93, 0.77, 0.52 } },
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

-- The kind of an item and a word that narrows it ("Gear", "Chest"; "Reagent", "Leather").
-- `subName` is the game's own name for the item's subclass, `slotName` the slot it's worn in.
function I.TypeOf(id, class, sub, quality, isQuest, name, subName, slotName)
  if subName == "" then subName = nil end
  if slotName == "" then slotName = nil end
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
  return ns.db.pins[id] == true
end

----------------------------------------------------------------------
-- Reading the bags
----------------------------------------------------------------------

local scan = { rows = {}, slots = { free = 0, total = 0, groups = {} } }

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

function I.Scan()
  local C = Container()
  local bags, reagent = I.Bags()
  local byKey, rows = {}, {}
  local slots = { free = 0, total = 0, groups = {}, first = nil }
  local groups = {}
  local loading = false
  for _, bag in ipairs(bags) do
    local n = Try(C.GetContainerNumSlots, bag) or 0
    if n > 0 then
      local _, family = Try(C.GetContainerNumFreeSlots, bag)
      local special = bag == reagent or (type(family) == "number" and family ~= 0)
      local group
      if special then
        local label = BagKind(bag, reagent)
        group = groups[label]
        if not group then
          group = { label = label, free = 0, total = 0 }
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
            local name, _, quality, _, _, _, _, _, _, _, sell = ItemInfo(link or id)
            local _, _, subName, equipLoc, icon, class, sub = ItemInstant(id)
            local missing = name == nil
            if missing then
              loading = true
              if C_Item and C_Item.RequestLoadItemDataByID then Try(C_Item.RequestLoadItemDataByID, id) end
            end
            quality = info.quality or quality or 1
            local questInfo = Try(C.GetContainerItemQuestInfo, bag, slot)
            local isQuest = type(questInfo) == "table" and (questInfo.isQuestItem or questInfo.questID ~= nil) or false
            name = name or NameFromLink(link) or ("Item " .. id)
            local slotName = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or nil
            local kind, narrow = I.TypeOf(id, class, sub, quality, isQuest, name, subName, type(slotName) == "string" and slotName or nil)
            -- crafting items: the profession they belong to (the Type column names it), and every one that uses them
            local prof, profMine, profs
            if kind == "reagent" then
              local line, own, lines = I.ProfessionOf(id, class, sub)
              if line then
                prof, profMine = I.ProfessionName(line), own
                if #lines > 1 then
                  profs = {}
                  for i = 1, math.min(#lines, 6) do profs[i] = I.ProfessionName(lines[i]) end
                end
                narrow = prof or narrow
              end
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
              class = type(subName) == "string" and subName or nil, -- the game's own word for it ("Leather", "Mail"), for the search
              vendor = (not info.hasNoValue and type(sell) == "number" and sell > 0) and sell or nil,
              pinned = I.Pinned(id), loading = missing,
              prof = prof, profMine = profMine and true or false, profs = profs,
            }
            if not row.bound and kind ~= "quest" then row.auction, row.auctionAge = I.Auction(link, id) end
            byKey[key] = row
            rows[#rows + 1] = row
          end
          local count = info.stackCount or 1
          row.count = row.count + count
          row.stacks[#row.stacks + 1] = { bag = bag, slot = slot, count = count, locked = info.isLocked and true or false }
        else
          if special then group.free = group.free + 1 else
            slots.free = slots.free + 1
            if not slots.first then slots.first = { bag, slot } end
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
  scan = { rows = rows, slots = slots, loading = loading }
  return scan
end

function I.Slots() return scan.slots end
function I.Loading() return scan.loading == true end

function I.FreeSlot()
  local first = scan.slots.first
  if first then return first[1], first[2] end
  return nil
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

-- What kind of warning destroying an item deserves: its quality and whether it's a quest item.
function I.DestroyFacts(what)
  local name, link, quality = ItemInfo(what)
  local _, _, _, _, _, class = ItemInstant(what)
  return name, link, quality, class == 12
end

----------------------------------------------------------------------
-- The list: filtered, sorted, pinned ones first
----------------------------------------------------------------------

I.SORTS = { type = true, name = true, count = true, vendor = true, vendorTotal = true, auction = true, auctionTotal = true }
I.DEFAULT_SORT = "type"

local function Lower(s) return type(s) == "string" and s:lower() or "" end

-- What a row is compared by for a sort key; nil sorts last whichever way the column runs.
local function Value(row, key)
  if key == "name" then return Lower(row.name) end
  if key == "type" then return I.TYPE[row.type].order end
  return row[key]
end

local function Tie(a, b)
  -- within the same value: kind, then rarest first, then name, then the bigger pile
  local ta, tb = I.TYPE[a.type].order, I.TYPE[b.type].order
  if ta ~= tb then return ta < tb end
  local sa, sb = Lower(a.sub), Lower(b.sub)
  if sa ~= sb then return sa < sb end
  if a.quality ~= b.quality then return a.quality > b.quality end
  local na, nb = Lower(a.name), Lower(b.name)
  if na ~= nb then return na < nb end
  if a.count ~= b.count then return a.count > b.count end
  return a.key < b.key
end

function I.Matches(row, tab, search)
  if tab and tab ~= "all" and I.TYPE[row.type].tab ~= tab then return false end
  if search and search ~= "" then
    local s = search:lower()
    local kind = I.TYPE[row.type]
    local found = Lower(row.name):find(s, 1, true) or kind.label:lower():find(s, 1, true) or Lower(row.sub):find(s, 1, true)
      or Lower(row.class):find(s, 1, true)
    if not found and row.profs then -- any profession that uses it, not only the one the Type column names
      for _, name in ipairs(row.profs) do
        if Lower(name):find(s, 1, true) then found = true break end
      end
    end
    if not found then return false end
  end
  return true
end

function I.Rows(opts)
  opts = opts or {}
  local key = opts.sort and I.SORTS[opts.sort.key] and opts.sort.key or I.DEFAULT_SORT
  local desc = opts.sort and opts.sort.desc and true or false
  local out = {}
  local totals = { count = 0, items = 0, vendor = 0, auction = 0, pinned = 0, all = #scan.rows }
  for _, row in ipairs(scan.rows) do
    row.pinned = I.Pinned(row.id)
    if I.Matches(row, opts.tab, opts.search) then
      out[#out + 1] = row
      totals.items = totals.items + 1
      totals.count = totals.count + row.count
      totals.vendor = totals.vendor + (row.vendorTotal or 0)
      totals.auction = totals.auction + (row.auctionTotal or 0)
      if row.pinned then totals.pinned = totals.pinned + 1 end
    end
  end
  table.sort(out, function(a, b)
    if a.pinned ~= b.pinned then return a.pinned end
    local va, vb = Value(a, key), Value(b, key)
    if va ~= vb then
      if va == nil then return false end
      if vb == nil then return true end
      if desc then return va > vb end
      return va < vb
    end
    return Tie(a, b)
  end)
  return out, totals
end

-- How many rows each tab would list (for greying out an empty tab).
function I.TabCounts()
  local counts = { all = #scan.rows }
  for _, row in ipairs(scan.rows) do
    local tab = I.TYPE[row.type].tab
    if tab then counts[tab] = (counts[tab] or 0) + 1 end
  end
  return counts
end
