local ADDON = ...
local marks = {} -- "!" and glow for each nameplate frame; the game reuses these frames
local active = {} -- which marks each unit is using right now

-- The game draws the outlines and sparkles; addons can only switch its settings on.
-- min: leave the player's setting alone if it is already this high.
-- once: switch it on one time only, so a player who turns it off keeps it off.
-- exact: must hold this value, higher ones included.
-- Quest objects get either an outline or a sparkle, never both. In Forever the
-- outline does not show on them, so Outline must be 0 for the sparkle to appear.
local SPARKLE = "outlineModeShowLootEffectWhenDisabled"
local SETTINGS = {
  graphicsOutlineMode     = { min = 1, value = "1" }, -- outline rendering
  Outline                 = { exact = true, value = "0" }, -- object outline; blocks the sparkle when on
  [SPARKLE]               = { min = 1, value = "1" }, -- sparkle on quest objects
  findYourselfModeOutline = { min = 1, value = "1" }, -- outline your own character
  nameplateShowEnemies    = { min = 1, value = "1", once = true }, -- needed to mark quest mobs
  nameplateShowAll        = { min = 1, value = "1", once = true }, -- show nameplates outside combat too
}
local settingsPending = false -- true, or the name of the one setting to apply after combat

local function say(msg) print("|cffffd100Quest Highlight:|r " .. msg) end

local function applySettings(only)
  if not QuestHighlightDB.enabled then return end
  if InCombatLockdown() then
    if settingsPending ~= true then settingsPending = only or true end
    return
  end
  settingsPending = false
  local db = QuestHighlightDB
  for name, want in pairs(SETTINGS) do
    local current = C_CVar.GetCVar(name)
    -- a saved old value means an earlier version already switched it on
    local done = want.once and (db.applied[name] or db.old[name] ~= nil)
    if current ~= nil and (not only or only == name) then
      local wrong
      if want.exact then wrong = current ~= want.value else wrong = (tonumber(current) or 0) < want.min end
      if not done and wrong then
        if db.old[name] == nil then db.old[name] = current end
        C_CVar.SetCVar(name, want.value)
      end
      if want.once then db.applied[name] = true end
    end
  end
end

local function restoreSettings()
  settingsPending = false
  for name, value in pairs(QuestHighlightDB.old) do
    -- only undo our own change, not one the player made since
    if SETTINGS[name] and C_CVar.GetCVar(name) == SETTINGS[name].value then
      C_CVar.SetCVar(name, value)
    end
  end
  QuestHighlightDB.old = {}
  QuestHighlightDB.applied = {} -- turning the addon back on sets everything up again
end

local function secret(v) return issecretvalue and issecretvalue(v) end

local function isQuestUnit(unit)
  if UnitIsPlayer(unit) then return false end
  if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
    local related = C_QuestLog.UnitIsRelatedToActiveQuest(unit)
    if not secret(related) then return related end
  end
  local data = C_TooltipInfo and C_TooltipInfo.GetUnit(unit)
  if not data or not data.lines then return false end
  for _, line in ipairs(data.lines) do
    if not secret(line.type) and line.type == Enum.TooltipDataLineType.QuestObjective
       and not secret(line.completed) and not line.completed then
      return true
    end
  end
  return false
end

-- Soft yellow glow: thin rings around the health bar, fading outwards.
local GLOW_ALPHA = { 0.9, 0.6, 0.35, 0.15 }

local function createGlow(bar)
  local glow = CreateFrame("Frame", nil, bar)
  glow:SetUsingParentLevel(true) -- stay behind the mob's name
  glow:SetAllPoints(bar)
  for i, alpha in ipairs(GLOW_ALPHA) do
    local function edge(p1, x1, y1, p2, x2, y2)
      local t = glow:CreateTexture(nil, "BACKGROUND", nil, 7)
      t:SetColorTexture(1, 0.82, 0, alpha)
      t:SetPoint(p1, glow, p1, x1, y1)
      t:SetPoint(p2, glow, p2, x2, y2)
      return t
    end
    edge("TOPLEFT", -i, i, "TOPRIGHT", i, i):SetHeight(1)
    edge("BOTTOMLEFT", -i, -i, "BOTTOMRIGHT", i, -i):SetHeight(1)
    edge("TOPLEFT", -i, i - 1, "BOTTOMLEFT", -i, 1 - i):SetWidth(1)
    edge("TOPRIGHT", i, i - 1, "BOTTOMRIGHT", i, 1 - i):SetWidth(1)
  end
  return glow
end

-- Attach to UnitFrame, never to the nameplate itself: Forever raises errors for that.
local function createMark(frame)
  local mark = {}
  mark.icon = frame:CreateTexture(nil, "OVERLAY")
  mark.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
  mark.icon:SetSize(28, 28)
  mark.icon:SetPoint("BOTTOM", frame, "TOP", 0, 2)
  local bar = frame.HealthBarsContainer and frame.HealthBarsContainer.healthBar
  if bar then mark.glow = createGlow(bar) end
  return mark
end

local function showMark(mark, show)
  mark.icon:SetShown(show)
  if mark.glow then mark.glow:SetShown(show) end
end

local function clear(unit)
  if active[unit] then showMark(active[unit], false) end
  active[unit] = nil
end

