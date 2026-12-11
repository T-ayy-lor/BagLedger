-- Bag Ledger's windows: the bags as one sheet, and the bank as another just like it (see "The bank's
-- window" near the end, and "The bank's bag slots"). Columns: pin, count, icon, name, type, vendor price (each,
-- total), auction price (each, total). Click a heading to sort by it. Under the list: the free slots, then the junk button
-- (the bank: its bag slots and the button that buys the next one).
-- A row is the game's own bag slot button stretched across the line, so every click on it does what it
-- does in the game's bags (use, equip, sell, drag, split, link).
-- Under the last item: a dim empty line for every free slot, to see the room there is and to drop an item into.
-- Last in the foot: a button that destroys the cheapest junk stack.
-- The bags' window is opened and closed only by hand: the bag keys, the minimap button, /ledger, its X.
-- The bank's is up for as long as the bank is open.

local _, ns = ...
local I, Try = ns.Items, ns.Try

local ROW_H, ROW_GAP = 24, 1
local TOP = 84           -- where the sheet starts, below the search box and the tabs
local TAB_SINK = 4       -- the sheet's frame line is this far inside its art: the tabs reach down onto it
local HEAD_H = 24        -- the band behind the column headings
local HEAD_LINE = 18     -- the headings' own line, at the bottom of that
local FOOT_H = 44        -- the free slots row, with the junk button at its right end
-- Where that row starts, from the foot's top. Set so the space you SEE is the same between the divider, the
-- Free slots band and the sheet's bottom line (the user, 2026-12-04, of 19 px above the band and 13 below:
-- "the vertical padding on the free slots element needs to be evened out"). The frames aren't evenly
-- spaced: the row art's band starts 4 inside its frame and ends 3 inside. (A Total row stood first here
-- until the user, the same day: "this whole total row isnt needed"; the junk button had a row of its own
-- under this one until, again the same day: "can the delete cheapest junk button be moved to the same row
-- as free slots info, justified on the right".)
local FOOT_SLOTS = 11
local JUNK_RIGHT, JUNK_GAP = 8, 10 -- the junk button from the row's right end; its note from the button
local SORT_GAP = 8                 -- the "Sort bags" button from the search box
local DEFAULT_H, MIN_H, MAX_H = 640, 360, 1200
local PIN_GAP = 9        -- between the pinned rows and the rest (and between the new ones and what follows)
local BANG = [[Interface\GossipFrame\AvailableQuestIcon]] -- the quest givers' "!"
-- The game's upgrade arrow (20x22 in the game), shrunk to the row's 18 px icon
local UP_ATLAS, UP_W, UP_H = "bags-greenarrow", 11, 12

-- Is the line's item an upgrade? Asked of an addon that judges gear (Huntsman's HuntsmanAPI), when one is
-- loaded; nothing is shown without one.
function ns.IsUpgrade(d)
  local api = _G.HuntsmanAPI
  if not (d and d.link and api and type(api.IsUpgrade) == "function") then return false end
  local ok, up = pcall(api.IsUpgrade, d.link)
  return ok and up and true or false
end
local BANG_W, BANG_H = 16, 16
local NEW_H = 20         -- the "New" heading over what has come in since the window last showed the bags

-- This file makes two windows, the bags and the bank: the same sheet over two lists. A view is one of
-- them: its place ("bags" or "bank", as Items.lua takes it), its window once built, its rows, its empty
-- lines and its search text.
local function NewView(place) return { place = place, rows = {}, hollows = {}, state = { search = "" } } end
local bagsView, bankView = NewView("bags"), NewView("bank")
local views = { bagsView, bankView }
local rowOf = {}         -- item button -> its row (for the tooltip)
-- The bank's picture: the game's own bank tab icon where the client has the file, else a bag.
local function BankIcon()
  local icon = [[Interface\Icons\INV_SideTab_Bank_c60]]
  if GetFileIDFromPath then
    local id = Try(GetFileIDFromPath, icon)
    if type(id) ~= "number" or id <= 0 then return [[Interface\Icons\INV_Misc_Bag_10]] end
  end
  return icon
end

----------------------------------------------------------------------
-- Forever's own art, named here and drawn by the game (nothing copied). These are atlas element names;
-- each falls back to a plain color when the client lacks it.
----------------------------------------------------------------------

local ART = {
  stone = "bank-frame-background",           -- the bank's stone
  inset = "common-insideframe",              -- the frame round the sheet
  head = "ui-stables-subheader-bg",          -- the band behind the headings
  row = "common-button-list-small",
  rowPinned = "common-button-list-small-selected",
  slot = "bank-frame-item-slotframe-c60",    -- round an item's icon
  divider = "bank-divider-c60",
  barBack = "common-stat-bar-heavy-BG",
  star = "auctionhouse-icon-favorite",
  starOff = "auctionhouse-icon-favorite-off",
  sort = "auctionhouse-ui-sortarrow",
  foldOpen = "common-button-collapseexpand-up",   -- stacks listed: fold them up into one line
  foldShut = "common-button-collapseexpand-down", -- one line: open it out
  button = "common-button-tertiary-normal-small",
  buttonHover = "common-button-tertiary-hover-small",
  buttonDown = "common-button-tertiary-pressed-small",
  buttonOff = "common-button-tertiary-disabled-small",
}

local function AtlasInfo(atlas)
  if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
  local info = Try(C_Texture.GetAtlasInfo, atlas)
  return type(info) == "table" and info or nil
end

-- The atlas on a texture; `slice` keeps that many pixels of the art's edges unstretched at any size
-- (one number, or { left, top, right, bottom }).
-- An atlas the client doesn't have draws nothing, so it's checked first and a color goes in its place.
local function Art(tex, atlas, slice, r, g, b, a)
  local known = AtlasInfo(atlas) ~= nil or not (C_Texture and C_Texture.GetAtlasInfo)
  if known and pcall(tex.SetAtlas, tex, atlas) then
    if slice and tex.SetTextureSliceMargins then
      if type(slice) == "table" then -- { left, top, right, bottom }
        pcall(tex.SetTextureSliceMargins, tex, slice[1], slice[2], slice[3], slice[4])
      else
        pcall(tex.SetTextureSliceMargins, tex, slice, slice, slice, slice)
      end
      -- some of the game's art is marked to repeat its middle instead of stretching it: always stretch
      if tex.SetTextureSliceMode then pcall(tex.SetTextureSliceMode, tex, 0) end
    end
    return true
  end
  if r then tex:SetColorTexture(r, g, b, a) end
  return false
end

-- A box from an atlas, drawn over `region` as nine pieces with the art's own coordinates: the four corners
-- at the art's own size (`cap` of its pixels each way), the edges and the middle stretched between them.
-- So the border keeps its thickness at any size (stretched whole, the gold plate's border and shadow ate
-- the room above and below the numbers). The game's own slicing isn't used for it: the bar art
-- (common-stat-bar-heavy-BG) is marked in the game's data to REPEAT its middle, and drew side by side and
-- cut off instead of stretched (seen in game 2026-12-01).
local function Boxed(owner, layer, region, atlas, cap, r, g, b, a)
  local info = AtlasInfo(atlas)
  if not (info and info.file and (info.width or 0) > cap * 2 and (info.height or 0) > cap * 2) then
    local flat = owner:CreateTexture(nil, layer)
    flat:SetAllPoints(region)
    flat:SetColorTexture(r, g, b, a)
    return false
  end
  local l, rt, t, bt = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
  local u, v = (rt - l) * cap / info.width, (bt - t) * cap / info.height
  local xs, ys = { l, l + u, rt - u, rt }, { t, t + v, bt - v, bt }
  local piece = {}
  for row = 1, 3 do
    piece[row] = {}
    for col = 1, 3 do
      local tex = owner:CreateTexture(nil, layer)
      tex:SetTexture(info.file)
      tex:SetTexCoord(xs[col], xs[col + 1], ys[row], ys[row + 1])
      piece[row][col] = tex
    end
  end
  for _, c in ipairs({ { 1, 1, "TOPLEFT" }, { 1, 3, "TOPRIGHT" }, { 3, 1, "BOTTOMLEFT" }, { 3, 3, "BOTTOMRIGHT" } }) do
    piece[c[1]][c[2]]:SetSize(cap, cap)
    piece[c[1]][c[2]]:SetPoint(c[3], region, c[3])
  end
  local function Between(tex, from, to)
    tex:SetPoint("TOPLEFT", from[1], from[2])
    tex:SetPoint("BOTTOMRIGHT", to[1], to[2])
  end
  Between(piece[1][2], { piece[1][1], "TOPRIGHT" }, { piece[1][3], "BOTTOMLEFT" })
  Between(piece[3][2], { piece[3][1], "TOPRIGHT" }, { piece[3][3], "BOTTOMLEFT" })
  Between(piece[2][1], { piece[1][1], "BOTTOMLEFT" }, { piece[3][1], "TOPRIGHT" })
  Between(piece[2][3], { piece[1][3], "BOTTOMLEFT" }, { piece[3][3], "TOPRIGHT" })
  Between(piece[2][2], { piece[1][1], "BOTTOMRIGHT" }, { piece[3][3], "TOPLEFT" })
  owner.boxed = piece
  return true
end

-- The atlas laid side by side over a `w` x `h` area whose top left is `left, top` on the frame (stone
-- looks wrong stretched). The last tile of a row or column is cut to fit. Call again when the size changes.
local function Tile(frame, atlas, left, top, w, h)
  frame.tiles = frame.tiles or {}
  local tiles, used = frame.tiles, 0
  local function Next()
    used = used + 1
    local t = tiles[used]
    if not t then
      t = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
      tiles[used] = t
    end
    t:ClearAllPoints()
    t:Show()
    return t
  end
  local info = AtlasInfo(atlas)
  if not (info and info.file and (info.width or 0) > 0 and (info.height or 0) > 0) then
    local flat = Next()
    flat:SetPoint("TOPLEFT", left, -top)
    flat:SetSize(w, h)
    flat:SetColorTexture(0.07, 0.06, 0.05, 1)
  else
    local l, r, t0, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local y = 0
    while y < h - 0.5 do
      local th = math.min(info.height, h - y)
      local x = 0
      while x < w - 0.5 do
        local tw = math.min(info.width, w - x)
        local t = Next()
        t:SetPoint("TOPLEFT", left + x, -(top + y))
        t:SetSize(tw, th)
        t:SetTexture(info.file)
        t:SetTexCoord(l, l + (r - l) * tw / info.width, t0, t0 + (b - t0) * th / info.height)
        x = x + info.width
      end
      y = y + info.height
    end
  end
  for i = used + 1, #tiles do tiles[i]:Hide() end
end

----------------------------------------------------------------------
-- Columns. The auction pair exists only with Auctionator installed.
----------------------------------------------------------------------

local NUMERIC = { count = true, vendor = true, vendorTotal = true, auction = true, auctionTotal = true }
local columns, ROW_WIDTH

