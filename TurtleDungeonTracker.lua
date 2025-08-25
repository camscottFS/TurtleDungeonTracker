-- Turtle Dungeon Tracker (Vanilla/Turtle WoW friendly) with mini-counter + Lua 5.0-safe string ops

local Addon = CreateFrame("Frame", "TurtleDungeonTrackerFrame")
Addon:RegisterEvent("PLAYER_ENTERING_WORLD")
Addon:RegisterEvent("PLAYER_LEAVING_WORLD")
Addon:RegisterEvent("ZONE_CHANGED_NEW_AREA")
Addon:RegisterEvent("ZONE_CHANGED")
Addon:RegisterEvent("MINIMAP_ZONE_CHANGED")
Addon:RegisterEvent("CHAT_MSG_COMBAT_HOSTILE_DEATH")
Addon:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")

-- ---------- State ----------
local tracking     = false
local dungeonName  = nil
local mobKills     = 0
local xpGained     = 0
local lastInstance = nil
local userWantsShown = true
local debugMode = false

-- ---------- Dungeon list fallback ----------
local DUNGEONS = {
  ["The Deadmines"]=1, ["Wailing Caverns"]=1, ["Shadowfang Keep"]=1,
  ["Blackfathom Deeps"]=1, ["The Stockade"]=1, ["Stormwind Stockade"]=1,
  ["Gnomeregan"]=1, ["Razorfen Kraul"]=1, ["Razorfen Downs"]=1,
  ["Scarlet Monastery"]=1, ["Uldaman"]=1, ["Zul'Farrak"]=1,
  ["Maraudon"]=1, ["The Temple of Atal'Hakkar"]=1, ["Sunken Temple"]=1,
  ["Blackrock Depths"]=1, ["Lower Blackrock Spire"]=1, ["Upper Blackrock Spire"]=1,
  ["Dire Maul"]=1, ["Dire Maul East"]=1, ["Dire Maul West"]=1, ["Dire Maul North"]=1,
  ["Scholomance"]=1, ["Stratholme"]=1,
}

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(msg) end

local function IsDungeonByZoneName()
  local z = GetRealZoneText() or GetZoneText()
  if debugMode then Print("|cff8888ffTDT debug|r zone="..tostring(z)) end
  return z and DUNGEONS[z] or false
end

local function IsInDungeon()
  if IsInInstance then
    local inInstance, instanceType = IsInInstance()
    if debugMode then
      Print(string.format("|cff8888ffTDT debug|r IsInInstance=%s type=%s", tostring(inInstance), tostring(instanceType)))
    end
    return inInstance and instanceType == "party"
  end
  return IsDungeonByZoneName()
end

local function CurrentInstanceName()
  if GetInstanceInfo then
    local name = GetInstanceInfo()
    if name and name ~= "" then return name end
  end
  return GetRealZoneText() or GetZoneText() or "Unknown Dungeon"
end

-- ========== Mini Counter UI ==========
local ui = CreateFrame("Frame", "TDT_Display", UIParent)
ui:SetWidth(160); ui:SetHeight(64)
ui:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
ui:SetFrameStrata("DIALOG")
ui:EnableMouse(true)
ui:SetMovable(true)
ui:RegisterForDrag("LeftButton")
ui:SetScript("OnDragStart", function() this:StartMoving() end)      -- Lua 5.0: use global `this`
ui:SetScript("OnDragStop",  function() this:StopMovingOrSizing() end)

ui:SetBackdrop({
  bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 12,
  insets = { left = 3, right = 3, top = 3, bottom = 3 }
})
ui:SetBackdropColor(0, 0, 0, 0.65)

local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", ui, "TOPLEFT", 8, -6)
title:SetText("Turtle Dungeon Tracker")

local line1 = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
line1:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

local line2 = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
line2:SetPoint("TOPLEFT", line1, "BOTTOMLEFT", 0, -2)