local function update(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  local frame = plate and plate.UnitFrame
  if not frame then return clear(unit) end
  local show = false
  if QuestHighlightDB.enabled and (QuestHighlightDB.dungeons ~= false or not IsInInstance()) then
    -- the game may hide unit details inside instances; skip rather than error
    local ok, result = pcall(isQuestUnit, unit)
    show = ok and not secret(result) and result
  end
  if not show then return clear(unit) end
  if not marks[frame] then marks[frame] = createMark(frame) end
  if active[unit] ~= marks[frame] then clear(unit) end
  active[unit] = marks[frame]
  showMark(marks[frame], true)
end

local function updateAll()
  for i = 1, 40 do update("nameplate" .. i) end
end

-- quest log events arrive in bursts; refresh once per burst
local refreshQueued = false
local function queueUpdateAll()
  if refreshQueued then return end
  refreshQueued = true
  C_Timer.After(0.2, function() refreshQueued = false updateAll() end)
end

local CHANGELOG = [[
Version 1.0.3
- Fixed: quest objects on the ground or on racks now sparkle (when the game marks them)
- Changed: no longer uses the object outline setting, which was blocking the sparkle

Version 1.0.2
- New: quest mobs get a yellow glow around their health bar, along with the "!"
- Fixed: nameplates you hide now stay hidden after you log out or /reload
- Fixed: the "!" is attached in a way that avoids nameplate errors in Forever

Version 1.0.1
- Changed: turns on "always show nameplates", so you will see more of them (/qh undoes it)
- Fixed: "!" markers now update as soon as you accept, finish or drop a quest
- Also switches on the older object outline setting, if the game still has it
- Fixed: quest mobs can be marked before you are in combat with them
- Fixed: no longer turns nameplates back on after every fight if you hid them
- Fixed: no longer lowers your outline quality from High

Older versions are listed in CHANGELOG.md in the addon folder.]]

local function buildPanel()
  local panel = CreateFrame("Frame")
  local function text(font, y, value)
    local t = panel:CreateFontString(nil, "ARTWORK", font)
    t:SetPoint("TOPLEFT", 16, y)
    t:SetWidth(560)
    t:SetJustifyH("LEFT")
    t:SetText(value)
  end
  local version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
  text("GameFontNormalLarge", -16, "Quest Highlight v" .. version)

  local boxes = {}
  local function box(y, label, get, command)
    local b = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    b:SetPoint("TOPLEFT", 14, y)
    local t = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    t:SetPoint("LEFT", b, "RIGHT", 4, 0)
    t:SetText(label)
    b:SetScript("OnClick", function()
      SlashCmdList.QUESTHIGHLIGHT(command)
      b:SetChecked(get())
    end)
    boxes[b] = get
  end
  box(-46, "Enable Quest Highlight", function() return QuestHighlightDB.enabled end, "")
  box(-76, "Mark quest mobs in dungeons and raids",
    function() return QuestHighlightDB.dungeons ~= false end, "dungeon")

  text("GameFontNormal", -120, "What's new")
  text("GameFontHighlight", -142, CHANGELOG)

  panel:SetScript("OnShow", function()
    for b, get in pairs(boxes) do b:SetChecked(get()) end
  end)
  local category = Settings.RegisterCanvasLayoutCategory(panel, "Quest Highlight")
  Settings.RegisterAddOnCategory(category)
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
  "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_LOG_UPDATE", "CVAR_UPDATE" }) do
  f:RegisterEvent(e)
end

f:SetScript("OnEvent", function(_, event, arg, isReload)
  if event == "ADDON_LOADED" then
    if arg ~= ADDON then return end
    QuestHighlightDB = QuestHighlightDB or { enabled = true, old = {} }
    QuestHighlightDB.applied = QuestHighlightDB.applied or {}
    buildPanel()
  elseif not QuestHighlightDB then
    return
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    update(arg)
    -- unit details can arrive slightly after the nameplate does
    C_Timer.After(0.3, function() update(arg) end)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    clear(arg)
  elseif event == "CVAR_UPDATE" then
    -- choosing a graphics preset switches the sparkle off again
    local name = type(arg) == "string" and arg:lower()
    if name == "graphicsquality" or name == "raidgraphicsquality" or name == SPARKLE:lower() then
      C_Timer.After(1, function() applySettings(SPARKLE) end)
    end
  elseif event == "QUEST_LOG_UPDATE" then
    queueUpdateAll()
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- only at login or /reload, so changes made while playing are respected
    if arg or isReload then applySettings() end
    updateAll()
  else -- PLAYER_REGEN_ENABLED
    if settingsPending then applySettings(settingsPending ~= true and settingsPending or nil) end
    updateAll()
  end
end)

SLASH_QUESTHIGHLIGHT1 = "/qh"
SlashCmdList.QUESTHIGHLIGHT = function(msg)
  if (msg or ""):lower():match("^%s*dungeons?%s*$") then
    QuestHighlightDB.dungeons = QuestHighlightDB.dungeons == false
    updateAll()
    say("quest mob markers in dungeons and raids: " .. (QuestHighlightDB.dungeons and "on" or "off"))
    return
  end
  if InCombatLockdown() then say("try again after combat.") return end
  QuestHighlightDB.enabled = not QuestHighlightDB.enabled
  if QuestHighlightDB.enabled then applySettings() else restoreSettings() end
  updateAll()
  say(QuestHighlightDB.enabled and "on" or "off. Restart the game to clear the quest object sparkles.")
end