local function Columns()
  if columns then return columns end
  local list = {
    { key = "pin", width = 18, pad = 2 },
    { key = "fold", width = 16, pad = 2 }, -- the arrow that folds an item's stacks into one line
    { key = "count", label = "#", title = "Count", width = 34, align = "RIGHT", sort = "count", pad = 4,
      tip = "How many are in the stack; with an item's stacks folded into one line, all of them together." },
    { key = "icon", width = 20, pad = 8 },
    { key = "name", label = "Name", title = "Name", width = 210, align = "LEFT", sort = "name", pad = 6,
      tip = "Click an item to use it, as in the game's own bags." },
    { key = "type", label = "Type", title = "Type", width = 156, align = "LEFT", sort = "type", pad = 6,
      tip = "What kind of thing it is." },
    -- The two prices, for one and for all you carry. Each heading says both things itself (the user,
    -- 2026-12-04: "name these columns without the umbrella vendor price and auction price"), so the
    -- columns are as wide as their headings (57 to 61 wide in the game's font) and a sort arrow need. An item you carry one of has only its
    -- total: the "each" cell is left empty.
    { key = "vendor", label = "Vendor each", title = "Vendor price, each", width = 78, align = "RIGHT",
      sort = "vendor", pad = 0, tip = "What a vendor pays for one. Empty for a line of just one: that's its total." },
    { key = "vendorTotal", label = "Vendor total", title = "Vendor price, total", width = 78, align = "RIGHT",
      sort = "vendorTotal", pad = 0, tip = "What a vendor pays for the line's whole count." },
  }
  if I.HasAuctions() then
    list[#list + 1] = { key = "auction", label = "Auction each", title = "Auction price, each", width = 82,
      align = "RIGHT", sort = "auction", pad = 0,
      tip = "The lowest auction price Auctionator has seen for one. Empty for a line of just one: that's its total. Items bound to you have none." }
    list[#list + 1] = { key = "auctionTotal", label = "Auction total", title = "Auction price, total", width = 82,
      align = "RIGHT", sort = "auctionTotal", pad = 0,
      tip = "That auction price for the line's whole count, before the auction house's cut." }
  end
  local x = 0
  for _, c in ipairs(list) do
    x = x + c.pad
    c.x = x
    x = x + c.width
    list[c.key] = c
  end
  ROW_WIDTH = x + 10
  columns = list
  return list
end

-- Where a view keeps its place on screen and its height: the bags in BagLedgerDB.ui, the bank in .bank.
local function UIState(view)
  if not ns.db then return nil end
  if view and view.place == "bank" then
    ns.db.bank = type(ns.db.bank) == "table" and ns.db.bank or {}
    return ns.db.bank
  end
  return ns.db.ui
end

-- Where a view keeps its tab and its tabs' orders: the bags in BagLedgerDB.tab and .sorts, the bank
-- beside its place, in BagLedgerDB.bank.
local function Prefs(view)
  if view.place == "bank" then return UIState(view) end
  return ns.db
end

-- The Quiver tab is for a character with arrows or bullets, or a quiver or ammo pouch to keep them in
-- (the bank's: only while there are some in the bank).
local function HasQuiver(view)
  if view.place == "bank" then return (I.TabCounts("bank").quiver or 0) > 0 end
  return (I.TabCounts().quiver or 0) > 0 or I.Quiver() ~= nil
end

local function Tab(view)
  local prefs = Prefs(view)
  local tab = prefs and prefs.tab
  if tab == "quiver" and not HasQuiver(view) then return "all" end
  for _, t in ipairs(I.TABS) do
    if t.key == tab then return tab end
  end
  return "all"
end

-- How the list is ordered: the column this tab was last sorted by, else the tab's own order (the bags'
-- All: what you got last first; every other tab: by kind of item).
local function Sort(view)
  local tab = Tab(view)
  local prefs = Prefs(view)
  local s = prefs and type(prefs.sorts) == "table" and prefs.sorts[tab]
  if type(s) == "table" and I.SORTS[s.key] then return { key = s.key, desc = s.desc and true or false, own = false } end
  local d = I.DefaultSort(tab, view.place)
  d.own = true
  return d
end

-- A click on a heading: sort by it; again: turn it round; a third time: back to the tab's own order.
local function SetSort(view, key)
  local prefs = Prefs(view)
  if not prefs then return end
  prefs.sorts = type(prefs.sorts) == "table" and prefs.sorts or {}
  local tab = Tab(view)
  local s = prefs.sorts[tab]
  local now = Sort(view)
  if type(s) == "table" and s.key == key then
    if s.turned then prefs.sorts[tab] = nil else s.desc, s.turned = not s.desc, true end
  elseif now.own and now.key == key then
    prefs.sorts[tab] = { key = key, desc = not now.desc, turned = true } -- already in that order: turn it round
  else
    prefs.sorts[tab] = { key = key, desc = NUMERIC[key] and true or false } -- numbers start with the biggest
  end
  ns.Refresh()
end

local function QualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function Tip(owner, title, text)
  owner:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 0.82, 0)
    local body = type(text) == "function" and text() or text
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

----------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------

-- The parts of the game's slot button that draw a bag slot: all hidden, the row draws itself.
local QUIET = { "icon", "Count", "IconBorder", "IconOverlay", "IconOverlay2", "NewItemTexture", "BattlepayItemTexture", "flash",
  "IconQuestTexture", "JunkIcon", "UpgradeIcon", "searchOverlay", "Stock", "Cooldown", "ExtendedSlot", "BagIndicator" }

local function Quiet(btn)
  for _, key in ipairs(QUIET) do
    local part = btn[key]
    if type(part) == "table" and part.SetAlpha then pcall(part.SetAlpha, part, 0) end
  end
  local normal = btn.GetNormalTexture and btn:GetNormalTexture()
  if normal then normal:SetAlpha(0) end
  local pushed = btn.GetPushedTexture and btn:GetPushedTexture()
  if pushed then
    pcall(pushed.SetColorTexture, pushed, 1, 1, 1, 0.05)
    pushed:ClearAllPoints()
    pushed:SetAllPoints(btn)
  end
  local hover = btn.GetHighlightTexture and btn:GetHighlightTexture()
  if hover then
    pcall(hover.SetColorTexture, hover, 1, 0.9, 0.6, 0.09)
    hover:ClearAllPoints()
    hover:SetAllPoints(btn)
  end
end

-- The game's slot button has a level of its own (10) that doesn't follow its window: were the window
-- raised past it, the window would take the mouse. So the button is held a fixed step above the
-- WINDOW's level, in the window's strata, and checked again a few times a second.
local BUTTON_ABOVE = 9

local function PinRow(row)
  local win, btn = row.view and row.view.window, row.button
  if not (win and btn and btn.SetFrameLevel and win.GetFrameLevel) then return end
  local strata = win.GetFrameStrata and win:GetFrameStrata()
  if strata and btn.GetFrameStrata and btn.SetFrameStrata and btn:GetFrameStrata() ~= strata then pcall(btn.SetFrameStrata, btn, strata) end
  local want = (win:GetFrameLevel() or 1) + BUTTON_ABOVE
  if btn:GetFrameLevel() ~= want then pcall(btn.SetFrameLevel, btn, want) end
end

local function PinRows(view)
  for _, row in pairs(view.rows) do PinRow(row) end
end

-- Cooldowns (the user, 2026-12-04: "NEED TO SHOW ITEM CDS"): the game's own swipe over a row's icon and,
-- on top of it, the time left in a few letters ("2m", "45"). The game's countdown numbers are switched
-- off: they are sized for a full bag slot, not an 18 px icon.
local CD_MIN = 1.5  -- nothing shorter is shown: that's the global cooldown, not the item's
local CD_TICK = 0.2 -- how often the letters are counted down while anything is cooling

local function ItemCooldown(bag, slot)
  local f = C_Container and C_Container.GetContainerItemCooldown or GetContainerItemCooldown
  if type(f) ~= "function" then return nil end
  local ok, start, duration, enable = pcall(f, bag, slot)
  if not ok then return nil end
  return start, duration, enable
end

-- The time left, short enough to sit on an icon: hours, minutes, then seconds.
local function CooldownText(left)
  if left >= 3600 then return math.ceil(left / 3600) .. "h" end
  if left >= 60 then return math.ceil(left / 60) .. "m" end
  return tostring(math.ceil(left))
end
ns.CooldownText = CooldownText

-- One row's cooldown. Returns true while it is cooling (so the letters keep counting).
local function PaintCooldown(row)
  local cd, d = row.cooldown, row.data
  if not row.cdText then return false end
  local start, duration, enable
  if d then start, duration, enable = ItemCooldown(d.bag, d.slot) end
  -- Forever hands addons "secret" numbers in a fight: they can't be compared, but the game's own swipe
  -- takes them as they are. Then there are no letters.
  if issecretvalue and start ~= nil and (issecretvalue(start) or issecretvalue(duration)) then
    if cd then pcall(cd.SetCooldown, cd, start, duration) end
    row.cdStart, row.cdLen, row.cdSecret = nil, nil, true
    row.cdText:SetText("")
    return true
  end
  local left
  if type(start) == "number" and type(duration) == "number" and start > 0 and duration > CD_MIN
    and enable ~= 0 and enable ~= false then
    left = start + duration - (GetTime and GetTime() or 0)
    if left <= 0 then left = nil end
  end
  if not left then
    if cd and (row.cdStart or row.cdSecret) then
      if cd.Clear then pcall(cd.Clear, cd) else pcall(cd.SetCooldown, cd, 0, 0) end
    end
    row.cdStart, row.cdLen, row.cdSecret = nil, nil, nil
    row.cdText:SetText("")
    return false
  end
  if cd and (row.cdStart ~= start or row.cdLen ~= duration) then
    pcall(cd.SetCooldown, cd, start, duration)
    row.cdStart, row.cdLen, row.cdSecret = start, duration, nil
  end
  row.cdText:SetText(CooldownText(left))
  return true
end

-- Every shown row's, in both windows; ns.cooling says whether any is still running.
local function PaintCooldowns()
  local any = false
  for _, view in ipairs(views) do
    for _, row in pairs(view.rows) do
      if row.data and PaintCooldown(row) then any = true end
    end
  end
  ns.cooling = any
end

-- What the running client did with the first row's layers, saved for reading outside the game.
local function NoteLayers(row)
  local window = row and row.view and row.view.window
  if not (ns.db and window and row.button) or row.view.place ~= "bags" then return end
  local btn = row.button
  local function Ask(frame, method) return frame[method] and Try(frame[method], frame) end
  ns.db.client = ns.db.client or {}
  ns.db.client.layers = {
    window = Ask(window, "GetFrameLevel"), windowStrata = Ask(window, "GetFrameStrata"),
    row = Ask(row, "GetFrameLevel"), button = Ask(btn, "GetFrameLevel"), buttonStrata = Ask(btn, "GetFrameStrata"),
    fixed = Ask(btn, "HasFixedFrameLevel"), mouse = Ask(btn, "IsMouseEnabled"), template = btn.GetBagID ~= nil,
    shown = Ask(btn, "IsShown"), visible = Ask(btn, "IsVisible"), width = Ask(btn, "GetWidth"), height = Ask(btn, "GetHeight"),
  }
end

