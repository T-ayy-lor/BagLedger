-- Bag Ledger's window: the bags as one sheet. Columns: pin, count, icon, name, type, vendor price (each,
-- total), auction price (each, total). Click a heading to sort by it. Under the list: the totals, then the free slots.
-- A row is the game's own bag slot button stretched across the line, so every click on it does what it
-- does in the game's bags (use, equip, sell, drag, split, link).
-- Last in the foot: throwing things away. A button destroys the cheapest junk stack, and a red button
-- takes anything dragged onto it, asking first with the game's own prompt.
-- Opened and closed only by hand: the bag keys, the minimap button, /ledger, its X.

local _, ns = ...
local I, Try = ns.Items, ns.Try

local ROW_H, ROW_GAP = 24, 1
local TOP = 84           -- where the sheet starts, below the search box and the tabs
local TAB_SINK = 4       -- the sheet's frame line is this far inside its art: the tabs reach down onto it
local HEAD_H = 38        -- the column headings: a line for the price groups, then the headings themselves
local HEAD_LINE = 18     -- the headings' own line, at the bottom of that
local FOOT_H = 92        -- the totals row, the free slots row, the throwing-away row
local DEFAULT_H, MIN_H, MAX_H = 640, 360, 1200
local PIN_GAP = 9        -- between the pinned rows and the rest

local window, rows = nil, {}
local rowOf = {}         -- item button -> its row (for the tooltip)
local state = { search = "" }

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
  tab = "common-internaltab",
  tabHover = "common-internaltab-hover",
  tabOn = "common-internaltab-selected",
  divider = "bank-divider-c60",
  barBack = "common-stat-bar-heavy-BG",
  barGreen = "common-stat-bar-green",
  barRed = "common-stat-bar-red",
  barWhite = "common-stat-bar-white",
  star = "auctionhouse-icon-favorite",
  starOff = "auctionhouse-icon-favorite-off",
  sort = "auctionhouse-ui-sortarrow",
  button = "common-button-tertiary-normal-small",
  buttonHover = "common-button-tertiary-hover-small",
  buttonDown = "common-button-tertiary-pressed-small",
  buttonOff = "common-button-tertiary-disabled-small",
  trash = "128-RedButton-Delete",
  trashDown = "128-RedButton-Delete-Pressed",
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

-- An end-capped bar from an atlas, drawn over `region` as three pieces with the art's own coordinates:
-- left end, stretched middle, right end (`cap` = how many of the art's pixels an end takes; `height` =
-- how tall it's drawn, so the ends keep their shape). The game's own slicing isn't used for it: the bar
-- art (common-stat-bar-heavy-BG) is marked in the game's data to REPEAT its middle, and drew side by
-- side and cut off instead of stretched (seen in game 2026-12-01).
local function Capped(owner, layer, region, atlas, cap, height, r, g, b, a)
  local info = AtlasInfo(atlas)
  if not (info and info.file and (info.width or 0) > cap * 2 and (info.height or 0) > 0) then
    local flat = owner:CreateTexture(nil, layer)
    flat:SetAllPoints(region)
    flat:SetColorTexture(r, g, b, a)
    return false
  end
  local l, rt, t, bt = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
  local u = (rt - l) * cap / info.width
  local w = cap * height / info.height
  local left, mid, right = owner:CreateTexture(nil, layer), owner:CreateTexture(nil, layer), owner:CreateTexture(nil, layer)
  left:SetTexture(info.file)
  left:SetTexCoord(l, l + u, t, bt)
  left:SetPoint("TOPLEFT", region, "TOPLEFT")
  left:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT")
  left:SetWidth(w)
  right:SetTexture(info.file)
  right:SetTexCoord(rt - u, rt, t, bt)
  right:SetPoint("TOPRIGHT", region, "TOPRIGHT")
  right:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT")
  right:SetWidth(w)
  mid:SetTexture(info.file)
  mid:SetTexCoord(l + u, rt - u, t, bt)
  mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
  mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
  owner.capped = { left = left, mid = mid, right = right }
  return true
end

-- A box from an atlas, drawn over `region` as nine pieces with the art's own coordinates: the four corners
-- at the art's own size (`cap` of its pixels each way), the edges and the middle stretched between them.
-- So the border keeps its thickness at any size. Capped stretches the whole art to the height it's given,
-- which made the gold plate's border and shadow eat the room above and below the numbers. Drawn by hand
-- for the same reason as Capped: the art is marked to repeat its middle.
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
    { key = "pin", width = 18, pad = 6 },
    { key = "count", label = "#", title = "Count", width = 34, align = "RIGHT", sort = "count", pad = 4,
      tip = "How many you carry, every stack together." },
    { key = "icon", width = 20, pad = 8 },
    { key = "name", label = "Name", title = "Name", width = 210, align = "LEFT", sort = "name", pad = 6,
      tip = "Click an item to use it, as in the game's own bags." },
    { key = "type", label = "Type", title = "Type", width = 156, align = "LEFT", sort = "type", pad = 6,
      tip = "What kind of thing it is. A material names the profession that uses it most (one of yours first, in gold), and how many more use it." },
    -- the two prices each come as a pair under one heading: for one, and for all you carry
    { key = "vendor", label = "Each", title = "Vendor price, each", group = "Vendor price", width = 66, align = "RIGHT",
      sort = "vendor", pad = 0, tip = "What a vendor pays for one." },
    { key = "vendorTotal", label = "Total", title = "Vendor price, total", group = "Vendor price", width = 72, align = "RIGHT",
      sort = "vendorTotal", pad = 0, tip = "What a vendor pays for all you carry." },
  }
  if I.HasAuctions() then
    list[#list + 1] = { key = "auction", label = "Each", title = "Auction price, each", group = "Auction price", width = 72,
      align = "RIGHT", sort = "auction", pad = 0,
      tip = "The lowest auction price Auctionator has seen for one. Items bound to you have none." }
    list[#list + 1] = { key = "auctionTotal", label = "Total", title = "Auction price, total", group = "Auction price", width = 72,
      align = "RIGHT", sort = "auctionTotal", pad = 0,
      tip = "That auction price for all you carry, before the auction house's cut." }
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

