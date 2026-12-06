-- Bag Ledger: the ways in. The bag keys and the bag buttons open it in place of the game's bags,
-- unless another bag addon is running (then that one keeps the keys). Also the minimap button
-- and /ledger. Nothing else opens or closes the bags' window: no vendor, bank, mailbox or Escape. (The
-- bank has a window of its own, up while the bank is open: UI.lua.)

local ADDON, ns = ...
local Try = ns.Try

-- Bag addons that take the bag keys themselves. Two can't share them.
local OTHERS = { "EllesmereUIBags", "Baganator", "Bagnon", "AdiBags", "ArkInventory", "BetterBags", "Sorted", "Combuctor",
  "Inventorian", "LiteBag", "OneBag3", "Bagnonium", "BagSync" }

function ns.OtherBagAddon()
  local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if type(loaded) ~= "function" then return nil end
  for _, name in ipairs(OTHERS) do
    if name ~= "BagSync" and Try(loaded, name) then return name end
  end
  return nil
end

----------------------------------------------------------------------
-- The bag keys
----------------------------------------------------------------------

local KEYRING = (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or KEYRING_CONTAINER or -1

-- The game's bag windows stay closed to the eye: parked under a hidden frame (the game goes on opening
-- and closing them there). The keyring has no place in the sheet, so its window is let back out.
local parked
local function IsKeyring(f)
  if f.MatchesBagID then
    local yes = Try(f.MatchesBagID, f, KEYRING)
    if yes ~= nil then return yes and true or false end
  end
  return f.GetID ~= nil and f:GetID() == KEYRING
end

local function Park()
  if not parked then
    parked = CreateFrame("Frame")
    parked:Hide()
    parked:SetAllPoints(UIParent)
  end
  local home = ContainerFrameContainer or UIParent
  for i = 1, 13 do
    local f = _G["ContainerFrame" .. i]
    if f and f.SetParent then
      if f.IsShown and f:IsShown() and IsKeyring(f) then
        if f:GetParent() ~= home then f:SetParent(home) end
      elseif f:GetParent() ~= parked then
        f:SetParent(parked)
      end
    end
  end
  local combined = ContainerFrameCombinedBags
  if combined and combined.SetParent and combined:GetParent() ~= parked then combined:SetParent(parked) end
end

-- One key press can reach two of the game's bag functions in the same frame: toggle once.
local lastToggle
local function KeyToggle()
  local now = GetTime and GetTime() or 0
  if lastToggle == now then return end
  lastToggle = now
  ns.Toggle()
end

function ns.TakeBagKeys()
  if ns.keysTaken or type(hooksecurefunc) ~= "function" then return false end
  if ns.OtherBagAddon() then return false end
  ns.keysTaken = true
  local function Hook(name, fn)
    if type(_G[name]) == "function" then hooksecurefunc(name, function(...) ns.Run(name, fn, ...) end) end
  end
  Hook("ToggleAllBags", function()
    Park()
    KeyToggle()
  end)
  Hook("ToggleBackpack", function()
    Park()
    KeyToggle()
  end)
  Hook("ToggleBag", function(id)
    Park()
    if id ~= KEYRING then KeyToggle() end
  end)
  -- Vendors, the bank and the mailbox open the game's bags: they stay parked, and the sheet stays as it is.
  Hook("OpenAllBags", Park)
  Hook("OpenBackpack", Park)
  Hook("OpenBag", Park)
  Park()
  return true
end

----------------------------------------------------------------------
-- Minimap button and /ledger
----------------------------------------------------------------------

local function ButtonTip(tip)
  tip:AddLine("Bag Ledger")
  if ns.stale then ns.Run("scan", ns.Rescan) end
  local s = ns.Items.Slots()
  if s.total > 0 then tip:AddLine(string.format("%d of %d bag slots free", s.free, s.total), 1, 1, 1) end
  tip:AddLine("Click: open or close your bags", 0.4, 0.8, 1)
  local other = ns.OtherBagAddon()
  if other then
    tip:AddLine(other .. " has the bag keys and the bank. Turn it off in the AddOns list for the bag keys to open Bag Ledger, and for the bank to open as a ledger too.", 0.7, 0.7, 0.7, true)
  end
end

local function MinimapButton()
  local broker = LibStub and LibStub("LibDataBroker-1.1", true)
  local dbIcon = LibStub and LibStub("LibDBIcon-1.0", true)
  if broker and dbIcon then
    local done = pcall(function()
      local object = broker:NewDataObject("BagLedger", {
        type = "launcher", text = "Bag Ledger", icon = ns.ICON,
        OnClick = function() ns.Run("button", ns.Toggle) end,
        OnTooltipShow = function(tip) ns.Run("button tooltip", ButtonTip, tip) end,
      })
      ns.db.ui.minimap = type(ns.db.ui.minimap) == "table" and ns.db.ui.minimap or {}
      ns.db.ui.minimap.hide = false
      dbIcon:Register("BagLedger", object, ns.db.ui.minimap)
    end)
    if done then return end
  end
  if not Minimap then return end
  local btn = CreateFrame("Button", "BagLedgerMinimapButton", Minimap)
  btn:SetSize(31, 31)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:RegisterForClicks("LeftButtonUp")
  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER")
  icon:SetTexture(ns.ICON)
  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture([[Interface\Minimap\MiniMap-TrackingBorder]])
  btn:SetHighlightTexture([[Interface\Minimap\UI-Minimap-ZoomButton-Highlight]])
  btn:SetPoint("TOPLEFT", Minimap, "TOPLEFT", -6, -84)
  btn:SetScript("OnClick", function() ns.Run("button", ns.Toggle) end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    ButtonTip(GameTooltip)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

ns.On("PLAYER_LOGIN", function()
  ns.Run("minimap", MinimapButton)
  ns.Run("keys", ns.TakeBagKeys)
  SLASH_BAGLEDGER1, SLASH_BAGLEDGER2 = "/ledger", "/bagledger"
  if SlashCmdList then SlashCmdList.BAGLEDGER = function() ns.Run("slash", ns.Toggle) end end
end)