local function Cell(row, col, font)
  local fs = row:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
  fs:SetPoint("LEFT", row, "LEFT", col.x, 0)
  fs:SetWidth(col.width)
  fs:SetJustifyH(col.align or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

-- A row can only be made out of combat: the game's slot button, made during a fight, would be barred
-- from using items for good.
local function NewRow(view, parent)
  if InCombatLockdown and InCombatLockdown() then return nil end
  local cols = Columns()
  local row = CreateFrame("Frame", nil, parent)
  row.view = view
  row:SetSize(ROW_WIDTH, ROW_H)
  local card = row:CreateTexture(nil, "BACKGROUND")
  card:SetAllPoints()
  Art(card, ART.row, 8, 1, 1, 1, 0.03)
  row.pinGlow = row:CreateTexture(nil, "BORDER")
  row.pinGlow:SetAllPoints()
  Art(row.pinGlow, ART.rowPinned, 8, 1, 0.82, 0, 0.10)
  row.pinGlow:SetAlpha(0.55)
  -- lit while the pointer is on the bank bag slot this line's stack is in (see MakeBagSlot)
  row.hot = row:CreateTexture(nil, "BORDER", nil, 1)
  row.hot:SetAllPoints()
  row.hot:SetColorTexture(1, 0.82, 0.2, 0.16)
  row.hot:Hide()

  row.count = Cell(row, cols.count)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", cols.icon.x + 1, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local slot = row:CreateTexture(nil, "OVERLAY")
  slot:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -2, 2)
  slot:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 2, -2)
  Art(slot, ART.slot)
  -- The game's "!" over the icon of an item that starts a quest you haven't accepted
  row.bang = row:CreateTexture(nil, "OVERLAY", nil, 2)
  row.bang:SetSize(BANG_W, BANG_H)
  row.bang:SetPoint("CENTER", row.icon, "CENTER", 0, 0)
  row.bang:SetTexture(BANG)
  row.bang:Hide()
  -- A green arrow on gear that's an upgrade for you, when an addon that judges gear says so (ns.IsUpgrade)
  row.up = row:CreateTexture(nil, "OVERLAY", nil, 3)
  row.up:SetSize(UP_W, UP_H)
  row.up:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -3, 3)
  if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(UP_ATLAS) then
    row.up:SetAtlas(UP_ATLAS)
  else
    row.up:SetColorTexture(0.2, 0.9, 0.2, 0.9)
  end
  row.up:Hide()
  -- The item's cooldown: the swipe over the icon, the time left over that (see PaintCooldown). Both are
  -- under the slot button, which is see-through, and neither takes the mouse.
  do
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, row, "CooldownFrameTemplate")
    if ok and cd then
      cd:SetAllPoints(row.icon)
      if cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, true) end
      if cd.SetDrawEdge then pcall(cd.SetDrawEdge, cd, false) end
      if cd.EnableMouse then pcall(cd.EnableMouse, cd, false) end
      row.cooldown = cd
    end
    local over = CreateFrame("Frame", nil, row)
    over:SetAllPoints(row.icon)
    if over.SetFrameLevel and row.GetFrameLevel then over:SetFrameLevel((row:GetFrameLevel() or 1) + 3) end
    row.cdText = over:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    row.cdText:SetPoint("CENTER", 0, 0)
    row.cdText:SetTextColor(1, 1, 1)
  end
  row.name = Cell(row, cols.name, "GameFontHighlight")
  row.type = Cell(row, cols.type)
  row.vendor = Cell(row, cols.vendor)
  row.vendorTotal = Cell(row, cols.vendorTotal)
  if cols.auction then
    row.auction = Cell(row, cols.auction)
    row.auctionTotal = Cell(row, cols.auctionTotal)
  end

  -- The game's own bag slot button over the whole line. It finds its slot by its ID and its parent's
  -- (the bag), so the row is the parent.
  local ok, btn = pcall(CreateFrame, "ItemButton", nil, row, "ContainerFrameItemButtonTemplate")
  if not (ok and btn) then
    ok, btn = pcall(CreateFrame, "Button", nil, row)
    if not (ok and btn) then return nil end
    btn:SetScript("OnEnter", function(self)
      local d = row.data
      if not d then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if GameTooltip.SetBagItem then GameTooltip:SetBagItem(d.bag, d.slot) end
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- over the line from the count column on: the pin star and the fold arrow keep their own corner, so
  -- no click meant for them can ever reach the item
  btn:ClearAllPoints()
  btn:SetPoint("TOPLEFT", row, "TOPLEFT", cols.fold.x + cols.fold.width, 0)
  btn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
  if btn.EnableMouse then btn:EnableMouse(true) end
  -- The game's template is made HIDDEN (its own bag frames show each button as they fill it): a hidden
  -- button gets no mouse, so the window behind took every hover, click and drag (seen in game 2026-12-01).
  if btn.Show then pcall(btn.Show, btn) end
  if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  if btn.RegisterForDrag then btn:RegisterForDrag("LeftButton") end
  Quiet(btn)
  -- Dragging a row picks its stack up, as in the game's bags. The game's button does that itself; this
  -- is for when it hasn't: nothing on the cursor once a drag has begun means the stack is still there.
  if btn.HookScript then
    btn:HookScript("OnDragStart", function()
      local d = row.data
      if not d or d.locked or (GetCursorInfo and GetCursorInfo()) then return end
      if C_Container and C_Container.PickupContainerItem then Try(C_Container.PickupContainerItem, d.bag, d.slot) end
    end)
  end
  -- The item's tooltip is the game's button's own doing too; when it hasn't put one up, the row does.
  if btn.HookScript then
    btn:HookScript("OnEnter", function(self)
      if ns.db then
        ns.db.client = ns.db.client or {}
        ns.db.client.hovered = true -- a row got the mouse on this client
      end
      local d = row.data
      if not d or (GameTooltip.IsOwned and GameTooltip:IsOwned(self)) then return end
      if not pcall(GameTooltip.SetOwner, GameTooltip, self, "ANCHOR_CURSOR_RIGHT") then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
      if GameTooltip.SetBagItem then GameTooltip:SetBagItem(d.bag, d.slot) end
      GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function(self)
      if GameTooltip.IsOwned and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
  end
  row.button = btn
  rowOf[btn] = row

  -- The fold arrow, on the first line of an item carried in several stacks: folds them into one line,
  -- or opens that line out again. Left of the slot button, like the pin.
  local fold = CreateFrame("Button", nil, row)
  fold:SetSize(cols.fold.width, cols.fold.width)
  fold:SetPoint("LEFT", cols.fold.x, 0)
  fold.art = fold:CreateTexture(nil, "ARTWORK")
  fold.art:SetAllPoints()
  fold:SetScript("OnClick", function()
    local d = row.data
    if not (d and d.fold) then return end
    I.ToggleFold(d.id)
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    ns.Refresh()
  end)
  fold:SetScript("OnEnter", function(self)
    local d = row.data
    if not (d and d.fold) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(d.fold == "open" and "Fold into one line" or "Show every stack", 1, 0.82, 0)
    GameTooltip:AddLine(string.format("%s: %d stacks.", d.name, d.parts or #d.stacks), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  fold:SetScript("OnLeave", function() GameTooltip:Hide() end)
  fold:Hide()
  row.fold = fold

  -- The pin: left of the slot button, so a click on the star never uses the item.
  local star = CreateFrame("Button", nil, row)
  star:SetSize(cols.pin.width, cols.pin.width)
  star:SetPoint("LEFT", cols.pin.x, 0)
  star.art = star:CreateTexture(nil, "ARTWORK")
  star.art:SetPoint("CENTER")
  star.art:SetSize(16, 14)
  star:SetScript("OnClick", function()
    local d = row.data
    if not d then return end
    I.TogglePin(d.id)
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    ns.Refresh()
  end)
  star:SetScript("OnEnter", function(self)
    local d = row.data
    if not d then return end
    self.art:SetAlpha(1)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(d.pinned and "Pinned" or "Pin", 1, 0.82, 0)
    GameTooltip:AddLine(d.pinned and "Click to unpin " .. d.name .. "." or "Click to keep " .. d.name .. " at the top of the list, on every character.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  star:SetScript("OnLeave", function(self)
    local d = row.data
    self.art:SetAlpha((d and d.pinned) and 1 or 0.35)
    GameTooltip:Hide()
  end)
  row.star = star
  PinRow(row)
  return row
end

local function TypeText(d)
  local kind = I.TYPE[d.type]
  local c = kind.color
  local text = string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), kind.label)
  -- a word that narrows it ("Chest", "Elixir"); a tool's or a recipe's profession, gold when it's one of
  -- yours. A material is just "Reagent": the professions that use it are in its tooltip.
  if d.sub then text = text .. (d.profMine and " |cffd9b85c" or " |cff8c8c8c") .. d.sub .. "|r" end
  return text
end

-- Of the two ways to sell, the better one for the lot is bright and the other dim.
local function Better(d)
  if not (d.vendorTotal and d.auctionTotal) then return nil end
  return d.auctionTotal * 0.95 > d.vendorTotal and "auction" or "vendor"
end

-- Whether a line's stack (a folded item's: any of its stacks) is in that container.
local function InBag(d, bag)
  if d.part or not d.stacks then return d.bag == bag end
  for _, st in ipairs(d.stacks) do
    if st.bag == bag then return true end
  end
  return false
end

local function FillRow(row, d)
  row.data = d
  row.hot:SetShown(row.view.hotBag ~= nil and InBag(d, row.view.hotBag))
  PinRow(row)
  pcall(row.SetID, row, d.bag)
  pcall(row.button.SetID, row.button, d.slot)
  if row.button.Show then pcall(row.button.Show, row.button) end -- see NewRow: it starts hidden
  -- The game dims every item a waiting spell can't take (Comprehend Scroll, Feed Pet, an enchant) with the
  -- button's own overlay, worked out for the slot the button had when it was shown or the spell changed.
  -- The line may now stand for another slot: ask again.
  if row.button.UpdateItemContextMatching then pcall(row.button.UpdateItemContextMatching, row.button) end
  if SetItemButtonCount then pcall(SetItemButtonCount, row.button, d.stack or 1) end
  row.pinGlow:SetShown(d.pinned)
  Art(row.star.art, d.pinned and ART.star or ART.starOff, nil, 1, 0.82, 0, d.pinned and 1 or 0.3)
  row.star.art:SetAlpha(d.pinned and 1 or 0.35)
  row.count:SetText(d.count > 1 and d.count or "")
  row.icon:SetTexture(d.icon)
  if row.icon.SetDesaturated then row.icon:SetDesaturated(d.locked and true or false) end
  row.bang:SetShown(d.starts and true or false)
  row.up:SetShown(ns.IsUpgrade(d))
  if PaintCooldown(row) then ns.cooling = true end
  if d.fold then -- "open": its stacks are listed, the arrow folds them; "shut": one line, the arrow opens it
    Art(row.fold.art, d.fold == "open" and ART.foldOpen or ART.foldShut, nil, 1, 0.82, 0, 0.8)
  end
  row.fold:SetShown(d.fold and true or false)
  row.name:SetText(d.name)
  row.name:SetTextColor(QualityColor(d.quality))
  row.type:SetText(TypeText(d))
  local better = Better(d)
  local function Shade(fs, side)
    if better and better ~= side then fs:SetTextColor(0.55, 0.55, 0.55) else fs:SetTextColor(1, 1, 1) end
  end
  local several = d.count > 1 -- one of an item: its price is its total, so "each" stays empty
  row.vendor:SetText(several and ns.Money(d.vendor, true) or "")
  row.vendorTotal:SetText(ns.Money(d.vendorTotal, true))
  Shade(row.vendor, "vendor")
  Shade(row.vendorTotal, "vendor")
  if row.auction then
    row.auction:SetText(several and ns.Money(d.auction, true) or "")
    row.auctionTotal:SetText(ns.Money(d.auctionTotal, true))
    Shade(row.auction, "auction")
    Shade(row.auctionTotal, "auction")
  end
end

-- What the row adds under the item's own tooltip: only what the sheet folds together.
local function RowTip(tip, row)
  local d = row.data
  if not d then return end
  local added = false
  if #d.stacks > 1 then
    local parts = {}
    for _, st in ipairs(d.stacks) do parts[#parts + 1] = st.count end
    table.sort(parts, function(a, b) return a > b end)
    for i, n in ipairs(parts) do parts[i] = tostring(n) end
    local shown = table.concat(parts, ", ", 1, math.min(#parts, 8)) .. (#parts > 8 and ", ..." or "")
    tip:AddLine(string.format("Bag Ledger: %d in %d stacks (%s)", (d.whole or d).count, #d.stacks, shown), 0.9, 0.72, 0.36, true)
    added = true
  end
  if d.profs then -- a material more than one profession uses
    tip:AddLine("Used in: " .. table.concat(d.profs, ", "), 0.9, 0.72, 0.36, true)
    added = true
  end
  if added then tip:Show() end
end

local tipHooked = false
local function HookTooltip()
  if tipHooked then return end
  tipHooked = true
  local item = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and item) then return end
  TooltipDataProcessor.AddTooltipPostCall(item, function(tip)
    if tip ~= GameTooltip or not tip.GetOwner then return end
    local row = rowOf[tip:GetOwner()]
    local window = row and row.view.window
    if window and window:IsShown() then ns.Run("tooltip", RowTip, tip, row) end
  end)
end

----------------------------------------------------------------------
-- The window
----------------------------------------------------------------------

local function SmallText(parent, font)
  local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
  fs:SetWordWrap(false)
  return fs
end

-- A tab is as wide as its word plus the same padding on both sides, and they sit a fixed gap apart.
-- The gold plate. PURSE_PAD is the clear space between its bronze border and what's on it, the SAME on all
-- four sides (the user, 2026-12-02: "vertical and horizontal padding should be equal"). PURSE_EDGE is what the
-- art's border and shadow take on each side, measured on the art itself (the shadow falls below, so the
-- bottom takes more); PURSE_CAP is the art's own corner size; PURSE_LINE the height of the large numbers
-- and their coins; PURSE_GAP from the word to the amount.
local PURSE_PAD, PURSE_GAP, PURSE_CAP, PURSE_LINE = 6, 20, 11, 16
local PURSE_EDGE = { left = 7, top = 6, right = 9, bottom = 10 }
local PURSE_H = PURSE_EDGE.top + PURSE_PAD + PURSE_LINE + PURSE_PAD + PURSE_EDGE.bottom
local PURSE_UP = (PURSE_EDGE.bottom - PURSE_EDGE.top) / 2 -- the field inside the border sits that far above the plate's middle
local SEARCH_TOP = 32 -- from the window's top to the search box's
-- The plate begins where the search box begins (the user, 2026-12-02): its bronze line, which is PURSE_SHADE.top
-- rows into the art, is level with the search box's top. PURSE_SHADE.bottom rows at the foot are only shadow.
local PURSE_SHADE = { top = 3, bottom = 6 }
local PURSE_TOP = SEARCH_TOP - PURSE_SHADE.top
local TALLY_TOP = PURSE_TOP + PURSE_H - PURSE_SHADE.bottom + 5 -- the item count, under the plate's border
local PURSE_CLEAR = 8 -- the plate now reaches down beside the tabs: at least this far from the last one
-- The tabs are Forever's own window tab (the one under the game's frames: "uiframe-tab", three pieces),
-- turned upside down so it opens downward onto the sheet; the lit one is the same shape in gold. Its
-- corners are small and soft. The tab used before ("common-internaltab") has wide slanted corners, as has
-- every other tab the client ships (the user, 2026-12-04: "the weird slanted corners. round them out").
-- Measured on the art: TAB_ROWS rows are used (the lit tab's art is 6 rows longer at its open end);
-- upside down, the bronze edge is TAB_SHADE rows down (only shadow above it), TAB_OUT.left columns into
-- the left piece and TAB_OUT.right from the end of the right piece. The tab's frame is the bronze edge:
-- the shadow hangs outside it. Only TAB_CAP columns of each end piece are drawn (the rest of it is flat
-- and would make a short tab too wide).
local TAB_ART = {
  off = { "uiframe-tab-left", "_uiframe-tab-center", "uiframe-tab-right" },
  on = { "uiframe-activetab-left", "_uiframe-activetab-center", "uiframe-activetab-right" },
}
local TAB_ROWS, TAB_SHADE = 36, 7
local TAB_OUT = { left = 4, right = 7 }
local TAB_CAP = { left = 12, right = 14 }
local TAB_H = TAB_ROWS - TAB_SHADE         -- from the bronze edge down to the sheet
local TAB_PAD, TAB_GAP = 12, 4             -- from the tab's edge to its word; between tabs
local TAB_LEFT, TAB_PAD_MIN = 12, 8        -- where the first tab starts; the least padding when they're squeezed
local TAB_TEXT_Y = -1                      -- the word, from the tab's middle: as much room above it as below
-- The plain tab's art is steel grey; everything else in the window is bronze and brown (the user,
-- 2026-12-04: "they need to match all the other elements a bit better. they're a bit too, gray"). The
-- art is multiplied by this, which leaves its shading and edge and takes the blue out.
local TAB_TINT = { 1, 0.80, 0.56 }

-- One state of a tab (plain or lit): the three pieces of its art upside down, each drawn from the art's
-- file as the gold plate's pieces are. Nil when the client lacks it.
local function TabStrip(tab, layer, names, tint)
  local infos = {}
  for i, name in ipairs(names) do
    infos[i] = AtlasInfo(name)
    local info = infos[i]
    if not (info and info.file and info.leftTexCoord and (info.width or 0) > 0 and (info.height or 0) >= TAB_ROWS) then return nil end
  end
  local function Piece(i, from, to) -- columns from..to of the piece's art (all of it without them)
    local info = infos[i]
    local tex = tab:CreateTexture(nil, layer)
    -- The art's FILE with its own coordinates, never SetAtlas followed by SetTexCoord: on a texture that
    -- has an atlas the game reads the coordinates as places inside that piece (0 to 1), so the file's
    -- drew a few enlarged pixels of each piece (seen in game 2026-12-04).
    tex:SetTexture(info.file)
    tex.art = names[i]
    if tint and tex.SetVertexColor then tex:SetVertexColor(tint[1], tint[2], tint[3]) end
    local l, r, t, bt = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local x0 = from and l + (r - l) * from / info.width or l
    local x1 = to and l + (r - l) * to / info.width or r
    tex:SetTexCoord(x0, x1, bt, bt - (bt - t) * TAB_ROWS / info.height) -- bottom row first: upside down
    return tex
  end
  local strip = {
    left = Piece(1, 0, TAB_CAP.left),
    mid = Piece(2),
    right = Piece(3, infos[3].width - TAB_CAP.right, infos[3].width),
    shown = true,
  }
  if not (strip.left and strip.mid and strip.right) then return nil end
  strip.left:SetSize(TAB_CAP.left, TAB_ROWS)
  strip.left:SetPoint("TOPLEFT", -TAB_OUT.left, TAB_SHADE)
  strip.right:SetSize(TAB_CAP.right, TAB_ROWS)
  strip.right:SetPoint("TOPRIGHT", TAB_OUT.right, TAB_SHADE)
  strip.mid:SetPoint("TOPLEFT", strip.left, "TOPRIGHT")
  strip.mid:SetPoint("BOTTOMRIGHT", strip.right, "BOTTOMLEFT")
  function strip:SetShown(on)
    self.shown = on and true or false
    self.left:SetShown(on)
    self.mid:SetShown(on)
    self.right:SetShown(on)
  end
  return strip
end

-- A tab's word, and how wide it is drawn (PlaceTabs sizes the tab round it).
local function SetTabWord(tab, text)
  if tab.text == text then return end
  tab.text = text
  tab.label:SetText(text)
  local wide = tab.label.GetStringWidth and tab.label:GetStringWidth()
  if type(wide) ~= "number" or wide <= 0 then wide = #text * 6 end
  tab.word = math.floor(wide + 0.5)
end

local function MakeTab(view, frame, spec)
  local tab = CreateFrame("Button", nil, frame)
  tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  tab.label:SetPoint("CENTER", 0, TAB_TEXT_Y)
  SetTabWord(tab, spec.label)
  tab:SetSize(tab.word + TAB_PAD * 2, TAB_H) -- PlaceTabs puts it in the line
  tab.off = TabStrip(tab, "BACKGROUND", TAB_ART.off, TAB_TINT)
  tab.on = tab.off and TabStrip(tab, "BACKGROUND", TAB_ART.on)
  if not tab.on then -- a client without the art: a plain dark tab, gold when it's the one shown
    tab.off = nil
    tab.flat = tab:CreateTexture(nil, "BACKGROUND")
    tab.flat:SetAllPoints()
  end
  -- under the pointer: a little light inside the bronze edge
  tab.glow = tab:CreateTexture(nil, "BORDER")
  tab.glow:SetPoint("TOPLEFT", 2, -2)
  tab.glow:SetPoint("BOTTOMRIGHT", -2, 0)
  tab.glow:SetColorTexture(1, 1, 1, 0.07)
  tab.glow:Hide()
  tab.key = spec.key
  tab.Paint = function(self, over)
    local on = Tab(view) == self.key
    self.lit = on
    if self.on then
      self.on:SetShown(on)
      self.off:SetShown(not on)
    elseif on then
      self.flat:SetColorTexture(0.45, 0.35, 0.08, 0.9)
    else
      self.flat:SetColorTexture(0.1, 0.08, 0.06, 0.9)
    end
    self.glow:SetShown(over and not on or false)
    if on then self.label:SetTextColor(1, 1, 1)
    elseif self.empty then self.label:SetTextColor(0.55, 0.47, 0.36) -- nothing in it: dim, but brown like the rest, not grey
    else self.label:SetTextColor(1, 0.82, 0) end
  end
  tab:SetScript("OnClick", function(self)
    local prefs = Prefs(view)
    if prefs then prefs.tab = self.key end
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    ns.Refresh()
  end)
  tab:SetScript("OnEnter", function(self) self:Paint(true) end)
  tab:SetScript("OnLeave", function(self) self:Paint(false) end)
  return tab
end

-- The tabs in a line from the left, a fixed gap apart, each as wide as its word plus the same padding.
-- The Quiver tab is in the line only when HasQuiver. `room` is how far right they may reach (the gold
-- plate is beside them): with less than they need, the padding shrinks, by the same on every tab.
local function PlaceTabs(view, frame, room)
  local shown, words = {}, 0
  for _, tab in ipairs(frame.tabs) do
    local on = tab.key ~= "quiver" or HasQuiver(view)
    if on and tab.key == "quiver" then SetTabWord(tab, I.AmmoTabName(view.place)) end
    tab:SetShown(on)
    if on then
      shown[#shown + 1] = tab
      words = words + tab.word
    end
  end
  local n, pad = #shown, TAB_PAD
  local gaps = (n - 1) * TAB_GAP
  if room and TAB_LEFT + words + n * 2 * pad + gaps > room then
    pad = math.max(TAB_PAD_MIN, math.floor((room - TAB_LEFT - words - gaps) / (2 * n)))
  end
  local x = TAB_LEFT
  for _, tab in ipairs(shown) do
    tab:SetWidth(tab.word + pad * 2)
    tab:ClearAllPoints()
    tab:SetPoint("TOPLEFT", x, -(TOP - TAB_H + TAB_SINK)) -- open at the bottom: it stands on the sheet's frame line
    x = x + tab.word + pad * 2 + TAB_GAP
  end
  frame.tabsEnd = x - TAB_GAP
end

local function MakeHead(view, strip, col)
  local h = CreateFrame("Button", nil, strip)
  h:SetSize(col.width, HEAD_LINE)
  h:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", col.x, 2)
  h.label = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  h.label:SetJustifyH(col.align)
  h.label:SetText(col.label)
  h.arrow = h:CreateTexture(nil, "OVERLAY")
  h.arrow:SetSize(9, 9)
  do -- from the art's file, so it can be turned over with the file's own coordinates (see TabStrip)
    local info = AtlasInfo(ART.sort)
    if info and info.file and info.leftTexCoord then
      h.arrow:SetTexture(info.file)
      h.arrow:SetTexCoord(info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord)
      h.arrowInfo = info
    else
      Art(h.arrow, ART.sort, nil, 1, 0.82, 0, 1)
    end
  end
  if col.align == "RIGHT" then
    h.label:SetPoint("RIGHT", 0, 0)
    h.arrow:SetPoint("RIGHT", h.label, "LEFT", -3, 0)
  else
    h.label:SetPoint("LEFT", 0, 0)
    h.arrow:SetPoint("LEFT", h.label, "RIGHT", 3, 0)
  end
  h.col = col
  h:SetScript("OnClick", function() SetSort(view, col.sort) end)
  Tip(h, col.title or col.label, col.tip .. " Click to sort by it; again to turn it round; a third time for this tab's own order.")
  return h
end

----------------------------------------------------------------------
-- What's held, and throwing junk away. The game destroys an item only on a click of the player's, and
-- only the one on the cursor: the junk button runs from a click and goes through the cursor.
----------------------------------------------------------------------

local function Held()
  if not GetCursorInfo then return nil end
  local kind, id, link = GetCursorInfo()
  if kind ~= "item" then return nil end
  return id or 0, link
end

-- Puts the item on the cursor into a free slot of the view's place: `bag`, `slot` when given (an empty
-- line's own slot), else the first free one of the ordinary bags (or of the bank). In the bags, arrows
-- and bullets go to the quiver while it has room.
local function DropHeld(view, bag, slot)
  local id = Held()
  if not id then return end
  if view.place == "bank" then
    if not bag then bag, slot = I.FreeSlot(nil, "bank") end
  else
    local quiverBag, quiverSlot = I.QuiverSlot(id ~= 0 and id or nil)
    if quiverBag then
      bag, slot = quiverBag, quiverSlot
    elseif not bag then
      bag, slot = I.FreeSlot()
    end
  end
  if bag and C_Container and C_Container.PickupContainerItem then
    Try(C_Container.PickupContainerItem, bag, slot)
  elseif UIErrorsFrame and ERR_INV_FULL then
    UIErrorsFrame:AddMessage(ERR_INV_FULL, 1, 0.1, 0.1)
  end
end

-- An empty slot's line: a row with nothing in it, dim and grey, no words and no tooltip (the user,
-- 2026-12-04: "i want 24 empty slots. they shouldn't say empty slot. they just be, desaturated rows").
-- One for every free slot, under the last item; an item dropped on one goes into that slot. A plain
-- button, so it can be made at any time.
local HOLLOW_ALPHA = 0.6
local function NewHollow(view, parent)
  local cols = Columns()
  local hollow = CreateFrame("Button", nil, parent)
  hollow:SetSize(ROW_WIDTH, ROW_H)
  if hollow.RegisterForClicks then hollow:RegisterForClicks("LeftButtonUp") end
  hollow.card = hollow:CreateTexture(nil, "BACKGROUND")
  hollow.card:SetAllPoints()
  Art(hollow.card, ART.row, 8, 1, 1, 1, 0.03)
  local glow = hollow:CreateTexture(nil, "HIGHLIGHT")
  glow:SetAllPoints()
  glow:SetColorTexture(1, 0.9, 0.6, 0.06)
  hollow.well = hollow:CreateTexture(nil, "ARTWORK") -- the slot with nothing in it
  hollow.well:SetSize(18, 18)
  hollow.well:SetPoint("LEFT", cols.icon.x + 1, 0)
  hollow.well:SetColorTexture(0, 0, 0, 0.5)
  hollow.frame = hollow:CreateTexture(nil, "OVERLAY")
  hollow.frame:SetPoint("TOPLEFT", hollow.well, "TOPLEFT", -2, 2)
  hollow.frame:SetPoint("BOTTOMRIGHT", hollow.well, "BOTTOMRIGHT", 2, -2)
  Art(hollow.frame, ART.slot)
  for _, tex in ipairs({ hollow.card, hollow.frame }) do
    if tex.SetDesaturated then tex:SetDesaturated(true) end
    tex:SetAlpha(HOLLOW_ALPHA)
  end
  local function Drop(self) DropHeld(view, self.bag, self.slot) end
  hollow:SetScript("OnClick", Drop)
  hollow:SetScript("OnReceiveDrag", Drop)
  return hollow
end

-- Destroys the cheapest junk stack, without asking: the button names it before the click. Returns
-- what went, or nil.
function ns.DestroyCheapestJunk()
  if GetCursorInfo and GetCursorInfo() then
    ns.Print("Put down what you're holding first.")
    return nil
  end
  I.Scan() -- the bags as they are this instant
  local pick = I.CheapestJunk()
  if not pick then
    ns.Print("No junk in your bags.")
    return nil
  end
  if not (C_Container and C_Container.PickupContainerItem and DeleteCursorItem and GetCursorInfo) then return nil end
  Try(C_Container.PickupContainerItem, pick.bag, pick.slot)
  local id = Held()
  if not id or (id ~= 0 and id ~= pick.id) then -- not what the list said: put it back, destroy nothing
    if ClearCursor then ClearCursor() end
    ns.Print("Couldn't pick up " .. pick.name .. ". Nothing was destroyed.")
    return nil
  end
  pcall(DeleteCursorItem)
  if Held() then -- the game refused
    if ClearCursor then ClearCursor() end
    ns.Print("The game didn't destroy " .. pick.name .. ". Drag it out of your bags to destroy it.")
    return nil
  end
  local what = (pick.count > 1 and (pick.count .. " ") or "") .. (pick.link or pick.name)
  ns.Print("Destroyed " .. what .. (pick.value > 0 and (", worth " .. ns.Money(pick.value) .. " to a vendor.") or ", worth nothing to a vendor."))
  if PlaySound and SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
  return pick
end

----------------------------------------------------------------------
-- Sorting the bags (the user, 2026-12-05: "a sort bag feature, that puts stuff in there optimal spots /
-- stacks stuff. ammo in ammo bag. stacks on stacks"). "Sort bags" by the search box. Items.lua works out
-- each pass (stacks together, then what a quiver, ammo pouch, profession bag or the reagent bag takes
-- into it, then the ordinary bags in the list's order of kinds); here each pass's moves are made at once
-- (pick up, put down), then it waits for the game to let go of the moved items and asks for the next.
-- Out of combat only, and never with something in your hand. The game's item sounds are muted while it
-- runs (as EllesmereUIBags does), and its own bag-sorting sound plays at the end.
----------------------------------------------------------------------

local SORT_PASS = 0.1  -- seconds between a pass and the next look
local SORT_WAIT = 5    -- seconds to wait for the game to let go of moved items before stopping
local SORT_MAX = 80    -- passes in one go, at most
local sorting          -- { passes, waited, same, last, refused, sfx, plan, word } while sorting or emptying

local function Sfx(value)
  if not (GetCVar and SetCVar) then return nil end
  local was = GetCVar("Sound_EnableSFX")
  if value ~= nil then pcall(SetCVar, "Sound_EnableSFX", value) end
  return was
end

local function SortDone(why)
  local s = sorting
  if not s then return end
  sorting = nil
  if s.sfx ~= nil then
    Sfx(s.sfx)
    if ns.db then ns.db.sfxWas = nil end
  end
  if not why and s.word == "Emptying" and (s.stuck or 0) > 0 then
    why = s.stuck .. (s.stuck == 1 and " stack stayed" or " stacks stayed") .. " in the ammo bag: no room in your other bags."
  end
  if why then
    ns.Print(why)
  elseif s.sfx == "1" and PlaySound and SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 then
    PlaySound(SOUNDKIT.UI_BAG_SORTING_01, "Master")
  end
  I.Scan()
  ns.Refresh()
end

local function SortPass()
  local s = sorting
  if not s then return end
  local C = C_Container
  if InCombatLockdown and InCombatLockdown() then return SortDone(s.word .. " stopped: you're in a fight.") end
  if not (C and C.PickupContainerItem) or (GetCursorInfo and GetCursorInfo()) then
    return SortDone(s.word .. " stopped: something is in your hand.")
  end
  local moves, waiting, stuck = s.plan(I.BagState(), s.refused)
  if s.word == "Emptying" then s.stuck = stuck end
  if waiting then
    s.waited = s.waited + SORT_PASS
    if s.waited > SORT_WAIT then return SortDone(s.word .. " stopped: the game is still holding an item.") end
    return ns.Later("sort", SORT_PASS, SortPass)
  end
  s.waited = 0
  if not moves[1] then return SortDone() end
  local parts = {}
  for _, m in ipairs(moves) do parts[#parts + 1] = table.concat(m, ":") end
  local key = table.concat(parts, ";")
  if key == s.last then s.same = s.same + 1 else s.same, s.last = 0, key end
  if s.same >= 2 or s.passes >= SORT_MAX then return SortDone(s.word .. " stopped: the game isn't taking the moves.") end
  s.passes = s.passes + 1
  for _, m in ipairs(moves) do
    Try(C.PickupContainerItem, m[1], m[2])
    local id = Held()
    if id and id ~= 0 and id ~= m[5] then -- not what was read there: put it back
      if ClearCursor then ClearCursor() end
    elseif id then
      Try(C.PickupContainerItem, m[3], m[4])
      if Held() then -- the game wouldn't put it there: back where it was, and not tried there again
        s.refused[m[5]] = true
        if ClearCursor then ClearCursor() end
      end
    end
  end
  ns.Later("sort", SORT_PASS, SortPass)
end

-- Starts moving items: `plan(state, refused)` gives each pass's moves, `word` names the job in chat.
local function StartMoves(plan, word, fight)
  if sorting then return true end
  if InCombatLockdown and InCombatLockdown() then
    ns.Print(fight)
    return false
  end
  if GetCursorInfo and GetCursorInfo() then
    ns.Print("Put down what you're holding first.")
    return false
  end
  sorting = { passes = 0, waited = 0, same = 0, refused = {}, plan = plan, word = word }
  local was = Sfx("0")
  if was ~= nil then
    sorting.sfx = was
    if ns.db then ns.db.sfxWas = was end -- put back at the next login if the game ends mid-sort
  end
  SortPass()
  return true
end

-- Starts sorting the bags. False (and why, in chat) when it can't now.
function ns.SortBags()
  return StartMoves(I.SortMoves, "Sorting", "Bags can't be sorted in a fight.")
end

-- Starts emptying the quiver or ammo pouch into the other bags, to swap it.
function ns.EmptyAmmoBag()
  return StartMoves(I.EmptyMoves, "Emptying", "The quiver can't be emptied in a fight.")
end

function ns.Sorting() return sorting ~= nil end

-- A small button with a word on it, in Forever's dark button art, as wide as its word. With `template`
-- it is made from that template of the game's, whose click then does the work.
local function TextButton(parent, text, template)
  local b
  if template then -- one of the game's own buttons under our look; `theirs` says the client had it
    local ok, made = pcall(CreateFrame, "Button", nil, parent, template)
    if ok and made then b, made.theirs = made, true end
  end
  b = b or CreateFrame("Button", nil, parent)
  b.back = b:CreateTexture(nil, "BACKGROUND")
  b.back:SetAllPoints()
  b.label = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  b.label:SetPoint("CENTER", 0, 0)
  function b:Say(word) -- its word, and its width with it
    if self.word == word then return end
    self.word = word
    self.label:SetText(word)
    local w = self.label.GetStringWidth and self.label:GetStringWidth()
    if type(w) ~= "number" or w <= 0 then w = #word * 6 end
    self:SetSize(math.floor(w + 0.5) + 28, 22)
  end
  b:Say(text)
  function b:Paint()
    local art = ART.button
    if self.off then art = ART.buttonOff elseif self.down then art = ART.buttonDown elseif self.over then art = ART.buttonHover end
    Art(self.back, art, 10, 0.12, 0.1, 0.08, 0.9)
    if self.off then self.label:SetTextColor(0.5, 0.5, 0.5) else self.label:SetTextColor(1, 0.82, 0) end
  end
  b:SetScript("OnMouseDown", function(self) self.down = true self:Paint() end)
  b:SetScript("OnMouseUp", function(self) self.down = false self:Paint() end)
  b:Paint()
  return b
end

local function SavePlace(view, frame)
  local ui = UIState(view)
  local left, top = frame:GetLeft(), frame:GetTop()
  if ui and left and top then
    ui.pos = { left, top - (UIParent:GetHeight() or 0) }
    ui.height = math.floor((frame:GetHeight() or DEFAULT_H) + 0.5)
  end
end

----------------------------------------------------------------------
-- The bank's bag slots: the second row of the bank window's foot (the user, 2026-12-04: "the same ui but
-- for the bank. with all the bank bells and whistles to view bag slots and buy slots"). Forever's bank
-- has bag slots, bought in order; each holds a bag, whose slots join the bank's. A slot shows its bag and
-- how many of that bag's slots are free; click or drag to pick the bag up, or to put a held one in; the
-- lines of what's in it light up under the pointer. Slots not bought yet are locked. Buying is the game's
-- own purchase button under our look (its click asks first, then buys): an addon's own code may not buy.
----------------------------------------------------------------------

local BAG_SLOT, BAG_GAP = 26, 4
-- The foot's two rows, set so the space SEEN is the same (11 px, measured on the simulator's picture line
-- by line) between the divider, the Free slots band, the bag slots and the sheet's bottom line: the band's
-- art ends 3 inside its frame, the slots' art fills theirs.
local BANK_ROW_GAP = 8
local BANK_FOOT_H = FOOT_SLOTS + 26 + BANK_ROW_GAP + BAG_SLOT + 10
local BANK_ART = { bagFrame = "bank-frame-bag-slotframe", bagBack = "bank-frame-bag-slot-bg", lock = "bankslot-icon-lock" }

local function PickBag(self)
  local d = self.data
  if not (d and d.bought and d.holder) then return end
  if C_Container and C_Container.PickupContainerItem then Try(C_Container.PickupContainerItem, d.holder, d.n) end
end

-- Lights the lines whose stack is in that container (nil: none).
local function Light(view, bag)
  view.hotBag = bag
  for _, row in pairs(view.rows) do
    row.hot:SetShown(bag ~= nil and row.data ~= nil and InBag(row.data, bag))
  end
end

local function MakeBagSlot(view, parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(BAG_SLOT, BAG_SLOT)
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  if b.RegisterForDrag then b:RegisterForDrag("LeftButton") end
  b.back = b:CreateTexture(nil, "BACKGROUND")
  b.back:SetAllPoints()
  Art(b.back, BANK_ART.bagBack, nil, 0, 0, 0, 0.5)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 3, -3)
  b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.edge = b:CreateTexture(nil, "OVERLAY")
  b.edge:SetAllPoints()
  if not Art(b.edge, BANK_ART.bagFrame) then Art(b.edge, ART.slot) end
  b.lock = b:CreateTexture(nil, "OVERLAY", nil, 2)
  b.lock:SetPoint("TOPLEFT", 3, -3)
  b.lock:SetPoint("BOTTOMRIGHT", -3, 3)
  Art(b.lock, BANK_ART.lock, nil, 0, 0, 0, 0.55)
  b.free = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  b.free:SetPoint("BOTTOMRIGHT", -2, 2)
  b.free:SetTextColor(1, 1, 1)
  local glow = b:CreateTexture(nil, "HIGHLIGHT")
  glow:SetPoint("TOPLEFT", 3, -3)
  glow:SetPoint("BOTTOMRIGHT", -3, 3)
  glow:SetColorTexture(1, 0.9, 0.6, 0.15)
  b:SetScript("OnClick", PickBag)
  b:SetScript("OnDragStart", PickBag)
  b:SetScript("OnReceiveDrag", PickBag)
  b:SetScript("OnEnter", function(self)
    local d = self.data
    if not d then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if d.id and d.holder and GameTooltip.SetBagItem then
      GameTooltip:SetBagItem(d.holder, d.n)
      GameTooltip:AddLine(string.format("%d of its %d slots free", d.free or 0, d.total or 0), 0.9, 0.72, 0.36)
      Light(view, d.bag)
    elseif d.bought then
      GameTooltip:AddLine("Bank bag slot", 1, 0.82, 0)
      GameTooltip:AddLine("Empty. Put a bag in it, and the bag's slots are added to your bank.", 1, 1, 1, true)
    else
      GameTooltip:AddLine("Bank bag slot", 1, 0.82, 0)
      local facts = view.bank
      if facts and facts.cost and facts.next == d.n then
        GameTooltip:AddLine("Not bought yet. It is the next one you can buy.", 1, 1, 1, true)
        GameTooltip:AddDoubleLine("Price", ns.Money(facts.cost, true), 1, 1, 1, facts.canAfford and 1 or 1, facts.canAfford and 1 or 0.25, facts.canAfford and 1 or 0.2)
      else
        GameTooltip:AddLine("Not bought yet. The slots are bought in order.", 1, 1, 1, true)
      end
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function()
    Light(view, nil)
    GameTooltip:Hide()
  end)
  return b
end

-- The row itself: its label, the slots (made as PaintBank finds them), and at its right end the next
-- slot's price and the button that buys it.
local function MakeBankBags(view, frame, foot, slots)
  local cols = Columns()
  local strip = CreateFrame("Frame", nil, foot)
  strip:SetPoint("TOPLEFT", slots, "BOTTOMLEFT", 0, -BANK_ROW_GAP)
  strip:SetSize(ROW_WIDTH, BAG_SLOT)
  strip.label = SmallText(strip, "GameFontNormal")
  strip.label:SetPoint("LEFT", cols.name.x, 0)
  strip.label:SetText("Bag slots")
  strip.buttons = {}
  strip.x = slots.textX
  local kind = Enum and Enum.BankType and Enum.BankType.Character
  local buy = TextButton(strip, "Buy bag slot", "BankPanelPurchaseButtonScriptTemplate")
  buy:SetPoint("RIGHT", strip, "RIGHT", -JUNK_RIGHT, 0)
  if buy.theirs then
    -- the game's button buys for whichever bank its own window shows unless told which
    if buy.SetAttribute and kind ~= nil then pcall(buy.SetAttribute, buy, "overrideBankType", kind) end
  else -- a client without that button: the game's own question, asked from here
    buy:SetScript("OnClick", function()
      if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs.CONFIRM_BUY_BANK_TAB then
        StaticPopup_Show("CONFIRM_BUY_BANK_TAB", nil, nil, { bankType = kind })
      end
    end)
  end
  buy:SetScript("OnEnter", function(self)
    self.over = true
    self:Paint()
    local facts = view.bank
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if facts and facts.first then
      GameTooltip:AddLine("Purchase bank slot", 1, 0.82, 0)
      GameTooltip:AddLine("Your first bank slot is free. It gives you the bank's own slots; after it, bag slots can be bought.", 1, 1, 1, true)
    else
      GameTooltip:AddLine("Buy bag slot", 1, 0.82, 0)
      GameTooltip:AddLine("Buys the next bag slot of your bank. Put a bag in it, and the bag's slots are added to your bank.", 1, 1, 1, true)
    end
    if facts and facts.cost and not facts.first then
      local r, g, b2 = 1, 1, 1
      if not facts.canAfford then r, g, b2 = 1, 0.25, 0.2 end
      GameTooltip:AddDoubleLine("Price", ns.Money(facts.cost, true), 1, 1, 1, r, g, b2)
      if not facts.canAfford then GameTooltip:AddLine("You don't have that much.", 1, 0.3, 0.25, true) end
    end
    GameTooltip:AddLine("The game asks before it buys.", 0.4, 0.8, 1, true)
    GameTooltip:Show()
  end)
  buy:SetScript("OnLeave", function(self)
    self.over = false
    self:Paint()
    GameTooltip:Hide()
  end)
  strip.buy = buy
  strip.cost = SmallText(strip, "GameFontHighlightSmall")
  strip.cost:SetPoint("RIGHT", buy, "LEFT", -JUNK_GAP, 0)
  strip.cost:SetJustifyH("RIGHT")
  frame.bagRow = strip
end

local function PaintBank(view, frame)
  local strip = frame.bagRow
  if not strip then return end
  local facts = I.BankSlots()
  view.bank = facts
  if ns.db then -- what the game said, for reading after a /reload if buying misbehaves again
    ns.db.client = ns.db.client or {}
    ns.db.client.bankBuy = { max = facts.max, bought = facts.bought, can = facts.can, next = facts.next, cost = facts.cost }
  end
  local x = strip.x
  for i, d in ipairs(facts.slots) do
    local b = strip.buttons[i]
    if not b then
      b = MakeBagSlot(view, strip)
      strip.buttons[i] = b
    end
    b.data = d
    b:ClearAllPoints()
    b:SetPoint("LEFT", strip, "LEFT", x, 0)
    x = x + BAG_SLOT + BAG_GAP
    b.icon:SetTexture(d.icon)
    b.icon:SetShown(d.icon ~= nil)
    b.lock:SetShown(not d.bought)
    for _, tex in ipairs({ b.back, b.edge }) do -- a slot not bought: dim and grey
      if tex.SetDesaturated then tex:SetDesaturated(not d.bought) end
      tex:SetAlpha(d.bought and 1 or 0.55)
    end
    b.free:SetText(d.id and (d.total or 0) > 0 and d.free or "")
    b:Show()
  end
  for i = #facts.slots + 1, #strip.buttons do strip.buttons[i]:Hide() end
  strip.slotsEnd = x - BAG_GAP
  if facts.next then
    strip.buy:Say(facts.first and "Purchase bank slot" or "Buy bag slot")
    strip.buy.off = not facts.canAfford
    strip.buy:Paint()
    strip.buy:Show()
    strip.cost:SetText(facts.first and "|cff8c8c8cFree|r" or facts.cost and ("|cff8c8c8cNext slot|r  " .. (facts.canAfford and "" or "|cffff4033") .. ns.Money(facts.cost, true) .. (facts.canAfford and "" or "|r")) or "")
  else
    strip.buy:Hide()
    strip.cost:SetText((facts.max > 1 and facts.bought >= facts.max) and "|cff8c8c8cEvery bag slot bought|r" or "")
  end
  strip.cost:ClearAllPoints()
  if facts.next then
    strip.cost:SetPoint("RIGHT", strip.buy, "LEFT", -JUNK_GAP, 0)
  else
    strip.cost:SetPoint("RIGHT", strip, "RIGHT", -JUNK_RIGHT, 0)
  end
end

local function Build(view)
  if view.window then return view.window end
  local bank = view.place == "bank"
  local footH = bank and BANK_FOOT_H or FOOT_H
  local cols = Columns()
  local WIDTH = ROW_WIDTH + 52
  local frame = CreateFrame("Frame", bank and "BagLedgerBankFrame" or "BagLedgerFrame", UIParent, "PortraitFrameTemplate")
  local ui = UIState(view)
  local height = ui and type(ui.height) == "number" and math.max(MIN_H, math.min(MAX_H, ui.height)) or DEFAULT_H
  frame:SetSize(WIDTH, height)
  frame:SetFrameStrata("MEDIUM")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePlace(view, self)
  end)
  if type(frame.CloseButton) == "table" and frame.CloseButton.HookScript then
    frame.CloseButton:HookScript("OnClick", function()
      if bank then
        ns.CloseBank() -- closing the bank's window ends the visit, as closing the game's does
        return
      end
      I.MarkSeen() -- what it showed is no longer new
      if UIState() then UIState().open = false end
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
    end)
  end
  if frame.SetTitle then frame:SetTitle(bank and "Bank" or "Bag Ledger") end
  if frame.SetPortraitToAsset then pcall(frame.SetPortraitToAsset, frame, bank and BankIcon() or ns.ICON) end

  -- The bank's stone behind everything under the title bar
  local function Stone() Tile(frame, ART.stone, 3, 22, WIDTH - 6, (frame:GetHeight() or height) - 25) end
  Stone()
  frame:SetScript("OnSizeChanged", function() ns.Run("stone", Stone) end)
  -- A click raises the window: the rows' slot buttons are put back above it (see PinRow), at once
  -- when its level moves and a few times a second besides.
  local levelAt, since, cdSince = nil, 0, 0
  frame:SetScript("OnUpdate", function(self, elapsed)
    local level = self:GetFrameLevel()
    since = since + (tonumber(elapsed) or 0)
    if ns.cooling then -- something is on cooldown: its letters count down
      cdSince = cdSince + (tonumber(elapsed) or 0)
      if cdSince >= CD_TICK then
        cdSince = 0
        PaintCooldowns()
      end
    end
    if level ~= levelAt or since >= 0.25 then
      local moved = level ~= levelAt
      levelAt, since = level, 0
      PinRows(view)
      if moved then NoteLayers(view.rows[1]) end
    end
  end)

  -- Search, and (the bags) the gold you carry
  local ok, search = pcall(CreateFrame, "EditBox", bank and "BagLedgerBankSearch" or "BagLedgerSearch", frame, "SearchBoxTemplate")
  if ok and search then
    search:SetSize(190, 20)
    search:SetPoint("TOPLEFT", 70, -SEARCH_TOP)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
      local text = self:GetText() or ""
      if text ~= view.state.search then
        view.state.search = text
        ns.Refresh()
      end
    end)
    frame.search = search
  end
  -- Sorting the bags (the bags' window only): right of the search box
  if not bank then
    local sort = TextButton(frame, "Sort bags")
    if search then sort:SetPoint("LEFT", search, "RIGHT", SORT_GAP, 0) else sort:SetPoint("TOPLEFT", 270, -SEARCH_TOP + 1) end
    sort:SetScript("OnClick", function()
      ns.Run("sort", function()
        ns.SortBags()
        ns.Refresh()
      end)
    end)
    sort:SetScript("OnEnter", function(self)
      self.over = true
      self:Paint()
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine("Sort bags", 1, 0.82, 0)
      GameTooltip:AddLine("Stacks what goes together, puts ammo in its quiver or pouch, reagents in the reagent bag, and the rest in the list's order.", 1, 1, 1, true)
      if ns.Sorting() then GameTooltip:AddLine("Sorting...", 0.4, 0.8, 1) end
      GameTooltip:Show()
    end)
    sort:SetScript("OnLeave", function(self)
      self.over = false
      self:Paint()
      GameTooltip:Hide()
    end)
    frame.sort = sort
    -- emptying the quiver or ammo pouch, to swap it: beside Sort bags, on the Quiver tab while it holds anything
    local empty = TextButton(frame, "Empty quiver")
    empty:SetPoint("LEFT", sort, "RIGHT", SORT_GAP, 0)
    empty:SetScript("OnClick", function()
      ns.Run("empty", function()
        ns.EmptyAmmoBag()
        ns.Refresh()
      end)
    end)
    empty:SetScript("OnEnter", function(self)
      self.over = true
      self:Paint()
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(self.word or "Empty quiver", 1, 0.82, 0)
      GameTooltip:AddLine("Moves your ammo out into your other bags, so the bag can be swapped.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    empty:SetScript("OnLeave", function(self)
      self.over = false
      self:Paint()
      GameTooltip:Hide()
    end)
    empty:Hide()
    frame.unload = empty
  end
  -- Your gold: a plate of its own at the top right, large, every coin down to the copper (the bags only:
  -- with both windows up it would be there twice)
  if not bank then
    local purse = CreateFrame("Frame", nil, frame)
    purse:SetSize(230, PURSE_H)
    purse:SetPoint("TOPRIGHT", -12, -PURSE_TOP)
    Boxed(purse, "BACKGROUND", purse, ART.barBack, PURSE_CAP, 0, 0, 0, 0.55)
    local purseLabel = SmallText(purse, "GameFontNormalSmall")
    purseLabel:SetPoint("LEFT", PURSE_EDGE.left + PURSE_PAD, PURSE_UP)
    purseLabel:SetText("Gold")
    frame.gold = SmallText(purse, "GameFontHighlightLarge")
    frame.gold:SetPoint("RIGHT", -(PURSE_EDGE.right + PURSE_PAD) - 2, PURSE_UP) -- 2: the last coin is drawn that far to the right of its place
    frame.gold:SetJustifyH("RIGHT")
    frame.purse, frame.purseLabel = purse, purseLabel
  end

  frame.tabs = {}
  for i, spec in ipairs(I.TABS) do frame.tabs[i] = MakeTab(view, frame, spec) end
  PlaceTabs(view, frame)
  frame.tally = SmallText(frame)
  frame.tally:SetPoint("TOPRIGHT", -16, -TALLY_TOP)
  frame.tally:SetJustifyH("RIGHT")
  frame.tally:SetTextColor(0.7, 0.7, 0.7)

  -- The sheet: headings, the list, then the free slots and the junk button, inside Forever's inset frame
  local inset = CreateFrame("Frame", nil, frame)
  inset:SetPoint("TOPLEFT", 8, -TOP)
  inset:SetPoint("BOTTOMRIGHT", -8, 10)
  frame.inset = inset
  local dark = inset:CreateTexture(nil, "BACKGROUND", nil, -6)
  dark:SetPoint("TOPLEFT", 3, -3)
  dark:SetPoint("BOTTOMRIGHT", -3, 3)
  dark:SetColorTexture(0.03, 0.025, 0.02, 0.72)
  local edge = CreateFrame("Frame", nil, inset)
  edge:SetAllPoints()
  if edge.SetFrameLevel and inset.GetFrameLevel then edge:SetFrameLevel((inset:GetFrameLevel() or 1) + 40) end
  local border = edge:CreateTexture(nil, "OVERLAY")
  border:SetAllPoints()
  Art(border, ART.inset, 26)

  local strip = CreateFrame("Frame", nil, inset)
  strip:SetPoint("TOPLEFT", 6, -6)
  strip:SetSize(ROW_WIDTH, HEAD_H)
  local band = strip:CreateTexture(nil, "BACKGROUND")
  band:SetPoint("TOPLEFT", 0, 0)
  band:SetPoint("BOTTOMRIGHT", inset, "TOPRIGHT", -6, -6 - HEAD_H)
  Art(band, ART.head, nil, 0.16, 0.12, 0.08, 0.9)
  local pinHead = strip:CreateTexture(nil, "OVERLAY")
  pinHead:SetSize(14, 12)
  pinHead:SetPoint("BOTTOMLEFT", cols.pin.x + 2, 5)
  Art(pinHead, ART.star, nil, 1, 0.82, 0, 1)
  pinHead:SetAlpha(0.8)
  frame.heads = {}
  for _, col in ipairs(cols) do
    if col.sort then frame.heads[#frame.heads + 1] = MakeHead(view, strip, col) end
  end

  local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 6, -(6 + HEAD_H + 2))
  scroll:SetPoint("BOTTOMRIGHT", -28, 6 + footH)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(ROW_WIDTH, 10)
  scroll:SetScrollChild(content)
  frame.content, frame.scroll = content, scroll
  frame.pinLine = content:CreateTexture(nil, "ARTWORK")
  frame.pinLine:SetSize(ROW_WIDTH - 40, 7)
  Art(frame.pinLine, ART.divider, nil, 0.6, 0.45, 0.2, 0.6)
  -- "New": a heading over what has come into the bags since the window last showed them, and a line under them
  frame.newHead = content:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  frame.newHead:SetPoint("TOPLEFT", content, "TOPLEFT", cols.name.x, 0)
  frame.newHead:SetHeight(NEW_H)
  frame.newHead:SetJustifyH("LEFT")
  frame.newHead:SetText("New")
  frame.newHead:Hide()
  frame.newLine = content:CreateTexture(nil, "ARTWORK")
  frame.newLine:SetSize(ROW_WIDTH - 40, 7)
  Art(frame.newLine, ART.divider, nil, 0.6, 0.45, 0.2, 0.6)
  frame.newLine:Hide()
  frame.empty = content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
  frame.empty:SetPoint("TOP", 0, -24)
  frame.hollows = view.hollows

  -- The foot (no divider over it: the user, 2026-12-05, "delete the weird horizontal line at top of free
  -- slots row")
  local foot = CreateFrame("Frame", nil, inset)
  foot:SetPoint("BOTTOMLEFT", 6, 6)
  foot:SetSize(ROW_WIDTH, footH)
  frame.foot = foot
  -- Free slots: a row of its own, and the place to drop an item into the bags
  local slots = CreateFrame("Button", nil, foot)
  slots:SetPoint("TOPLEFT", 0, -FOOT_SLOTS)
  slots:SetSize(ROW_WIDTH, 26)
  if slots.RegisterForClicks then slots:RegisterForClicks("LeftButtonUp") end
  local card = slots:CreateTexture(nil, "BACKGROUND")
  card:SetAllPoints()
  Art(card, ART.row, 8, 1, 1, 1, 0.03)
  local glow = slots:CreateTexture(nil, "HIGHLIGHT")
  glow:SetAllPoints()
  glow:SetColorTexture(1, 0.9, 0.6, 0.08)
  slots.icon = slots:CreateTexture(nil, "ARTWORK")
  slots.icon:SetSize(18, 18)
  slots.icon:SetPoint("LEFT", cols.icon.x + 1, 0)
  slots.icon:SetTexture(bank and BankIcon() or ns.ICON)
  slots.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local slotArt = slots:CreateTexture(nil, "OVERLAY")
  slotArt:SetPoint("TOPLEFT", slots.icon, "TOPLEFT", -2, 2)
  slotArt:SetPoint("BOTTOMRIGHT", slots.icon, "BOTTOMRIGHT", 2, -2)
  Art(slotArt, ART.slot)
  slots.count = Cell(slots, cols.count, "GameFontHighlight")
  slots.label = SmallText(slots, "GameFontNormal")
  slots.label:SetPoint("LEFT", cols.name.x, 0)
  slots.label:SetText("Free slots")
  slots.text = SmallText(slots, "GameFontHighlightSmall") -- the special bags, in grey: "Quiver 0 of 14 · Reagent bag 2 of 8"
  slots.text:SetPoint("LEFT", cols.name.x + 82, 0)
  slots.text:SetJustifyH("LEFT")
  slots.textX = cols.name.x + 82
  slots:SetScript("OnClick", function() DropHeld(view) end)
  slots:SetScript("OnReceiveDrag", function() DropHeld(view) end)
  slots:SetScript("OnEnter", function(self)
    local s = I.Slots(view.place)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Free slots", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(bank and "Bank" or "Bags", string.format("%d of %d free", s.free, s.total), 1, 1, 1, 1, 1, 1)
    for _, g in ipairs(s.groups) do
      GameTooltip:AddDoubleLine(g.label, string.format("%d of %d free", g.free, g.total), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("Drop an item here to put it in a free slot.", 0.4, 0.8, 1, true)
    GameTooltip:Show()
  end)
  slots:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame.slots = slots

  if bank then
    MakeBankBags(view, frame, foot, slots)
  else
    -- Throwing things away: the cheapest junk in one click, at the right end of the Free slots row (its own
    -- button over the row, so a click on it is never a drop into the bags)
    local junk = TextButton(foot, "Delete cheapest junk")
    junk:SetPoint("RIGHT", slots, "RIGHT", -JUNK_RIGHT, 0)
    if junk.SetFrameLevel and slots.GetFrameLevel then junk:SetFrameLevel((slots:GetFrameLevel() or 1) + 2) end
    junk:SetScript("OnClick", function()
      ns.Run("junk", function()
        ns.DestroyCheapestJunk()
        ns.Refresh()
      end)
    end)
    junk:SetScript("OnEnter", function(self)
      self.over = true
      self:Paint()
      local pick = I.CheapestJunk()
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Delete cheapest junk", 1, 0.82, 0)
      if pick then
        GameTooltip:AddLine("Destroys the grey stack a vendor pays the least for, to free a slot.", 1, 1, 1, true)
        GameTooltip:AddDoubleLine((pick.count > 1 and (pick.count .. " ") or "") .. pick.name, pick.value > 0 and ns.Money(pick.value, true) or "no vendor price", 0.62, 0.62, 0.62, 1, 1, 1)
        GameTooltip:AddLine("One click and it's gone: this doesn't ask first.", 1, 0.3, 0.25, true)
        GameTooltip:AddLine("A pinned item is never destroyed.", 0.4, 0.8, 1, true)
      else
        GameTooltip:AddLine("No junk in your bags.", 1, 1, 1, true)
      end
      GameTooltip:Show()
    end)
    junk:SetScript("OnLeave", function(self)
      self.over = false
      self:Paint()
      GameTooltip:Hide()
    end)
    frame.junk = junk

    -- which junk goes next, left of the button (left out when the special bags' words leave it no room)
    frame.junkNext = SmallText(slots, "GameFontHighlightSmall")
    frame.junkNext:SetPoint("RIGHT", junk, "LEFT", -JUNK_GAP, 0)
    frame.junkNext:SetJustifyH("RIGHT")
  end

  -- Taller or shorter: drag the corner
  if frame.SetResizable then
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(WIDTH, MIN_H, WIDTH, MAX_H) end
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    if grip.SetFrameLevel and frame.GetFrameLevel then grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 60) end
    grip:SetNormalTexture([[Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up]])
    grip:SetHighlightTexture([[Interface\ChatFrame\UI-ChatIM-SizeGrabber-Highlight]])
    grip:SetPushedTexture([[Interface\ChatFrame\UI-ChatIM-SizeGrabber-Down]])
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
      frame:StopMovingOrSizing()
      SavePlace(view, frame)
    end)
    Tip(grip, "Height", "Drag to make the list taller or shorter.")
  end

  frame:Hide()
  view.window = frame
  HookTooltip()
  return frame
end

----------------------------------------------------------------------
-- Filling it in
----------------------------------------------------------------------

local function PaintSlots(view, frame)
  local s = I.Slots(view.place)
  local slots = frame.slots
  if s.total > 0 and (s.free <= 2 or s.free / s.total <= 0.08) then
    slots.count:SetTextColor(1, 0.25, 0.2)
  elseif s.total > 0 and s.free / s.total <= 0.25 then
    slots.count:SetTextColor(1, 0.82, 0.2)
  else
    slots.count:SetTextColor(0.5, 1, 0.4)
  end
  slots.count:SetText(s.free)
  -- the green number is the free slots; beside the label only the special bags, in grey (the user,
  -- 2026-12-04: "remove the redundant 24 of 52 free"). The bags' total is in the row's tooltip.
  local parts = {}
  for _, g in ipairs(s.groups) do parts[#parts + 1] = string.format("%s %d of %d", g.label, g.free, g.total) end
  slots.text:SetText(#parts > 0 and ("|cff8c8c8c" .. table.concat(parts, "  ·  ") .. "|r") or "")
end

-- The sort button: dim while sorting or in a fight.
local function PaintSort(view, frame)
  local busy = ns.Sorting() or (InCombatLockdown and InCombatLockdown()) or false
  frame.sort.off = busy
  frame.sort:Paint()
  local empty = frame.unload
  if not empty then return end
  if Tab(view) == "quiver" and I.AmmoBagHolds() then
    local word = I.AmmoTabName() == "Ammo Pouch" and "Empty pouch" or "Empty quiver"
    empty:Say(word)
    empty.off = busy
    empty:Paint()
    empty:Show()
  else
    empty:Hide()
  end
end

-- The junk button: lit while there is junk, with the stack it would destroy named beside it.
local function PaintJunk(frame)
  local pick = I.CheapestJunk()
  frame.junk.off = pick == nil
  frame.junk:Paint()
  if pick then
    frame.junkNext:SetText(string.format("|cff9d9d9dNext: %s%s|r  |cff8c8c8c·|r  %s", pick.count > 1 and (pick.count .. " ") or "", pick.name,
      pick.value > 0 and ns.Money(pick.value, true) or "|cff8c8c8cno vendor price|r"))
  else
    frame.junkNext:SetText("|cff8c8c8cNo junk in your bags|r")
  end
  -- it shares the row with the free slots' words: shown only when it clears them
  local slots = frame.slots
  local words = slots.text.GetStringWidth and slots.text:GetStringWidth()
  local note = frame.junkNext.GetStringWidth and frame.junkNext:GetStringWidth()
  local fits = true
  if type(words) == "number" and type(note) == "number" then
    local from = (slots.text:GetText() or "") ~= "" and (slots.textX + words + JUNK_GAP + 2) or slots.textX
    local to = slots:GetWidth() - JUNK_RIGHT - frame.junk:GetWidth() - JUNK_GAP
    fits = note <= to - from
  end
  frame.junkNext:SetShown(fits)
end

local function Refresh(view)
  local frame = view.window
  if not (frame and frame:IsShown()) then return end
  local rows, hollows, state = view.rows, view.hollows, view.state
  local sort = Sort(view)
  local tab = Tab(view)
  -- the order stays while the window stays open (selling or using a stack doesn't reshuffle the lines);
  -- it is worked out afresh on opening, and on a new tab, sort, search or pin
  local sig = table.concat({ tab, sort.key, tostring(sort.desc), state.search or "", I.pinTurn or 0 }, "|")
  local keep = state.order and state.order.sig == sig and state.order.ranks or nil
  local list, totals = I.Rows({ place = view.place, tab = tab, search = state.search, sort = sort, keep = keep })
  state.order = { sig = sig, ranks = totals.ranks }

  local counts = I.TabCounts(view.place)
  for _, h in ipairs(frame.heads) do
    local on = h.col.sort == sort.key
    h.label:SetTextColor(on and 1 or 0.85, on and 1 or 0.7, on and 1 or 0.35)
    h.arrow:SetShown(on)
    if on and h.arrowInfo then
      local a = h.arrowInfo -- the art points down: biggest first
      h.arrow:SetTexCoord(a.leftTexCoord, a.rightTexCoord, sort.desc and a.topTexCoord or a.bottomTexCoord, sort.desc and a.bottomTexCoord or a.topTexCoord)
    end
  end
  if not frame.purse then -- the bank: no gold plate, the tabs have the line to themselves
    PlaceTabs(view, frame)
    for _, t in ipairs(frame.tabs) do
      t.empty = (counts[t.key] or 0) == 0
      t:Paint(false)
    end
  else -- the plate is as wide as what's on it: the word, the amount, and room at both ends
    PaintSort(view, frame) -- first: the plate keeps clear of the sort and empty buttons
    frame.gold:SetText(ns.Purse(GetMoney and GetMoney() or 0, true))
    local amount = frame.gold.GetStringWidth and frame.gold:GetStringWidth()
    local word = frame.purseLabel.GetStringWidth and frame.purseLabel:GetStringWidth()
    local known = type(amount) == "number" and amount > 0 and type(word) == "number"
    local ends = PURSE_EDGE.left + PURSE_PAD + 2 + PURSE_PAD + PURSE_EDGE.right
    -- the tabs first: they may reach as far as the plate at its narrowest (the amount alone) leaves
    PlaceTabs(view, frame, known and frame:GetWidth() - 12 - math.min(400, ends + amount) - PURSE_CLEAR or nil)
    for _, t in ipairs(frame.tabs) do
      t.empty = (counts[t.key] or 0) == 0
      t:Paint(false)
    end
    if known then
      local full = ends + word + PURSE_GAP + amount
      -- beside the tabs since it begins level with the search box: in a narrow window (no auction columns)
      -- with a long amount, the word "Gold" goes rather than the plate covering the last tab
      local left = frame.tabsEnd or 0
      if frame.sort and frame.sort:GetRight() and frame:GetLeft() then left = math.max(left, frame.sort:GetRight() - frame:GetLeft()) end
      if frame.unload and frame.unload:IsShown() and frame.unload:GetRight() and frame:GetLeft() then left = math.max(left, frame.unload:GetRight() - frame:GetLeft()) end
      local room = frame:GetWidth() - 12 - left - PURSE_CLEAR
      local worded = full <= room
      if worded then frame.purseLabel:Show() else frame.purseLabel:Hide() end
      frame.purse:SetWidth(math.max(worded and 120 or 0, math.min(400, math.floor((worded and full or ends + amount) + 0.5))))
    end
  end
  local filtered = tab ~= "all" or state.search ~= ""
  frame.tally:SetText(filtered and string.format("%d of %d items", totals.items, totals.all) or string.format("%d items", totals.all))

  local y, short, pinEnd, newEnd = 0, 0, nil, nil
  local shownRows = 0
  if list[1] and list[1].new then y = -NEW_H end -- room for the "New" heading
  frame.newHead:SetShown(y < 0)
  for i, d in ipairs(list) do
    local row = rows[i]
    if not row then
      row = NewRow(view, frame.content)
      rows[i] = row
    end
    if not row then
      short = #list - i + 1 -- in combat: the rest are listed when it ends
      break
    end
    local last = list[i - 1]
    if last and last.new and not d.new then
      newEnd = y
      y = y - PIN_GAP
    elseif pinEnd == nil and last and not last.new and last.pinned and not d.pinned then
      pinEnd = y
      y = y - PIN_GAP
    end
    FillRow(row, d)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, y)
    row:Show()
    shownRows = i
    y = y - ROW_H - ROW_GAP
  end
  for i = shownRows + 1, #rows do
    if rows[i] then
      rows[i].data = nil
      rows[i]:Hide()
    end
  end
  view.poolShort = short > 0
  ns.poolShort = (bagsView.poolShort or bankView.poolShort) and true or false
  if newEnd then
    frame.newLine:ClearAllPoints()
    frame.newLine:SetPoint("TOP", frame.content, "TOP", 0, newEnd - 1)
    frame.newLine:Show()
  else
    frame.newLine:Hide()
  end
  if pinEnd then
    frame.pinLine:ClearAllPoints()
    frame.pinLine:SetPoint("TOP", frame.content, "TOP", 0, pinEnd - 1)
    frame.pinLine:Show()
  else
    frame.pinLine:Hide()
  end
  if #list == 0 then
    frame.empty:ClearAllPoints()
    frame.empty:SetPoint("TOP", frame.content, "TOP", 0, -24)
    local noAccount = view.place == "bank" and totals.all == 0 and I.BankSlots().first
    frame.empty:SetText(noAccount and "No bank slot bought yet. The first is free: Purchase bank slot, at the bottom right."
      or totals.all == 0 and (view.place == "bank" and "Your bank is empty." or "Your bags are empty.") or "Nothing here matches.")
    frame.empty:Show()
    y = -60
  elseif short > 0 then
    frame.empty:ClearAllPoints()
    frame.empty:SetPoint("TOP", frame.content, "TOP", 0, y - 6)
    frame.empty:SetText(string.format("%d more are listed when the fight ends.", short))
    frame.empty:Show()
    y = y - 30
  else
    frame.empty:ClearAllPoints()
    frame.empty:SetPoint("TOP", 0, -24)
    frame.empty:Hide()
  end
  -- the free slots, a dim empty line each, under the last item (on the Quiver tab: the quiver's)
  local open = I.OpenSlots(tab, view.place)
  for i, spot in ipairs(open) do
    local hollow = hollows[i]
    if not hollow then
      hollow = NewHollow(view, frame.content)
      hollows[i] = hollow
    end
    hollow.bag, hollow.slot = spot[1], spot[2]
    hollow:ClearAllPoints()
    hollow:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, y)
    hollow:Show()
    y = y - ROW_H - ROW_GAP
  end
  for i = #open + 1, #hollows do hollows[i]:Hide() end
  frame.content:SetHeight(-y + 4)

  PaintSlots(view, frame)
  if view.place == "bank" then
    PaintBank(view, frame)
  else
    PaintSort(view, frame)
    PaintJunk(frame)
  end
end

-- Both windows, whichever are up.
function ns.Refresh()
  Refresh(bagsView)
  Refresh(bankView)
end

-- The bags changed: read them again, and redraw if the window is up.
local Warm

function ns.Rescan()
  ns.stale = nil
  I.Scan()
  ns.Refresh()
  if bagsView.window and #bagsView.rows == 0 then ns.Run("warm", Warm) end
end

-- The bank changed (only read while it is open).
function ns.RescanBank()
  if not I.bankOpen then return end
  I.ScanBank()
  Refresh(bankView)
end

-- The bags' rows are made ahead of time, a few a frame and never in a fight, so a first open mid-fight
-- has them. (The bank's are made as it opens: you can't open a bank in a fight.)
function Warm()
  local window, rows = bagsView.window, bagsView.rows
  if not window or (InCombatLockdown and InCombatLockdown()) then return end
  local want = 0
  local s = I.Slots()
  want = s.total
  for _, g in ipairs(s.groups) do want = want + g.total end
  want = math.min(want, 200)
  local made = 0
  for i = 1, want do
    if not rows[i] then
      local row = NewRow(bagsView, window.content)
      if not row then return end
      row:Hide()
      rows[i] = row
      made = made + 1
      if made >= 12 then
        C_Timer.After(0.05, function() ns.Run("warm", Warm) end)
        return
      end
    end
  end
end

local function Show(view)
  local frame = Build(view)
  view.state.order = nil -- opened: the list is sorted afresh
  frame:ClearAllPoints()
  local ui = UIState(view)
  local pos = ui and ui.pos
  if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", pos[1], pos[2])
  elseif view.place == "bank" then
    frame:SetPoint("LEFT", UIParent, "LEFT", 80, 0)
  else
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -80, 0)
  end
  frame:Show()
  if view.place == "bank" then ns.RescanBank() else ns.Rescan() end
end

function ns.IsOpen() return bagsView.window ~= nil and bagsView.window:IsShown() end

function ns.Open()
  if ns.IsOpen() then return end
  if UIState() then UIState().open = true end
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_OPEN) end
  Show(bagsView)
end

function ns.Close()
  if not ns.IsOpen() then return end
  bagsView.window:Hide()
  I.MarkSeen() -- what it showed is no longer new
  if UIState() then UIState().open = false end
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
end

function ns.Toggle()
  if ns.IsOpen() then ns.Close() else ns.Open() end
end

----------------------------------------------------------------------
-- The bank's window. It stands in for the game's own bank window for as long as the bank is open: it
-- comes up when you open the bank and goes when the bank closes (you walk away, press Escape, or click
-- its X, which ends the visit). Not when another bag addon is running: that one keeps the bank, as it
-- keeps the bag keys. The game's bank frame is only moved under a hidden frame, never hidden or changed:
-- hiding it would end the visit, and the game goes on doing through it what only the game may do (buying
-- a slot; sending a right-clicked bag item to the bank).
----------------------------------------------------------------------

local parkedBank
local function ParkBank()
  local theirs = _G.BankFrame
  if not (type(theirs) == "table" and theirs.SetParent) then return false end
  if not parkedBank then
    parkedBank = CreateFrame("Frame")
    parkedBank:Hide()
  end
  if theirs:GetParent() ~= parkedBank then theirs:SetParent(parkedBank) end
  return true
end

function ns.BankIsOpen() return bankView.window ~= nil and bankView.window:IsShown() end

local function BankOpened()
  if ns.OtherBagAddon and ns.OtherBagAddon() then return end
  ParkBank()
  I.bankOpen = true
  if PlaySound and SOUNDKIT and not ns.BankIsOpen() then PlaySound(SOUNDKIT.IG_BACKPACK_OPEN) end
  Show(bankView)
end

local function BankClosed()
  I.bankOpen = false
  I.ForgetBank()
  bankView.hotBag = nil
  for _, row in pairs(bankView.rows) do row.data = nil end
  if ns.BankIsOpen() then
    bankView.window:Hide()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
  end
end

-- The window's X: the visit ends (the game then says the bank has closed, which is BankClosed again).
function ns.CloseBank()
  local visiting = I.bankOpen
  BankClosed()
  if visiting and C_Bank and C_Bank.CloseBankFrame then Try(C_Bank.CloseBankFrame) end
end

ns.On("BANKFRAME_OPENED", BankOpened)
ns.On("BANKFRAME_CLOSED", BankClosed)
local function BankChanged()
  if ns.BankIsOpen() then ns.Later("bank-scan", 0.05, ns.RescanBank) end
end
ns.On("PLAYERBANKSLOTS_CHANGED", BankChanged)
ns.On("BANK_TABS_CHANGED", BankChanged)       -- a slot bought
ns.On("BAG_CONTAINER_UPDATE", BankChanged)    -- a bag put in a slot, or taken out

----------------------------------------------------------------------
-- Keeping up with the game
----------------------------------------------------------------------

-- While the window is closed the bags aren't read in full (it reads them when it opens), except until
-- the first rows exist: those are made ahead of time from how many slots there are.
local settled = false -- a few seconds after login: before that the bags may be half loaded
local function Changed()
  if ns.IsOpen() or #bagsView.rows == 0 then
    ns.Later("scan", 0.05, ns.Rescan)
  else
    ns.stale = true
    -- only the light count is taken: what came in (and when), what has gone
    if settled then ns.Later("track", 0.3, I.Track) end
  end
  BankChanged()
end

ns.On("BAG_UPDATE_DELAYED", Changed)
ns.On("BAG_UPDATE", Changed)
ns.On("ITEM_LOCK_CHANGED", Changed)
-- an item was used, or a cooldown ran out: the rows' swipes and letters follow
local function Cooled()
  if ns.IsOpen() or ns.BankIsOpen() then ns.Run("cooldown", PaintCooldowns) end
end
ns.On("BAG_UPDATE_COOLDOWN", Cooled)
ns.On("SPELL_UPDATE_COOLDOWN", Cooled)
ns.On("SKILL_LINES_CHANGED", function() -- a profession learned or dropped: the groups may change
  I.ForgetProfessions()
  Changed()
end)
ns.On("PLAYER_MONEY", function() ns.Refresh() end)
ns.On("GET_ITEM_INFO_RECEIVED", function()
  if I.Loading() then ns.Later("scan-info", 0.3, ns.Rescan) end
  if I.Loading("bank") then ns.Later("bank-info", 0.3, ns.RescanBank) end
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
  I.ForgetPrices() -- a scan may have brought new prices
  Changed()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
  if ns.poolShort then ns.Refresh() end
  ns.Run("warm", Warm)
end)

-- The window is built at login so its rows exist before any fight; an open window comes back.
ns.On("PLAYER_LOGOUT", function()
  if ns.IsOpen() then I.MarkSeen() end -- an open window has shown what's in it
end)

ns.On("PLAYER_LOGIN", function()
  -- the gear judge's answers changed (gear, level, talents): redraw
  local api = _G.HuntsmanAPI
  if api and type(api.OnChange) == "function" then
    pcall(api.OnChange, function() if ns.Refresh then ns.Run("upgrades", ns.Refresh) end end)
  end
  -- the game ended mid-sort: the item sounds back as they were
  if ns.db and ns.db.sfxWas ~= nil then
    Sfx(ns.db.sfxWas)
    ns.db.sfxWas = nil
  end
  if not C_Timer then return end
  C_Timer.After(5, function()
    settled = true
    I.settled = true
    ns.Run("track", function()
      I.Track()
      if ns.IsOpen() then ns.Refresh() end
    end)
  end)
  C_Timer.After(1, function()
    ns.Run("build", function()
      I.Scan()
      Build(bagsView)
      if UIState() and UIState().open then Show(bagsView) end
      Warm()
      -- the game's bank window is put away now, so it never flashes up before ours
      if not (ns.OtherBagAddon and ns.OtherBagAddon()) then ParkBank() end
    end)
  end)
end)