local function UIState() return ns.db and ns.db.ui end

local function Sort()
  local s = ns.db and ns.db.sort or {}
  return { key = I.SORTS[s.key] and s.key or I.DEFAULT_SORT, desc = s.desc and true or false }
end

local function SetSort(key)
  if not ns.db then return end
  local s = ns.db.sort
  if (I.SORTS[s.key] and s.key or I.DEFAULT_SORT) == key then
    s.key, s.desc = key, not s.desc
  else
    s.key, s.desc = key, NUMERIC[key] and true or false -- numbers start with the biggest
  end
  ns.Refresh()
end

local function Tab()
  local tab = ns.db and ns.db.tab
  for _, t in ipairs(I.TABS) do
    if t.key == tab then return tab end
  end
  return "all"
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
  local win, btn = window, row.button
  if not (win and btn and btn.SetFrameLevel and win.GetFrameLevel) then return end
  local strata = win.GetFrameStrata and win:GetFrameStrata()
  if strata and btn.GetFrameStrata and btn.SetFrameStrata and btn:GetFrameStrata() ~= strata then pcall(btn.SetFrameStrata, btn, strata) end
  local want = (win:GetFrameLevel() or 1) + BUTTON_ABOVE
  if btn:GetFrameLevel() ~= want then pcall(btn.SetFrameLevel, btn, want) end
end

local function PinRows()
  for _, row in pairs(rows) do PinRow(row) end
end

