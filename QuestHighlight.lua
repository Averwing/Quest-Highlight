local ADDON = ...
local markers = {}

-- The game draws the outlines; addons can only switch its settings on.
-- min: leave the player's setting alone if it is already this high.
local SETTINGS = {
  graphicsOutlineMode     = { min = 1, value = "1" }, -- outline rendering
  Outline                 = { min = 1, value = "2" }, -- retail object outline; hidden in Forever, skipped if absent
  findYourselfModeOutline = { min = 1, value = "1" }, -- outline your own character
  nameplateShowEnemies    = { min = 1, value = "1" }, -- needed to mark quest mobs
  nameplateShowAll        = { min = 1, value = "1" }, -- show nameplates outside combat too
}
local settingsPending = false

local function say(msg) print("|cffffd100Quest Highlight:|r " .. msg) end

local function applySettings()
  if not QuestHighlightDB.enabled then return end
  if InCombatLockdown() then settingsPending = true return end
  settingsPending = false
  for name, want in pairs(SETTINGS) do
    local current = C_CVar.GetCVar(name)
    if current ~= nil and (tonumber(current) or 0) < want.min then
      if QuestHighlightDB.old[name] == nil then QuestHighlightDB.old[name] = current end
      C_CVar.SetCVar(name, want.value)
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

local function update(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then return end
  local marker = markers[plate]
  local show = false
  if QuestHighlightDB.enabled and (QuestHighlightDB.dungeons ~= false or not IsInInstance()) then
    -- the game may hide unit details inside instances; skip rather than error
    local ok, result = pcall(isQuestUnit, unit)
    show = ok and not secret(result) and result
  end
  if show and not marker then
    marker = plate:CreateTexture(nil, "OVERLAY")
    marker:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    marker:SetSize(28, 28)
    marker:SetPoint("BOTTOM", plate, "TOP", 0, 2)
    markers[plate] = marker
  end
  if marker then marker:SetShown(show and true or false) end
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
Version 1.0.1
- Fixed: "!" markers now update as soon as you accept, finish or drop a quest
- Also switches on the older object outline setting, if the game still has it
- Fixed: quest mobs can be marked before you are in combat with them
- Fixed: no longer turns nameplates back on after every fight if you hid them
- Fixed: no longer lowers your outline quality from High

Version 1.0.0
- Keeps the outline on your character switched on
- Turns on the game's outlines for quest objects
- Shows a yellow "!" above quest mobs
- Quest mob markers work in dungeons and raids, with their own on/off option
- /qh and /qh dungeon commands
- New: this settings page with version number and changelog]]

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
  "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_LOG_UPDATE" }) do
  f:RegisterEvent(e)
end

f:SetScript("OnEvent", function(_, event, arg, isReload)
  if event == "ADDON_LOADED" then
    if arg ~= ADDON then return end
    QuestHighlightDB = QuestHighlightDB or { enabled = true, old = {} }
    buildPanel()
  elseif not QuestHighlightDB then
    return
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    update(arg)
    -- unit details can arrive slightly after the nameplate does
    C_Timer.After(0.3, function() update(arg) end)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    local plate = C_NamePlate.GetNamePlateForUnit(arg)
    if plate and markers[plate] then markers[plate]:Hide() end
  elseif event == "QUEST_LOG_UPDATE" then
    queueUpdateAll()
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- only at login or /reload, so changes made while playing are respected
    if arg or isReload then applySettings() end
    updateAll()
  else -- PLAYER_REGEN_ENABLED
    if settingsPending then applySettings() end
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
  say(QuestHighlightDB.enabled and "on" or "off")
end
