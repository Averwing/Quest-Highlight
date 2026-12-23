local ADDON = ...
local marks = {} -- our highlight for each nameplate frame; the game reuses these frames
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

-- Our own highlight designs. The pictures in Art are grey so they can take any color.
local ART = "Interface\\AddOns\\" .. ADDON .. "\\Art\\"
local STYLES = { { "glow", "Glow" }, { "brackets", "Brackets" }, { "arrows", "Arrows" } }
local COLORS = {
  { "gold", "Gold", 1, 0.82, 0 }, { "green", "Green", 0.3, 1, 0.3 }, { "blue", "Blue", 0.3, 0.75, 1 },
  { "purple", "Purple", 0.8, 0.45, 1 }, { "orange", "Orange", 1, 0.5, 0.1 }, { "white", "White", 1, 1, 1 },
}
local CALLS = { "Over here!", "Hey, over here!", "Looking for me?" }
local CALL_SECONDS, CALL_GAP = 3, 20 -- how long a bubble stays, and the least time between two

local function currentColor()
  for _, c in ipairs(COLORS) do
    if c[1] == QuestHighlightDB.color then return c end
  end
  return COLORS[1]
end

-- A frame whose pieces are all recolored together.
local function createPart(parent)
  local part = CreateFrame("Frame", nil, parent)
  part.pieces = {}
  part:Hide()
  return part
end