-- What the running client did with the first row's layers, saved for reading outside the game.
local function NoteLayers(row)
  if not (ns.db and window and row and row.button) then return end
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
local function NewRow(parent)
  if InCombatLockdown and InCombatLockdown() then return nil end
  local cols = Columns()
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(ROW_WIDTH, ROW_H)
  local card = row:CreateTexture(nil, "BACKGROUND")
  card:SetAllPoints()
  Art(card, ART.row, 8, 1, 1, 1, 0.03)
  row.pinGlow = row:CreateTexture(nil, "BORDER")
  row.pinGlow:SetAllPoints()
  Art(row.pinGlow, ART.rowPinned, 8, 1, 0.82, 0, 0.10)
  row.pinGlow:SetAlpha(0.55)

  row.count = Cell(row, cols.count)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", cols.icon.x + 1, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local slot = row:CreateTexture(nil, "OVERLAY")
  slot:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -2, 2)
  slot:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 2, -2)
  Art(slot, ART.slot)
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
  -- over the line from the count column on: the pin star keeps its own corner, so no click meant for
  -- the star can ever reach the item
  btn:ClearAllPoints()
  btn:SetPoint("TOPLEFT", row, "TOPLEFT", cols.pin.x + cols.pin.width + 2, 0)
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
  -- a material: its profession (gold when it's one of yours), and how many more professions use it
  if d.sub then text = text .. (d.profMine and " |cffd9b85c" or " |cff8c8c8c") .. d.sub .. "|r" end
  if d.profs and #d.profs > 1 then text = text .. " |cff8c8c8c+" .. (#d.profs - 1) .. "|r" end
  return text
end

-- Of the two ways to sell, the better one for the lot is bright and the other dim.
local function Better(d)
  if not (d.vendorTotal and d.auctionTotal) then return nil end
  return d.auctionTotal * 0.95 > d.vendorTotal and "auction" or "vendor"
end

local function FillRow(row, d)
  row.data = d
  PinRow(row)
  pcall(row.SetID, row, d.bag)
  pcall(row.button.SetID, row.button, d.slot)
  if row.button.Show then pcall(row.button.Show, row.button) end -- see NewRow: it starts hidden
  if SetItemButtonCount then pcall(SetItemButtonCount, row.button, d.stack or 1) end
  row.pinGlow:SetShown(d.pinned)
  Art(row.star.art, d.pinned and ART.star or ART.starOff, nil, 1, 0.82, 0, d.pinned and 1 or 0.3)
  row.star.art:SetAlpha(d.pinned and 1 or 0.35)
  row.count:SetText(d.count > 1 and d.count or "")
  row.icon:SetTexture(d.icon)
  if row.icon.SetDesaturated then row.icon:SetDesaturated(d.locked and true or false) end
  row.name:SetText(d.name)
  row.name:SetTextColor(QualityColor(d.quality))
  row.type:SetText(TypeText(d))
  local better = Better(d)
  local function Shade(fs, side)
    if better and better ~= side then fs:SetTextColor(0.55, 0.55, 0.55) else fs:SetTextColor(1, 1, 1) end
  end
  row.vendor:SetText(ns.Money(d.vendor, true))
  row.vendorTotal:SetText(ns.Money(d.vendorTotal, true))
  Shade(row.vendor, "vendor")
  Shade(row.vendorTotal, "vendor")
  if row.auction then
    row.auction:SetText(ns.Money(d.auction, true))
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
    tip:AddLine(string.format("Bag Ledger: %d in %d stacks (%s)", d.count, #d.stacks, shown), 0.9, 0.72, 0.36, true)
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
    if row and window and window:IsShown() then ns.Run("tooltip", RowTip, tip, row) end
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
-- Forever's tab art is three pieces of one size: the bronze tab, and a hover outline and a gold "selected"
-- glass that are drawn over it, inside its bronze edge (on their own they are 7 px smaller all round).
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
local TAB_H, TAB_PAD, TAB_GAP = 30, 18, 4 -- the art's own height; from the tab's edge to its word; between tabs
local TAB_SLICE = { 16, 14, 16, 14 }

local function MakeTab(frame, spec, x)
  local tab = CreateFrame("Button", nil, frame)
  tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  tab.label:SetPoint("CENTER", 0, -3) -- the middle of the glass, which starts under the bronze edge
  tab.label:SetText(spec.label)
  local wide = tab.label.GetStringWidth and tab.label:GetStringWidth()
  if type(wide) ~= "number" or wide <= 0 then wide = #spec.label * 6 end
  tab:SetSize(math.floor(wide + 0.5) + TAB_PAD * 2, TAB_H)
  tab:SetPoint("TOPLEFT", x, -(TOP - TAB_H + TAB_SINK)) -- open at the bottom: it stands on the sheet's frame line
  tab.back = tab:CreateTexture(nil, "BACKGROUND")
  tab.back:SetAllPoints()
  Art(tab.back, ART.tab, TAB_SLICE, 0.1, 0.08, 0.06, 0.9)
  tab.glass = tab:CreateTexture(nil, "BORDER")
  tab.glass:SetAllPoints()
  tab.glass:Hide()
  tab.key = spec.key
  tab.Paint = function(self, over)
    local on = Tab() == self.key
    if on then
      Art(self.glass, ART.tabOn, TAB_SLICE, 1, 0.82, 0, 0.25)
    elseif over then
      Art(self.glass, ART.tabHover, TAB_SLICE, 1, 1, 1, 0.1)
    end
    self.glass:SetShown(on or over or false)
    if on then self.label:SetTextColor(1, 1, 1)
    elseif self.empty then self.label:SetTextColor(0.45, 0.45, 0.45)
    else self.label:SetTextColor(1, 0.82, 0) end
  end
  tab:SetScript("OnClick", function(self)
    if ns.db then ns.db.tab = self.key end
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    ns.Refresh()
  end)
  tab:SetScript("OnEnter", function(self) self:Paint(true) end)
  tab:SetScript("OnLeave", function(self) self:Paint(false) end)
  return tab
end

local function MakeHead(strip, col)
  local h = CreateFrame("Button", nil, strip)
  h:SetSize(col.width, HEAD_LINE)
  h:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", col.x, 2)
  h.label = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  h.label:SetJustifyH(col.align)
  h.label:SetText(col.label)
  h.arrow = h:CreateTexture(nil, "OVERLAY")
  h.arrow:SetSize(9, 9)
  if Art(h.arrow, ART.sort, nil, 1, 0.82, 0, 1) then h.arrowInfo = AtlasInfo(ART.sort) end
  if col.align == "RIGHT" then
    h.label:SetPoint("RIGHT", 0, 0)
    h.arrow:SetPoint("RIGHT", h.label, "LEFT", -3, 0)
  else
    h.label:SetPoint("LEFT", 0, 0)
    h.arrow:SetPoint("LEFT", h.label, "RIGHT", 3, 0)
  end
  h.col = col
  h:SetScript("OnClick", function() SetSort(col.sort) end)
  Tip(h, col.title or col.label, col.tip .. " Click to sort by it; click again to turn it round.")
  return h
end

-- "Vendor price" and "Auction price" over their Each and Total columns, a thin line between.
local function MakeGroups(strip, cols)
  local groups, byName = {}, {}
  for _, col in ipairs(cols) do
    if col.group then
      local g = byName[col.group]
      if not g then
        g = { name = col.group, left = col.x }
        byName[col.group] = g
        groups[#groups + 1] = g
      end
      g.right = col.x + col.width
    end
  end
  for _, g in ipairs(groups) do
    local inset = 16 -- the numbers are right-aligned, so the pair's left edge is mostly empty
    g.label = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    g.label:SetPoint("TOP", strip, "TOPLEFT", (g.left + inset + g.right) / 2, -4)
    g.label:SetText(g.name)
    g.label:SetTextColor(1, 0.82, 0)
    g.line = strip:CreateTexture(nil, "ARTWORK")
    g.line:SetPoint("TOPLEFT", strip, "TOPLEFT", g.left + inset, -(HEAD_H - HEAD_LINE - 2))
    g.line:SetSize(g.right - g.left - inset, 1)
    g.line:SetColorTexture(0.75, 0.6, 0.3, 0.45)
  end
  return groups
end

----------------------------------------------------------------------
-- Throwing things away. The game destroys an item only on a click of the player's, and only the one on
-- the cursor: both of these run from a click and go through the cursor.
----------------------------------------------------------------------

local function Held()
  if not GetCursorInfo then return nil end
  local kind, id, link = GetCursorInfo()
  if kind ~= "item" then return nil end
  return id or 0, link
end

local OWN_PROMPT = "BAGLEDGER_DESTROY"

-- The game's own prompt for what's held: a rare or better item makes you type DELETE, a quest item
-- gets its warning. A client without that prompt gets a plain yes or no of ours.
local function Prompt(quality, quest)
  local dialogs = type(StaticPopupDialogs) == "table" and StaticPopupDialogs or nil
  if not (dialogs and StaticPopup_Show) then return nil end
  local good = type(quality) == "number" and quality >= 3
  local want
  if quest then want = good and "DELETE_GOOD_QUEST_ITEM" or "DELETE_QUEST_ITEM" else want = good and "DELETE_GOOD_ITEM" or "DELETE_ITEM" end
  if dialogs[want] then return want end
  if not dialogs[OWN_PROMPT] then
    dialogs[OWN_PROMPT] = {
      text = "Do you want to destroy %s?", button1 = YES or "Yes", button2 = NO or "No",
      OnAccept = function() if DeleteCursorItem then DeleteCursorItem() end end,
      OnCancel = function() if ClearCursor then ClearCursor() end end,
      timeout = 0, whileDead = 1, hideOnEscape = 1, showAlert = 1,
    }
  end
  return OWN_PROMPT
end

-- Asks whether to destroy what's on the cursor. Returns the prompt it put up; nil with no item held.
function ns.AskDestroy()
  local id, link = Held()
  if not id then return nil end
  local name, infoLink, quality, quest = I.DestroyFacts(link or id)
  local which = Prompt(quality, quest)
  if not which then return nil end
  StaticPopup_Show(which, link or infoLink or name or "this item")
  return which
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
    ns.Print("The game didn't destroy " .. pick.name .. ". Drag it onto the red button instead.")
    return nil
  end
  local what = (pick.count > 1 and (pick.count .. " ") or "") .. (pick.link or pick.name)
  ns.Print("Destroyed " .. what .. (pick.value > 0 and (", worth " .. ns.Money(pick.value) .. " to a vendor.") or ", worth nothing to a vendor."))
  if PlaySound and SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
  return pick
end

-- A small button with a word on it, in Forever's dark button art, as wide as its word.
local function TextButton(parent, text)
  local b = CreateFrame("Button", nil, parent)
  b.back = b:CreateTexture(nil, "BACKGROUND")
  b.back:SetAllPoints()
  b.label = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b.label:SetText(text)
  local w = b.label.GetStringWidth and b.label:GetStringWidth()
  if type(w) ~= "number" or w <= 0 then w = #text * 6 end
  b:SetSize(math.floor(w + 0.5) + 28, 22)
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

local function SavePlace(frame)
  local ui = UIState()
  local left, top = frame:GetLeft(), frame:GetTop()
  if ui and left and top then
    ui.pos = { left, top - (UIParent:GetHeight() or 0) }
    ui.height = math.floor((frame:GetHeight() or DEFAULT_H) + 0.5)
  end
end

local function Build()
  if window then return window end
  local cols = Columns()
  local WIDTH = ROW_WIDTH + 52
  local frame = CreateFrame("Frame", "BagLedgerFrame", UIParent, "PortraitFrameTemplate")
  local ui = UIState()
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
    SavePlace(self)
  end)
  if type(frame.CloseButton) == "table" and frame.CloseButton.HookScript then
    frame.CloseButton:HookScript("OnClick", function()
      if UIState() then UIState().open = false end
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
    end)
  end
  if frame.SetTitle then frame:SetTitle("Bag Ledger") end
  if frame.SetPortraitToAsset then pcall(frame.SetPortraitToAsset, frame, ns.ICON) end

  -- The bank's stone behind everything under the title bar
  local function Stone() Tile(frame, ART.stone, 3, 22, WIDTH - 6, (frame:GetHeight() or height) - 25) end
  Stone()
  frame:SetScript("OnSizeChanged", function() ns.Run("stone", Stone) end)
  -- A click raises the window: the rows' slot buttons are put back above it (see PinRow), at once
  -- when its level moves and a few times a second besides.
  local levelAt, since = nil, 0
  frame:SetScript("OnUpdate", function(self, elapsed)
    local level = self:GetFrameLevel()
    since = since + (tonumber(elapsed) or 0)
    if level ~= levelAt or since >= 0.25 then
      local moved = level ~= levelAt
      levelAt, since = level, 0
      PinRows()
      if moved then NoteLayers(rows[1]) end
    end
  end)

  -- Search, and the gold you carry
  local ok, search = pcall(CreateFrame, "EditBox", "BagLedgerSearch", frame, "SearchBoxTemplate")
  if ok and search then
    search:SetSize(190, 20)
    search:SetPoint("TOPLEFT", 70, -SEARCH_TOP)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
      local text = self:GetText() or ""
      if text ~= state.search then
        state.search = text
        ns.Refresh()
      end
    end)
    frame.search = search
  end
  -- Your gold: a plate of its own at the top right, large, every coin down to the copper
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

  frame.tabs = {}
  local tabX = 12
  for i, spec in ipairs(I.TABS) do
    local tab = MakeTab(frame, spec, tabX)
    frame.tabs[i] = tab
    tabX = tabX + tab:GetWidth() + TAB_GAP
  end
  frame.tabsEnd = tabX - TAB_GAP
  frame.tally = SmallText(frame)
  frame.tally:SetPoint("TOPRIGHT", -16, -TALLY_TOP)
  frame.tally:SetJustifyH("RIGHT")
  frame.tally:SetTextColor(0.7, 0.7, 0.7)

  -- The sheet: headings, the list, then the totals and the free slots, inside Forever's inset frame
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
    if col.sort then frame.heads[#frame.heads + 1] = MakeHead(strip, col) end
  end
  frame.groups = MakeGroups(strip, cols)

  local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 6, -(6 + HEAD_H + 2))
  scroll:SetPoint("BOTTOMRIGHT", -28, 6 + FOOT_H)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(ROW_WIDTH, 10)
  scroll:SetScrollChild(content)
  frame.content, frame.scroll = content, scroll
  frame.pinLine = content:CreateTexture(nil, "ARTWORK")
  frame.pinLine:SetSize(ROW_WIDTH - 40, 7)
  Art(frame.pinLine, ART.divider, nil, 0.6, 0.45, 0.2, 0.6)
  frame.empty = content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
  frame.empty:SetPoint("TOP", 0, -24)

  -- Totals, lined up under their columns
  local foot = CreateFrame("Frame", nil, inset)
  foot:SetPoint("BOTTOMLEFT", 6, 6)
  foot:SetSize(ROW_WIDTH, FOOT_H)
  local footLine = foot:CreateTexture(nil, "ARTWORK")
  footLine:SetPoint("TOPLEFT", 14, 1)
  footLine:SetPoint("TOPRIGHT", inset, "BOTTOMRIGHT", -20, 6 + FOOT_H + 1)
  footLine:SetHeight(7)
  Art(footLine, ART.divider, nil, 0.6, 0.45, 0.2, 0.6)
  local totals = CreateFrame("Frame", nil, foot)
  totals:SetPoint("TOPLEFT", 0, -6)
  totals:SetSize(ROW_WIDTH, 24)
  totals.label = Cell(totals, cols.name, "GameFontNormal")
  totals.count = Cell(totals, cols.count)
  totals.vendor = Cell(totals, cols.vendorTotal, "GameFontHighlight")
  totals.vendor:ClearAllPoints()
  totals.vendor:SetPoint("RIGHT", totals, "LEFT", cols.vendorTotal.x + cols.vendorTotal.width, 0)
  totals.vendor:SetWidth(cols.vendor.width + cols.vendorTotal.width)
  if cols.auction then
    totals.auction = Cell(totals, cols.auctionTotal, "GameFontHighlight")
    totals.auction:ClearAllPoints()
    totals.auction:SetPoint("RIGHT", totals, "LEFT", cols.auctionTotal.x + cols.auctionTotal.width, 0)
    totals.auction:SetWidth(cols.auction.width + cols.auctionTotal.width)
  end
  frame.totals = totals

  -- Free slots: a row of its own, and the place to drop an item into the bags
  local slots = CreateFrame("Button", nil, foot)
  slots:SetPoint("BOTTOMLEFT", 0, 32)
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
  slots.icon:SetTexture(ns.ICON)
  slots.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local slotArt = slots:CreateTexture(nil, "OVERLAY")
  slotArt:SetPoint("TOPLEFT", slots.icon, "TOPLEFT", -2, 2)
  slotArt:SetPoint("BOTTOMRIGHT", slots.icon, "BOTTOMRIGHT", 2, -2)
  Art(slotArt, ART.slot)
  slots.count = Cell(slots, cols.count, "GameFontHighlight")
  slots.label = SmallText(slots, "GameFontNormal")
  slots.label:SetPoint("LEFT", cols.name.x, 0)
  slots.label:SetText("Free slots")
  slots.barBack = slots:CreateTexture(nil, "ARTWORK") -- draws nothing itself: where the bar's back goes
  slots.barBack:SetSize(150, 16)
  slots.barBack:SetPoint("LEFT", cols.name.x + 82, 0)
  Capped(slots, "ARTWORK", slots.barBack, ART.barBack, 12, 16, 0, 0, 0, 0.6)
  slots.bar = slots:CreateTexture(nil, "OVERLAY")
  slots.bar:SetHeight(8)
  slots.bar:SetPoint("LEFT", slots.barBack, "LEFT", 5, 0)
  slots.text = SmallText(slots, "GameFontHighlightSmall")
  slots.text:SetPoint("LEFT", slots.barBack, "RIGHT", 8, 0)
  slots.text:SetPoint("RIGHT", -8, 0)
  slots.text:SetJustifyH("LEFT")
  local function Drop()
    local held = GetCursorInfo and GetCursorInfo()
    if held ~= "item" then return end
    local bag, slot = I.FreeSlot()
    if bag and C_Container and C_Container.PickupContainerItem then
      Try(C_Container.PickupContainerItem, bag, slot)
    elseif UIErrorsFrame and ERR_INV_FULL then
      UIErrorsFrame:AddMessage(ERR_INV_FULL, 1, 0.1, 0.1)
    end
  end
  slots:SetScript("OnClick", Drop)
  slots:SetScript("OnReceiveDrag", Drop)
  slots:SetScript("OnEnter", function(self)
    local s = I.Slots()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Free slots", 1, 0.82, 0)
    GameTooltip:AddDoubleLine("Bags", string.format("%d of %d free", s.free, s.total), 1, 1, 1, 1, 1, 1)
    for _, g in ipairs(s.groups) do
      GameTooltip:AddDoubleLine(g.label, string.format("%d of %d free", g.free, g.total), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("Drop an item here to put it in a free slot.", 0.4, 0.8, 1, true)
    GameTooltip:Show()
  end)
  slots:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame.slots = slots

  -- Throwing things away: the cheapest junk in one click, and a red button to drop anything else on
  local acts = CreateFrame("Frame", nil, foot)
  acts:SetPoint("BOTTOMLEFT", 0, 2)
  acts:SetSize(ROW_WIDTH, 26)
  local junk = TextButton(acts, "Delete cheapest junk")
  junk:SetPoint("LEFT", 8, 0)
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

  local trash = CreateFrame("Button", nil, acts)
  trash:SetSize(26, 26)
  trash:SetPoint("RIGHT", -8, 0)
  if trash.RegisterForClicks then trash:RegisterForClicks("LeftButtonUp") end
  trash.art = trash:CreateTexture(nil, "ARTWORK")
  trash.art:SetAllPoints()
  local function TrashArt(down)
    if not Art(trash.art, down and ART.trashDown or ART.trash) then trash.art:SetTexture([[Interface\Buttons\UI-GroupLoot-Pass-Up]]) end
  end
  TrashArt(false)
  local trashGlow = trash:CreateTexture(nil, "HIGHLIGHT")
  trashGlow:SetPoint("TOPLEFT", 3, -3)
  trashGlow:SetPoint("BOTTOMRIGHT", -3, 3)
  trashGlow:SetColorTexture(1, 0.85, 0.5, 0.18)
  trash:SetScript("OnMouseDown", function() TrashArt(true) end)
  trash:SetScript("OnMouseUp", function() TrashArt(false) end)
  local function Destroy()
    ns.Run("destroy", function()
      if not ns.AskDestroy() and not Held() then ns.Print("Drag an item onto the red button to destroy it.") end
    end)
  end
  trash:SetScript("OnClick", Destroy)
  trash:SetScript("OnReceiveDrag", Destroy)
  Tip(trash, "Destroy", "Drag an item here, or click with one in hand, to destroy it. The game asks first.")
  frame.trash = trash
  local trashLabel = SmallText(acts, "GameFontDisableSmall")
  trashLabel:SetPoint("RIGHT", trash, "LEFT", -6, 0)
  trashLabel:SetText("Drop here to destroy")

  -- which junk goes next, between the two
  frame.junkNext = SmallText(acts, "GameFontHighlightSmall")
  frame.junkNext:SetPoint("LEFT", junk, "RIGHT", 10, 0)
  frame.junkNext:SetPoint("RIGHT", trashLabel, "LEFT", -12, 0)
  frame.junkNext:SetJustifyH("LEFT")
  if frame.junkNext.SetWordWrap then frame.junkNext:SetWordWrap(false) end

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
      SavePlace(frame)
    end)
    Tip(grip, "Height", "Drag to make the list taller or shorter.")
  end

  frame:Hide()
  window = frame
  HookTooltip()
  return frame
end

----------------------------------------------------------------------
-- Filling it in
----------------------------------------------------------------------

local function PaintSlots(frame)
  local s = I.Slots()
  local slots = frame.slots
  local used = s.total - s.free
  local share = s.total > 0 and used / s.total or 0
  local width = math.max(1, math.floor((150 - 10) * share + 0.5))
  slots.bar:SetWidth(width)
  slots.bar:SetShown(used > 0)
  slots.bar:SetVertexColor(1, 1, 1)
  if s.total > 0 and (s.free <= 2 or s.free / s.total <= 0.08) then
    Art(slots.bar, ART.barRed, nil, 0.85, 0.15, 0.1, 1)
    slots.count:SetTextColor(1, 0.25, 0.2)
  elseif s.total > 0 and s.free / s.total <= 0.25 then
    Art(slots.bar, ART.barWhite, nil, 1, 0.8, 0.2, 1)
    slots.bar:SetVertexColor(1, 0.8, 0.2)
    slots.count:SetTextColor(1, 0.82, 0.2)
  else
    Art(slots.bar, ART.barGreen, nil, 0.3, 0.8, 0.2, 1)
    slots.count:SetTextColor(0.5, 1, 0.4)
  end
  slots.count:SetText(s.free)
  local text = string.format("%d of %d free", s.free, s.total)
  for _, g in ipairs(s.groups) do
    text = text .. string.format("  |cff8c8c8c·  %s %d of %d|r", g.label, g.free, g.total)
  end
  slots.text:SetText(text)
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
end

function ns.Refresh()
  if not (window and window:IsShown()) then return end
  local frame = window
  local sort = Sort()
  local tab = Tab()
  local list, totals = I.Rows({ tab = tab, search = state.search, sort = sort })

  local counts = I.TabCounts()
  for _, t in ipairs(frame.tabs) do
    t.empty = (counts[t.key] or 0) == 0
    t:Paint(false)
  end
  for _, h in ipairs(frame.heads) do
    local on = h.col.sort == sort.key
    h.label:SetTextColor(on and 1 or 0.85, on and 1 or 0.7, on and 1 or 0.35)
    h.arrow:SetShown(on)
    if on and h.arrowInfo then
      local a = h.arrowInfo -- the art points down: biggest first
      h.arrow:SetTexCoord(a.leftTexCoord, a.rightTexCoord, sort.desc and a.topTexCoord or a.bottomTexCoord, sort.desc and a.bottomTexCoord or a.topTexCoord)
    end
  end
  frame.gold:SetText(ns.Purse(GetMoney and GetMoney() or 0, true))
  do -- the plate is as wide as what's on it: the word, the amount, and room at both ends
    local amount = frame.gold.GetStringWidth and frame.gold:GetStringWidth()
    local word = frame.purseLabel.GetStringWidth and frame.purseLabel:GetStringWidth()
    if type(amount) == "number" and amount > 0 and type(word) == "number" then
      local ends = PURSE_EDGE.left + PURSE_PAD + 2 + PURSE_PAD + PURSE_EDGE.right
      local full = ends + word + PURSE_GAP + amount
      -- beside the tabs since it begins level with the search box: in a narrow window (no auction columns)
      -- with a long amount, the word "Gold" goes rather than the plate covering the last tab
      local room = frame:GetWidth() - 12 - (frame.tabsEnd or 0) - PURSE_CLEAR
      local worded = full <= room
      if worded then frame.purseLabel:Show() else frame.purseLabel:Hide() end
      frame.purse:SetWidth(math.max(worded and 120 or 0, math.min(400, math.floor((worded and full or ends + amount) + 0.5))))
    end
  end
  local filtered = tab ~= "all" or state.search ~= ""
  frame.tally:SetText(filtered and string.format("%d of %d items", totals.items, totals.all) or string.format("%d items", totals.all))

  local y, short, pinEnd = 0, 0, nil
  local shownRows = 0
  for i, d in ipairs(list) do
    local row = rows[i]
    if not row then
      row = NewRow(frame.content)
      rows[i] = row
    end
    if not row then
      short = #list - i + 1 -- in combat: the rest are listed when it ends
      break
    end
    if pinEnd == nil and i > 1 and not d.pinned and list[i - 1].pinned then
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
  ns.poolShort = short > 0
  if pinEnd then
    frame.pinLine:ClearAllPoints()
    frame.pinLine:SetPoint("TOP", frame.content, "TOP", 0, pinEnd - 1)
    frame.pinLine:Show()
  else
    frame.pinLine:Hide()
  end
  if #list == 0 then
    frame.empty:SetText(totals.all == 0 and "Your bags are empty." or "Nothing here matches.")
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
  frame.content:SetHeight(-y + 4)

  local t = frame.totals
  t.label:SetText(filtered and "Total shown" or "Total")
  t.count:SetText(totals.count)
  t.vendor:SetText(ns.Money(totals.vendor, true))
  if t.auction then t.auction:SetText(totals.auction > 0 and ns.Money(totals.auction, true) or "") end
  PaintSlots(frame)
  PaintJunk(frame)
end

-- The bags changed: read them again, and redraw if the window is up.
local Warm

function ns.Rescan()
  ns.stale = nil
  I.Scan()
  ns.Refresh()
  if window and #rows == 0 then ns.Run("warm", Warm) end
end

-- Rows are made ahead of time, a few a frame and never in a fight, so a first open mid-fight has them.
function Warm()
  if not window or (InCombatLockdown and InCombatLockdown()) then return end
  local want = 0
  local s = I.Slots()
  want = s.total
  for _, g in ipairs(s.groups) do want = want + g.total end
  want = math.min(want, 200)
  local made = 0
  for i = 1, want do
    if not rows[i] then
      local row = NewRow(window.content)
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

local function Show()
  local frame = Build()
  frame:ClearAllPoints()
  local ui = UIState()
  local pos = ui and ui.pos
  if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", pos[1], pos[2])
  else
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -80, 0)
  end
  frame:Show()
  ns.Rescan()
end

function ns.IsOpen() return window ~= nil and window:IsShown() end

function ns.Open()
  if ns.IsOpen() then return end
  if UIState() then UIState().open = true end
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_OPEN) end
  Show()