local function UpdateDisplay()
  if not tracking or not userWantsShown then ui:Hide(); return end
  ui:Show()
  line1:SetText(string.format("|cffffff00%s|r", dungeonName or ""))
  line2:SetText(string.format("Kills: |cffffffff%d|r   XP: |cffffffff%d|r", mobKills, xpGained))
end

-- ---------- Start/Stop ----------
local function StartTracking(name)
  tracking = true
  dungeonName = name
  mobKills = 0
  xpGained = 0
  lastInstance = name
  Print(string.format("|cff00ff00TDT: Welcome to %s, tracking XP and kills.|r", dungeonName or "the dungeon"))
  UpdateDisplay()
end

local function StopTracking()
  if tracking then
    local name = dungeonName or lastInstance or "the dungeon"
    Print(string.format("|cffffcc00TDT: Hope you had fun in %s, you killed %d enemies and gained %d XP.|r", name, mobKills, xpGained))
  end
  tracking = false
  dungeonName = nil
  mobKills = 0
  xpGained = 0
  UpdateDisplay()
end

local function RefreshInstanceState(onLogin)
  local inDungeon = IsInDungeon()
  if inDungeon then
    local name = CurrentInstanceName()
    if not tracking or (name and name ~= dungeonName) then
      StartTracking(name)
    elseif onLogin and tracking then
      Print(string.format("|cff00ff00Resumed tracking in %s.|r", dungeonName or "the dungeon"))
      UpdateDisplay()
    end
  else
    if tracking then StopTracking() end
  end
end

-- ---------- Events (Lua 5.0 globals: event, arg1...) ----------
Addon:SetScript("OnEvent", function()
  if event == "PLAYER_ENTERING_WORLD" then
    RefreshInstanceState(true)

  elseif event == "PLAYER_LEAVING_WORLD" then
    if tracking then StopTracking() end

  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "MINIMAP_ZONE_CHANGED" then
    RefreshInstanceState(false)

  elseif event == "CHAT_MSG_COMBAT_HOSTILE_DEATH" then
    if tracking then
      local msg = arg1
      if msg then
        -- Very tolerant: count any hostile death line
        local d1 = string.find(msg, "dies", 1, true)
        local d2 = string.find(msg, "is slain", 1, true)
        local d3 = string.find(msg, "slain", 1, true)
        -- (even if none match, still increment; these messages are only for nearby hostile deaths)
        mobKills = mobKills + 1
        UpdateDisplay()
      end
    end

  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
    if tracking then
      local msg = arg1
      if msg then
        local clean = string.gsub(msg, ",", "")
        -- Try to capture "<number> XP" first
        local _, _, num = string.find(clean, "(%d+)%s+[Xx][Pp]")
        if not num then
          _, _, num = string.find(clean, "(%d+)%s+experience")
        end
        xpGained = xpGained + (tonumber(num or "0") or 0)
        UpdateDisplay()
      end
    end
  end
end)

-- ---------- Slash commands ----------
SLASH_TDT1 = "/tdt"
SlashCmdList["TDT"] = function(cmd)
  cmd = string.lower(cmd or "")
  if cmd == "reset" then
    if tracking then mobKills = 0; xpGained = 0; UpdateDisplay(); Print("|cff00ff00TDT: counters reset.|r") end
  elseif cmd == "hide" then
    userWantsShown = false; UpdateDisplay(); Print("|cffffcc00TDT: mini-counter hidden. Use /tdt show to restore.|r")
  elseif cmd == "show" then
    userWantsShown = true; UpdateDisplay(); Print("|cff00ff00TDT: mini-counter shown.|r")
  elseif cmd == "debug" then
    debugMode = not debugMode
    Print("|cffffff00TDT: debug "..(debugMode and "ON" or "OFF").."|r")
    RefreshInstanceState(false)
  else
    Print("|cffffff00TDT commands:|r /tdt reset  /tdt hide  /tdt show  /tdt debug")
  end
end