local function addSolid(part, layer, alpha)
  local t = part:CreateTexture(nil, layer, nil, 7)
  part.pieces[#part.pieces + 1] = { t, alpha }
  return t
end

local function addPicture(part, name, size, alpha)
  local t = part:CreateTexture(nil, "OVERLAY")
  t:SetTexture(ART .. name)
  t:SetSize(size, size)
  t:SetAlpha(alpha)
  part.pieces[#part.pieces + 1] = { t }
  return t
end

local function recolor(part)
  local c = currentColor()
  if part.color == c then return end
  part.color = c
  for _, piece in ipairs(part.pieces) do
    if piece[2] then
      piece[1]:SetColorTexture(c[3], c[4], c[5], piece[2])
    else
      piece[1]:SetVertexColor(c[3], c[4], c[5])
    end
  end
end

-- Soft glow: thin rings around the target, fading outwards.
local function createGlow(target, layer)
  local glow = createPart(target)
  glow:SetUsingParentLevel(true) -- stay behind the mob's name
  glow:SetAllPoints(target)
  for i, alpha in ipairs({ 0.9, 0.6, 0.35, 0.15 }) do
    local function edge(p1, x1, y1, p2, x2, y2)
      local t = addSolid(glow, layer, alpha)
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

local function createBrackets(bar)
  local part = createPart(bar)
  part:SetPoint("TOPLEFT", bar, "TOPLEFT", -6, 6)
  part:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 6, -6)
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    local up = addSolid(part, "OVERLAY", 1)
    up:SetPoint("TOP" .. side, part, "TOP" .. side, 0, 0)
    up:SetPoint("BOTTOM" .. side, part, "BOTTOM" .. side, 0, 0)
    up:SetWidth(3)
    for _, corner in ipairs({ "TOP", "BOTTOM" }) do
      local t = addSolid(part, "OVERLAY", 1)
      t:SetPoint(corner .. side, part, corner .. side, 0, 0)
      t:SetSize(13, 3)
    end
  end
  return part
end

local function createBang(frame)
  local part = createPart(frame)
  part:SetSize(28, 28)
  part:SetPoint("BOTTOM", frame, "TOP", 0, 2)
  addPicture(part, "bang", 28, 1):SetPoint("CENTER", part, "CENTER", 0, 0)
  return part
end

local function createArrows(frame)
  local part = createPart(frame)
  part:SetSize(28, 42)
  part:SetPoint("BOTTOM", frame, "TOP", 0, 2)
  addPicture(part, "arrow", 28, 0.55):SetPoint("TOP", part, "TOP", 0, 0)
  addPicture(part, "arrow", 28, 1):SetPoint("BOTTOM", part, "BOTTOM", 0, 0)
  local group = part:CreateAnimationGroup()
  group:SetLooping("BOUNCE")
  local move = group:CreateAnimation("Translation")
  move:SetOffset(0, 8)
  move:SetDuration(0.5)
  move:SetSmoothing("IN_OUT")
  part:SetScript("OnShow", function() group:Play() end)
  part:SetScript("OnHide", function() group:Stop() end)
  return part
end

local function createBubble(frame)
  local bubble = CreateFrame("Frame", nil, frame)
  bubble:SetSize(112, 56)
  bubble:Hide()
  local back = bubble:CreateTexture(nil, "ARTWORK")
  back:SetTexture(ART .. "bubble")
  back:SetAllPoints(bubble)
  bubble.text = bubble:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  bubble.text:SetPoint("CENTER", bubble, "CENTER", 0, 7)
  bubble.text:SetTextColor(0.1, 0.1, 0.1)
  bubble.text:SetShadowColor(0, 0, 0, 0)
  return bubble
end

-- Attach to UnitFrame, never to the nameplate itself: Forever raises errors for that.
local function createMark(frame)
  local mark = { frame = frame, parts = { bang = createBang(frame), arrows = createArrows(frame) } }
  local bar = frame.HealthBarsContainer and frame.HealthBarsContainer.healthBar
  if bar then
    mark.parts.glow = createGlow(bar, "BACKGROUND")
    mark.parts.brackets = createBrackets(bar)
  end
  return mark
end

local function hideBubble(mark)
  mark.call = nil
  if mark.bubble then mark.bubble:Hide() end
end

local function sayBubble(mark, words)
  if not mark.bubble then mark.bubble = createBubble(mark.frame) end
  local call = {} -- a newer bubble, or a cleared mark, cancels this one's timer
  mark.call = call
  mark.bubble:ClearAllPoints() -- sit above the "!", or above the taller arrows
  mark.bubble:SetPoint("BOTTOM", mark.frame, "TOP", 0, QuestHighlightDB.style == "arrows" and 54 or 32)
  mark.bubble.text:SetText(words)
  mark.bubble:Show()
  C_Timer.After(CALL_SECONDS, function()
    if mark.call == call then hideBubble(mark) end
  end)
end

local function showMark(mark, show)
  local style = QuestHighlightDB.style
  for name, part in pairs(mark.parts) do
    local on = show and (name == style or (name == "bang" and style ~= "arrows"))
    if on then recolor(part) end
    part:SetShown(on and true or false)
  end
  if not show then hideBubble(mark) end
end

-- At most one mob calls out at a time, and never in combat.
local lastCall = -CALL_GAP
local function maybeCall(mark)
  if not QuestHighlightDB.callouts or InCombatLockdown() then return end
  local now = GetTime()
  if now - lastCall < CALL_GAP then return end
  lastCall = now
  sayBubble(mark, CALLS[math.random(#CALLS)])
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
  local isNew = active[unit] ~= marks[frame]
  if isNew then clear(unit) end
  active[unit] = marks[frame]
  showMark(marks[frame], true)
  if isNew then maybeCall(marks[frame]) end
end

local function updateAll()
  for i = 1, 40 do update("nameplate" .. i) end
end

-- Quest items in the game's own bags get the same glow.
local bagGlows = {}
local function updateBag(bag)
  local on = QuestHighlightDB and QuestHighlightDB.enabled and QuestHighlightDB.bags
  for _, button in bag:EnumerateValidItems() do
    local info = on and C_Container.GetContainerItemQuestInfo(button:GetBagID(), button:GetID())
    local show = info and (info.isQuestItem or info.questID) and true or false
    if show and not bagGlows[button] then bagGlows[button] = createGlow(button, "OVERLAY") end
    if bagGlows[button] then
      if show then recolor(bagGlows[button]) end
      bagGlows[button]:SetShown(show)
    end
  end
end

local bagFrames = {}
local function hookBags()
  local function add(bag)
    if not bag or not bag.UpdateItems or not bag.EnumerateValidItems then return end
    bagFrames[#bagFrames + 1] = bag
    hooksecurefunc(bag, "UpdateItems", updateBag)
  end
  add(ContainerFrameCombinedBags)
  for _, bag in ipairs(ContainerFrameContainer and ContainerFrameContainer.ContainerFrames or {}) do add(bag) end
end

local function updateBags()
  for _, bag in ipairs(bagFrames) do
    if bag:IsShown() then updateBag(bag) end
  end
end

-- quest log events arrive in bursts; refresh once per burst
local refreshQueued = false
local function queueUpdateAll()
  if refreshQueued then return end
  refreshQueued = true
  C_Timer.After(0.2, function() refreshQueued = false updateAll() end)
end

local CHANGELOG = [[
Version 1.1.0
- New: pick a highlight style for quest mobs: Glow, Brackets or Arrows
- New: pick a highlight color
- New: quest items in your bags glow too
- New: quest mobs can call out "Over here!" (off until you tick it)
- Changed: the "!" is now our own design

Version 1.0.3
- Fixed: quest objects on the ground or on racks now sparkle (when the game marks them)
- Changed: no longer uses the object outline setting, which was blocking the sparkle

Older versions are listed in CHANGELOG.md in the addon folder.]]

-- A pretend mob on the settings page, so each choice can be seen straight away.
local function createPreview(panel)
  local frame = CreateFrame("Frame", nil, panel)
  frame:SetSize(120, 30)
  frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 420, -122)
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetSize(120, 11)
  bar:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
  local red = bar:CreateTexture(nil, "ARTWORK")
  red:SetAllPoints(bar)
  red:SetColorTexture(0.75, 0.13, 0.1, 1)
  local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  name:SetPoint("BOTTOM", bar, "TOP", 0, 5)
  name:SetText("Quest mob")
  frame.HealthBarsContainer = { healthBar = bar }
  return createMark(frame)
end

local function buildPanel()
  local panel = CreateFrame("Frame")
  local function text(font, x, y, value)
    local t = panel:CreateFontString(nil, "ARTWORK", font)
    t:SetPoint("TOPLEFT", x, y)
    t:SetWidth(560)
    t:SetJustifyH("LEFT")
    t:SetText(value)
  end
  local version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
  text("GameFontNormalLarge", 16, -16, "Quest Highlight v" .. version)

  local preview = createPreview(panel)
  local boxes = {}
  local function refresh()
    for b, get in pairs(boxes) do b:SetChecked(get()) end
    showMark(preview, true)
  end
  local function changed()
    updateAll()
    updateBags()
    refresh()
  end

  local function box(y, label, get, onClick)
    local b = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    b:SetPoint("TOPLEFT", 14, y)
    local t = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    t:SetPoint("LEFT", b, "RIGHT", 4, 0)
    t:SetText(label)
    b:SetScript("OnClick", function() onClick() refresh() end)
    boxes[b] = get
  end
  box(-46, "Enable Quest Highlight", function() return QuestHighlightDB.enabled end,
    function() SlashCmdList.QUESTHIGHLIGHT("") end)
  box(-76, "Mark quest mobs in dungeons and raids", function() return QuestHighlightDB.dungeons ~= false end,
    function() SlashCmdList.QUESTHIGHLIGHT("dungeon") end)
  box(-106, "Glow on quest items in your bags", function() return QuestHighlightDB.bags end,
    function() QuestHighlightDB.bags = not QuestHighlightDB.bags updateBags() end)
  box(-136, "Quest mobs call out \"Over here!\"", function() return QuestHighlightDB.callouts end,
    function()
      QuestHighlightDB.callouts = not QuestHighlightDB.callouts
      if QuestHighlightDB.callouts then sayBubble(preview, CALLS[1]) else hideBubble(preview) end
    end)

  local function dropdown(x, label, key, choices)
    text("GameFontNormal", x + 2, -180, label)
    local d = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    d:SetPoint("TOPLEFT", x, -196)
    d:SetWidth(150)
    d:SetupMenu(function(_, menu)
      for _, choice in ipairs(choices) do
        menu:CreateRadio(choice[2], function(v) return QuestHighlightDB[key] == v end,
          function(v) QuestHighlightDB[key] = v changed() end, choice[1])
      end
    end)
  end
  dropdown(16, "Style", "style", STYLES)
  dropdown(186, "Color", "color", COLORS)

  text("GameFontNormal", 16, -246, "What's new")
  text("GameFontHighlight", 16, -268, CHANGELOG)

  panel:SetScript("OnShow", refresh)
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
    local db = QuestHighlightDB
    db.applied = db.applied or {}
    db.style = db.style or "glow"
    db.color = db.color or "gold"
    if db.bags == nil then db.bags = true end
    hookBags()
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
  updateBags()
  say(QuestHighlightDB.enabled and "on" or "off. Restart the game to clear the quest object sparkles.")
end