end

function ns.Close()
  if not ns.IsOpen() then return end
  window:Hide()
  if UIState() then UIState().open = false end
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE) end
end

function ns.Toggle()
  if ns.IsOpen() then ns.Close() else ns.Open() end
end

----------------------------------------------------------------------
-- Keeping up with the game
----------------------------------------------------------------------

-- While the window is closed the bags aren't read (it reads them when it opens), except until the
-- first rows exist: those are made ahead of time from how many slots there are.
local function Changed()
  if ns.IsOpen() or #rows == 0 then
    ns.Later("scan", 0.05, ns.Rescan)
  else
    ns.stale = true
  end
end

ns.On("BAG_UPDATE_DELAYED", Changed)
ns.On("BAG_UPDATE", Changed)
ns.On("ITEM_LOCK_CHANGED", Changed)
ns.On("SKILL_LINES_CHANGED", function() -- a profession learned or dropped: the groups may change
  I.ForgetProfessions()
  Changed()
end)
ns.On("PLAYER_MONEY", function() ns.Refresh() end)
ns.On("GET_ITEM_INFO_RECEIVED", function()
  if I.Loading() then ns.Later("scan-info", 0.3, ns.Rescan) end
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
ns.On("PLAYER_LOGIN", function()
  if not C_Timer then return end
  C_Timer.After(1, function()
    ns.Run("build", function()
      I.Scan()
      Build()
      if UIState() and UIState().open then Show() end
      Warm()
    end)
  end)
end)
