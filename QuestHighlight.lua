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

-- Forever characters have a surname, which UnitName gives separately.
local function isMe(name)
  local first, last = UnitName("player")
  return name == first or (last and last ~= "" and name:gsub("%-", " ") == first .. " " .. last)
end

-- The group members who need a mob, each listed once.
local function addName(found, name)
  if not name or name == "" then return end
  found.names = found.names or {}
  for _, known in ipairs(found.names) do
    if known == name then return end
  end
  found.names[#found.names + 1] = name
end

-- Reads a mob's tooltip: the first unfinished objective of the player, and of a group member.
-- In a group, a line with a member's name comes before that member's objectives.
local function readObjectives(unit)
  local found = {}
  local data = C_TooltipInfo and C_TooltipInfo.GetUnit(unit)
  if not data or not data.lines then return found end
  local types, own, who = Enum.TooltipDataLineType, true, nil
  for _, line in ipairs(data.lines) do
    local text = line.leftText
    if type(text) ~= "string" or secret(text) then text = "" end
    -- an objective the game hides could be finished or anyone's, so it never makes a mark
    if secret(line.type) or (line.type == types.QuestObjective and (text == "" or secret(line.leftText))) then
      -- hidden by the game: skip
    elseif line.type == types.QuestTitle then
      own = true
    elseif line.type == types.QuestPlayer then
      who = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
      own = isMe(who)
    elseif line.type == types.QuestObjective then
      local have, need = text:match("(%d+)%s*/%s*(%d+)")
      local percent = text:match("%d+%%")
      local done = not secret(line.completed) and line.completed
      if have and tonumber(have) >= tonumber(need) then done = true end
      if own then found.mineSeen = true end
      if not done then
        local count = have and (have .. "/" .. need) or percent or ""
        if own then
          found.mine = found.mine or count
        else
          found.group = found.group or count
          addName(found, who)
        end
      end
    end
  end
  return found
end

-- Group sharing. The game only tells an addon about its own player's quests, so everyone in the
-- group with Quest Highlight tells the others which kinds of mob they need, as "creature:progress".
local PREFIX = "QuestHighlight"
local needs, friends = {}, {} -- [creature] = progress; friends[player] = the same for them
local unsent, sayHello, sendQueued, lastSend = {}, false, false, nil
local groupSize = 0
local creatures = {} -- [unit] = creature number, kept because the game hides it at times

local function creatureOf(unit)
  if creatures[unit] then return creatures[unit] end
  local guid = UnitGUID(unit)
  if type(guid) ~= "string" or secret(guid) then return end -- hidden in dungeons and raids
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
  if kind == "Creature" or kind == "Vehicle" then creatures[unit] = id end
  return creatures[unit]
end

local function sendNeeds()
  sendQueued = false
  if not IsInGroup() then return end
  local head = UnitGUID("player") .. " "
  local function send(text, ids)
    local channel = IsInGroup(2) and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY"
    lastSend = C_ChatInfo.SendAddonMessage(PREFIX, head .. text, channel)
    if lastSend ~= 0 then return end -- blocked for now; stays unsent until the next change
    for _, id in ipairs(ids) do unsent[id] = nil end
    sayHello = false
  end
  local text, ids = "", {}
  for id in pairs(unsent) do
    local piece = id .. ":" .. (needs[id] or "-") .. ";"
    if #head + #text + #piece > 250 then
      send(text, ids)
      text, ids = "", {}
    end
    text = text .. piece
    ids[#ids + 1] = id
  end
  if text ~= "" or sayHello then send(text, ids) end
end

local function queueSend(delay)
  if sendQueued or not IsInGroup() then return end
  sendQueued = true
  C_Timer.After(delay or 1, sendNeeds)
end

local function setNeed(id, count)
  if needs[id] == count then return end
  needs[id] = count
  unsent[id] = true
  queueSend()
end

-- a quest ended: start over, and the mobs around us fill the list again
local function forgetNeeds()
  for id in pairs(needs) do setNeed(id, nil) end
end

local function sendEverything()
  for id in pairs(needs) do unsent[id] = true end
  sayHello = true
  queueSend(2)
end

local function groupChanged()
  local size = IsInGroup() and GetNumGroupMembers() or 0
  if size == groupSize then return end
  groupSize, friends = size, {}
  if size > 0 then sendEverything() end
end

-- true when something changed
local function receiveNeeds(prefix, message)
  if secret(prefix) or prefix ~= PREFIX or type(message) ~= "string" or secret(message) then return end
  local who, text = message:match("^(%S+) (.*)$")
  if not who or who == UnitGUID("player") then return end
  if text == "?" then sendEverything() return end
  friends[who] = friends[who] or {}
  for id, count in text:gmatch("(%d+):([%d/%%%-]*);") do
    friends[who][id] = count ~= "-" and count:sub(1, 9) or nil
  end
  return true
end

local function friendNeed(id)
  for _, list in pairs(friends) do
    if id and list[id] then return list[id] end
  end
end

-- Returns "mine" or "group" for a mob to mark, and its progress such as "3/8".
local function questUnit(unit)
  if UnitIsPlayer(unit) then return end
  local related
  if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
    related = C_QuestLog.UnitIsRelatedToActiveQuest(unit)
    if secret(related) then related = nil end
  end
  -- a hidden tooltip must not stop a mob the game says is ours from being marked
  local ok, found = pcall(readObjectives, unit)
  if not ok then found = {} end
  local id = creatureOf(unit)
  if id then setNeed(id, found.mine or (related and not found.mineSeen and "" or nil)) end
  -- done with the listed part: still ours if the game says so, unless a friend needs it
  local mine = found.mine or (related and not (found.mineSeen and (found.group or friendNeed(id))))
  if mine then return "mine", found.mine end
  if QuestHighlightDB.group and IsInGroup() then
    local count = found.group or friendNeed(id)
    if count then return "group", count end
  end
end

-- Names of the group members who need a mob: from its tooltip lines, and from the lists that
-- others' Quest Highlight sent.
local function needers(id, found)
  local list = {}
  for _, name in ipairs(found.names or {}) do addName(list, name) end
  for guid, theirs in pairs(friends) do
    if id and theirs[id] then
      local ok, name = pcall(function() return (select(6, GetPlayerInfoByGUID(guid))) end)
      if ok and type(name) == "string" and not secret(name) then addName(list, name) end
    end
  end
  return list.names or {}
end

-- Is the name already written on the tooltip? Questie lists group members there itself.
local function onTooltip(name)
  local first = name:match("^[^%s%-]+")
  for i = 1, GameTooltip:NumLines() do
    local line = _G["GameTooltipTextLeft" .. i]
    local text = line and line:GetText()
    if type(text) == "string" and not secret(text) and text:find(first, 1, true) then return true end
  end
end

-- Mousing over a mob says who in the group needs it.
local function addNeeders()
  local db = QuestHighlightDB
  if not (db and db.enabled and db.group and IsInGroup() and GameTooltip:IsShown()) then return end
  if not UnitExists("mouseover") or UnitIsPlayer("mouseover") then return end
  local found = readObjectives("mouseover")
  creatures.mouseover = nil
  local id = creatureOf("mouseover")
  local names = {}
  for _, name in ipairs(needers(id, found)) do
    if not onTooltip(name) then names[#names + 1] = name end
  end
  if #names == 0 then return end
  local count = #names == 1 and (found.group or friendNeed(id))
  GameTooltip:AddLine("Needed by " .. table.concat(names, ", ") .. (count and count ~= "" and " - " .. count or ""), 1, 0.82, 0)
  GameTooltip:Show()
end

local function hookTooltip()
  if not (TooltipDataProcessor and Enum.TooltipDataType) then return end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
    -- a moment later, so lines other add-ons put there can be seen
    if tooltip == GameTooltip then C_Timer.After(0, function() pcall(addNeeders) end) end
  end)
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

local GROUP_COLORS = { { "auto", "Automatic" } }
for _, c in ipairs(COLORS) do GROUP_COLORS[#GROUP_COLORS + 1] = c end

local function currentColor(kind)
  local key = QuestHighlightDB.color
  if kind == "group" then
    local chosen = QuestHighlightDB.groupColor
    -- the group's color always differs from the player's own
    if chosen and chosen ~= "auto" and chosen ~= key then key = chosen
    else key = key == "blue" and "gold" or "blue" end
  end
  for _, c in ipairs(COLORS) do
    if c[1] == key then return c end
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

local function recolor(part, kind)
  local c = currentColor(kind)
  if part.color == c then return end
  part.color = c
  for _, piece in ipairs(part.pieces) do
    if piece[3] then
      piece[1]:SetTextColor(c[3], c[4], c[5])
    elseif piece[2] then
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

local BANG = 52 -- size of the "!" at 100%

local function createBang(frame)
  local part = createPart(frame)
  part:SetSize(BANG, BANG)
  part:SetPoint("BOTTOM", frame, "TOP", 0, 2)
  addPicture(part, "bang", BANG, 1):SetPoint("CENTER", part, "CENTER", 0, 0)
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

-- Progress such as "3/8", to the right of the "!" or the arrows.
local function createCount(frame)
  local part = createPart(frame)
  part:SetSize(40, 18)
  part:SetPoint("BOTTOMLEFT", frame, "TOP", 18, 10)
  part.text = part:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
  part.text:SetPoint("LEFT", part, "LEFT", 0, 0)
  part.pieces[1] = { part.text, nil, true }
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

-- Other nameplate addons hide the game's nameplate and draw their own on top of it. A mark on the
-- hidden one can't be seen, so it has to go on whichever nameplate is really on screen.
local OTHERS = {
  { key = "TPFrame", name = "Threat Plates", bar = function(f) return f.visual and f.visual.Healthbar end },
  { key = "unitFrame", name = "Plater or ElvUI", bar = function(f) return f.healthBar or f.Health end },
  { key = "kui", name = "Kui Nameplates", bar = function(f) return f.HealthBar end },
}

local function onScreen(frame)
  local ok, yes = pcall(function()
    local shown, alpha = frame:IsShown(), frame:GetAlpha()
    if secret(shown) or secret(alpha) then return true end
    return shown and alpha > 0
  end)
  return ok and yes
end

-- the widest health bar inside a nameplate we don't know by name
local function findBar(frame, depth)
  local best, width
  local ok, children = pcall(function() return { frame:GetChildren() } end)
  for _, child in ipairs(ok and children or {}) do
    if onScreen(child) then
      local found = child
      local fine, isBar = pcall(function() return child:GetObjectType() == "StatusBar" end)
      if not (fine and isBar) then found = depth < 3 and findBar(child, depth + 1) or nil end
      if found then
        local got, w = pcall(function() return found:GetWidth() + 0 end)
        w = got and not secret(w) and w or 0
        if not best or w > width then best, width = found, w end
      end
    end
  end
  return best, width
end

-- Returns the frame to mark, its health bar, and the other addon's name (nil for the game's own).
local function hostFor(plate)
  local own = plate.UnitFrame
  for _, other in ipairs(OTHERS) do
    local frame = plate[other.key]
    if type(frame) == "table" and frame ~= own and onScreen(frame) then
      local ok, bar = pcall(other.bar, frame)
      return frame, ok and bar or findBar(frame, 1), other.name
    end
  end
  if own and not onScreen(own) then
    local ok, children = pcall(function() return { plate:GetChildren() } end)
    for _, child in ipairs(ok and children or {}) do
      if child ~= own and onScreen(child) then
        local bar = findBar(child, 1)
        if bar then return child, bar, "another nameplate addon" end
      end
    end
  end
  return own, own and own.HealthBarsContainer and own.HealthBarsContainer.healthBar
end

-- Keep our pictures in front of the target arrows and borders that nameplate addons add.
local function bringForward(part)
  part:SetFrameStrata("LOW") -- above nameplates, under bags and other windows
  return part
end

-- Attach to a frame inside the nameplate, never to the nameplate itself: Forever raises errors for that.
local function createMark(frame)
  return { frame = frame, parts = {
    bang = bringForward(createBang(frame)), arrows = bringForward(createArrows(frame)),
    count = bringForward(createCount(frame)),
  }, bars = {} }
end

-- The glow and brackets belong to a health bar; a nameplate addon may make or swap its bar later.
local function useBar(mark, bar, other)
  if mark.bar == bar then return end
  if mark.parts.glow then mark.parts.glow:Hide() mark.parts.brackets:Hide() end
  mark.bar, mark.parts.glow, mark.parts.brackets = bar, nil, nil
  if not bar then return end
  local made = mark.bars[bar]
  if not made then
    made = { glow = createGlow(bar, "BACKGROUND"), brackets = createBrackets(bar) }
    if other then -- their borders would cover a glow drawn at the bar's own level
      made.glow:SetUsingParentLevel(false)
      made.glow:SetFrameLevel(bar:GetFrameLevel() + 5)
    end
    mark.bars[bar] = made
  end
  mark.parts.glow, mark.parts.brackets = made.glow, made.brackets
end

-- Other addons put the mob's name in different places, so sit a little higher on theirs.
local function place(mark, other)
  local top, lift = mark.frame, 2
  if other then top, lift = mark.bar or mark.frame, 16 end
  if mark.top == top and mark.lift == lift then return end
  mark.top, mark.lift = top, lift
  for name, x in pairs({ bang = 0, arrows = 0, count = 18 }) do
    local part = mark.parts[name]
    part:ClearAllPoints()
    part:SetPoint(name == "count" and "BOTTOMLEFT" or "BOTTOM", top, "TOP", x, name == "count" and lift + 8 or lift)
  end
end

local function hideBubble(mark)
  mark.call = nil
  if mark.bubble then mark.bubble:Hide() end
end

local function sayBubble(mark, words)
  if not mark.bubble then mark.bubble = createBubble(mark.frame) end
  local call = {} -- a newer bubble, or a cleared mark, cancels this one's timer
  mark.call = call
  mark.bubble:SetScale(QuestHighlightDB.size)
  mark.bubble:ClearAllPoints() -- sit above the "!", or above the taller arrows
  mark.bubble:SetPoint("BOTTOM", mark.frame, "TOP", 0, (mark.lift or 2) + (QuestHighlightDB.style == "arrows" and 52 or 44))
  mark.bubble.text:SetText(words)
  mark.bubble:Show()
  C_Timer.After(CALL_SECONDS, function()
    if mark.call == call then hideBubble(mark) end
  end)
end

-- Questie can put its own quest icon on a mob's nameplate. It doesn't know every mob, and on
-- Forever it shows none in dungeons, so ask about this mob before leaving our "!" out.
local function questieMarks(unit)
  if not (C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie")) then return false end
  local profile = Questie and Questie.db and Questie.db.profile
  if profile and profile.nameplateEnabled == false then return false end
  if IsInInstance() then return false end
  local ask = Questie and Questie.API and Questie.API.GetQuestObjectiveIconForUnit
  if not ask then return true end -- an older Questie that can't be asked
  local guid = UnitGUID(unit)
  if type(guid) ~= "string" or secret(guid) then return false end
  local ok, icon = pcall(ask, guid)
  return ok and icon ~= nil
end

-- While a mob has you on its threat list, the space around its health bar belongs to threat
-- colors (the game's, Threat Plates', Tukui's), so our glow and brackets step aside.
local function onThreatList(unit)
  if not UnitThreatSituation then return false end
  local ok, status = pcall(UnitThreatSituation, "player", unit)
  if not ok then return false end
  if secret(status) then return InCombatLockdown() and true or false end
  return status ~= nil
end

-- kind: "mine", "group", or nil to hide the mark
local function showMark(mark, kind, count)
  local db = QuestHighlightDB
  for name, part in pairs(mark.parts) do
    local on
    if name == "count" then
      on = db.counts and count and count ~= ""
    else
      on = name == db.style or (name == "bang" and db.style ~= "arrows")
      -- the preview on the settings page always shows the "!"
      if name == "bang" and not mark.preview and not db.bangWithQuestie and mark.questie then on = false end
    end
    if (name == "glow" or name == "brackets") and mark.threat then on = false end
    on = kind and on and true or false
    if on then
      recolor(part, kind)
      if name == "count" then part.text:SetText(count) end
      if name == "count" or name == "bang" or name == "arrows" then part:SetScale(db.size) end
    end
    part:SetShown(on)
  end
  mark.kind = kind
  if not kind then hideBubble(mark) end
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
  if active[unit] then showMark(active[unit]) end
  active[unit] = nil
end

local function update(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate or not plate.UnitFrame then return clear(unit) end
  local kind, count
  if QuestHighlightDB.enabled and (QuestHighlightDB.dungeons ~= false or not IsInInstance()) then
    -- the game may hide unit details inside instances; skip rather than error
    local ok, a, b = pcall(questUnit, unit)
    if ok then kind, count = a, b end
  end
  if not kind then return clear(unit) end
  local frame, bar, other = hostFor(plate)
  if not marks[frame] then marks[frame] = createMark(frame) end
  useBar(marks[frame], bar, other)
  place(marks[frame], other)
  local isNew = active[unit] ~= marks[frame]
  if isNew then clear(unit) end
  active[unit] = marks[frame]
  marks[frame].questie = questieMarks(unit)
  marks[frame].threat = onThreatList(unit)
  showMark(marks[frame], kind, count)
  if isNew and kind == "mine" then maybeCall(marks[frame]) end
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

-- "Job's done!" when every objective of a quest is finished.
local WORK_COMPLETE = 558132 -- the peon's "Work complete", already in the game
local LOGIN_QUIET = 10 -- quest details load in after login; don't announce old news
local questState, quietUntil = {}, math.huge
local banner

local function showBanner(titles)
  if not banner then
    banner = CreateFrame("Frame", nil, UIParent)
    banner:SetSize(600, 70)
    banner:SetPoint("TOP", UIParent, "TOP", 0, -180)
    local head = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    head:SetPoint("TOP", banner, "TOP", 0, 0)
    head:SetText("Job's done!")
    banner.titles = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    banner.titles:SetPoint("TOP", head, "BOTTOM", 0, -6)
    banner.fade = banner:CreateAnimationGroup()
    local fade = banner.fade:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetStartDelay(3)
    fade:SetDuration(0.8)
    banner.fade:SetScript("OnFinished", function() banner:Hide() end)
  end
  banner.titles:SetText(titles)
  banner.fade:Stop()
  banner:Show()
  banner.fade:Play()
end

-- Questie can play its own sound the moment a quest is finished. Ours would land on top of it.
local function questiePlaysDoneSound()
  local profile = Questie and Questie.db and Questie.db.profile
  return (profile and profile.soundOnQuestComplete) and true or false
end

local function announce(titles)
  if QuestHighlightDB.doneText then showBanner(titles) end
  if QuestHighlightDB.doneSound and not questiePlaysDoneSound() then PlaySoundFile(WORK_COMPLETE, "Master") end
end

local function questLog()
  local list = {}
  for i = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(i)
    if info and not info.isHeader and not info.isHidden and info.questID then list[#list + 1] = info end
  end
  return list
end

local function checkFinished()
  local now, finished, ended = {}, {}, false
  for _, info in ipairs(questLog()) do
    local done = C_QuestLog.IsComplete(info.questID) and true or false
    now[info.questID] = done
    -- only a quest seen unfinished before counts, so new and old ones stay quiet
    if done and questState[info.questID] == false then finished[#finished + 1] = info.title end
  end
  for id, done in pairs(questState) do
    if not done and now[id] ~= false then ended = true end
  end
  questState = now
  if ended then
    forgetNeeds()
    updateAll()
  end
  if #finished > 0 and QuestHighlightDB.enabled and GetTime() >= quietUntil then
    announce(table.concat(finished, ", "))
  end
end

-- quest log events arrive in bursts; refresh once per burst
local refreshQueued = false
local function queueUpdateAll()
  if refreshQueued then return end
  refreshQueued = true
  C_Timer.After(0.2, function() refreshQueued = false updateAll() checkFinished() end)
end

local CHANGELOG = [[
Version 1.0.9
- New: pick the color for mobs your group needs
- New: mouse over a mob to see who needs it
- Changed: clearer Questie marker setting
- Fixed: no double sound when Questie plays its own quest complete sound
- Fixed: no doubtful marks when the game hides quest details

Older versions are listed in CHANGELOG.md in the addon folder.]]

-- A pretend mob on the settings page, so each choice can be seen straight away.
local function createPreview(panel)
  local frame = CreateFrame("Frame", nil, panel)
  frame:SetSize(120, 30)
  frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 450, -285)
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetSize(120, 11)
  bar:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
  local red = bar:CreateTexture(nil, "ARTWORK")
  red:SetAllPoints(bar)
  red:SetColorTexture(0.75, 0.13, 0.1, 1)
  local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  name:SetPoint("BOTTOM", bar, "TOP", 0, 5)
  name:SetText("Quest mob")
  local mark = createMark(frame)
  mark.preview = true
  useBar(mark, bar)
  return mark
end

local refreshPanel, openPanel = function() end, function() end
local updateButton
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
    showMark(preview, "mine", "3/8")
  end
  refreshPanel = refresh
  local function changed()
    updateAll()
    updateBags()
    refresh()
  end

  local function box(x, y, label, get, onClick)
    local b = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    b:SetPoint("TOPLEFT", x, y)
    local t = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    t:SetPoint("LEFT", b, "RIGHT", 4, 0)
    t:SetText(label)
    b:SetScript("OnClick", function() onClick() refresh() end)
    boxes[b] = get
  end
  local function option(x, y, label, key, after)
    box(x, y, label, function() return QuestHighlightDB[key] end, function()
      QuestHighlightDB[key] = not QuestHighlightDB[key]
      changed()
      if after then after(QuestHighlightDB[key]) end
    end)
  end
  box(14, -46, "Enable Quest Highlight", function() return QuestHighlightDB.enabled end,
    function() SlashCmdList.QUESTHIGHLIGHT("") end)
  box(14, -76, "Mark mobs in dungeons and raids", function() return QuestHighlightDB.dungeons ~= false end,
    function() SlashCmdList.QUESTHIGHLIGHT("dungeon") end)
  option(14, -106, "Show progress, like 3/8", "counts")
  option(14, -136, "Mark mobs my group needs (Beta)", "group")
  option(14, -166, "Glow on quest items in bags", "bags")
  option(310, -46, "Minimap button", "minimap", function() updateButton() end)
  option(310, -76, "Show \"Job's done!\" for finished quests", "doneText", function(on)
    if on then showBanner("Your quest's name") end
  end)
  option(310, -106, "Play a sound for finished quests", "doneSound", function(on)
    if on then PlaySoundFile(WORK_COMPLETE, "Master") end
  end)
  box(310, -166, "If you prefer, Questie markers instead", function() return not QuestHighlightDB.bangWithQuestie end,
    function()
      QuestHighlightDB.bangWithQuestie = not QuestHighlightDB.bangWithQuestie
      changed()
    end)
  option(310, -136, "Quest mobs call out \"Over here!\"", "callouts", function(on)
    if on then sayBubble(preview, CALLS[1]) else hideBubble(preview) end
  end)

  local function dropdown(x, label, key, choices)
    text("GameFontNormal", x + 2, -212, label)
    local d = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    d:SetPoint("TOPLEFT", x, -228)
    d:SetWidth(125)
    d:SetupMenu(function(_, menu)
      for _, choice in ipairs(choices) do
        menu:CreateRadio(choice[2], function(v) return QuestHighlightDB[key] == v end,
          function(v) QuestHighlightDB[key] = v changed() end, choice[1])
      end
    end)
  end
  dropdown(16, "Style", "style", STYLES)
  dropdown(152, "Color", "color", COLORS)
  dropdown(288, "Group color", "groupColor", GROUP_COLORS)

  text("GameFontHighlightSmall", 18, -264, "Group color: some quests may not show, mostly in dungeons, because the game hides their details.")
  text("GameFontNormal", 442, -212, "Size")
  local slider = CreateFrame("Slider", nil, panel, "UISliderTemplate")
  slider:SetPoint("TOPLEFT", 440, -233)
  slider:SetSize(120, 17)
  slider:SetMinMaxValues(0.7, 1.6)
  slider:SetValueStep(0.1)
  slider:SetObeyStepOnDrag(true)
  slider:SetValue(QuestHighlightDB.size)
  slider:SetScript("OnValueChanged", function(_, value)
    QuestHighlightDB.size = math.floor(value * 10 + 0.5) / 10
    changed()
  end)

  text("GameFontNormal", 16, -300, "What's new")
  text("GameFontHighlight", 16, -322, CHANGELOG)

  panel:SetScript("OnShow", refresh)
  local category = Settings.RegisterCanvasLayoutCategory(panel, "Quest Highlight")
  Settings.RegisterAddOnCategory(category)
  openPanel = function()
    if InCombatLockdown() then say("try again after combat.") return end
    Settings.OpenToCategory(category:GetID())
  end
end

-- Minimap button: left-click settings, right-click on or off, drag to move.
local button
local function placeButton()
  local angle = math.rad(QuestHighlightDB.minimapAngle)
  local reach = Minimap:GetWidth() / 2 + 6
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * reach, math.sin(angle) * reach)
end

local function buttonTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine("Quest Highlight" .. (QuestHighlightDB.enabled and "" or " (off)"))
  local any = false
  for _, info in ipairs(questLog()) do
    if info.isOnMap then
      any = true
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(info.title, 1, 0.82, 0)
      if C_QuestLog.IsComplete(info.questID) then
        GameTooltip:AddLine("Job's done! Ready to turn in.", 0.3, 1, 0.3)
      else
        for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
          if not o.finished and o.text then GameTooltip:AddLine(o.text, 1, 1, 1) end
        end
      end
    end
  end
  if not any then GameTooltip:AddLine("No quests in this zone.", 1, 1, 1) end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Left-click: settings   Right-click: on or off", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

updateButton = function()
  if not button then
    button = CreateFrame("Button", "QuestHighlightMinimapButton", Minimap)
    button:SetSize(30, 30)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetTexture(ART .. "minimap")
    button.icon:SetAllPoints(button)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self, which)
      if which == "RightButton" then
        SlashCmdList.QUESTHIGHLIGHT("")
        refreshPanel()
        buttonTooltip(self)
      else
        openPanel()
      end
    end)
    button:SetScript("OnEnter", buttonTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
      GameTooltip:Hide()
      self:SetScript("OnUpdate", function()
        local x, y = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        QuestHighlightDB.minimapAngle = math.deg(math.atan2(cy / scale - y, cx / scale - x))
        placeButton()
      end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  end
  button.icon:SetDesaturated(not QuestHighlightDB.enabled)
  button:SetShown(QuestHighlightDB.minimap and true or false)
  placeButton()
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
  "UNIT_THREAT_LIST_UPDATE", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_LOG_UPDATE", "CVAR_UPDATE",
  "GROUP_ROSTER_UPDATE", "CHAT_MSG_ADDON", "PLAYER_TARGET_CHANGED" }) do
  f:RegisterEvent(e)
end

f:SetScript("OnEvent", function(_, event, arg, arg2)
  if event == "ADDON_LOADED" then
    if arg ~= ADDON then return end
    QuestHighlightDB = QuestHighlightDB or { enabled = true, old = {} }
    local db = QuestHighlightDB
    db.applied = db.applied or {}
    local defaults = {
      style = "glow", color = "gold", groupColor = "auto", size = 1, minimapAngle = 200,
      bags = true, counts = true, minimap = true, doneText = true, doneSound = true, -- callouts and group start off
    }
    for key, value in pairs(defaults) do
      if db[key] == nil then db[key] = value end
    end
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    hookBags()
    hookTooltip()
    buildPanel()
    updateButton()
  elseif not QuestHighlightDB then
    return
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    creatures[arg] = nil
    update(arg)
    -- unit details can arrive slightly after the nameplate does
    C_Timer.After(0.3, function() update(arg) end)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    clear(arg)
    creatures[arg] = nil
  elseif event == "UNIT_THREAT_LIST_UPDATE" then
    if type(arg) == "string" and arg:find("^nameplate") then update(arg) end
  elseif event == "PLAYER_TARGET_CHANGED" then
    -- clicking a mob can redraw its nameplate, so mark again, now and once it has finished
    updateAll()
    C_Timer.After(0.1, updateAll)
  elseif event == "CHAT_MSG_ADDON" then
    if receiveNeeds(arg, arg2) then queueUpdateAll() end
  elseif event == "GROUP_ROSTER_UPDATE" then
    groupChanged()
    queueUpdateAll()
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
    if arg or arg2 then applySettings() end
    quietUntil = GetTime() + LOGIN_QUIET
    groupChanged()
    if IsInGroup() and (arg or arg2) then -- after a /reload the others' lists are gone here: ask again
      C_Timer.After(3, function()
        if not IsInGroup() then return end
        C_ChatInfo.SendAddonMessage(PREFIX, UnitGUID("player") .. " ?", IsInRaid() and "RAID" or "PARTY")
      end)
    end
    updateAll()
  else -- PLAYER_REGEN_ENABLED
    if settingsPending then applySettings(settingsPending ~= true and settingsPending or nil) end
    updateAll()
    if next(unsent) then queueSend() end
  end
end)

-- /qh check: what the game tells us about the target, for working out why a mob isn't marked
local function check()
  local db = QuestHighlightDB
  local function yes(v) return secret(v) and "hidden by the game" or v and "yes" or "no" end
  say("check, v" .. (C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"))
  print("  Highlights on: " .. yes(db.enabled) .. "   In a dungeon or raid: " .. yes(IsInInstance())
    .. "   Marks in dungeons: " .. yes(db.dungeons ~= false))
  local others = 0
  for _ in pairs(friends) do others = others + 1 end
  print("  In a group: " .. yes(IsInGroup()) .. "   Group help: " .. yes(db.group)
    .. "   Others with Quest Highlight: " .. others
    .. "   Sharing: " .. (lastSend == nil and "nothing sent yet" or lastSend == 0 and "works" or "blocked (" .. lastSend .. ")"))
  if not UnitExists("target") then print("  Target a mob first, then type /qh check again.") return end
  local plate = C_NamePlate.GetNamePlateForUnit("target")
  if plate and plate.UnitFrame then
    local _, bar, other = hostFor(plate)
    print("  Nameplate: " .. (other or "the game's own") .. "   Health bar found: " .. yes(bar ~= nil))
  end
  local ok, related = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, "target")
  print("  Game says it's for your quest: " .. (ok and yes(related) or "error")
    .. "   Mob number: " .. (creatureOf("target") or "hidden by the game"))
  creatures.target = nil
  local lines, hidden = 0, 0
  local got, data = pcall(C_TooltipInfo.GetUnit, "target")
  for _, line in ipairs(got and data and data.lines or {}) do
    if secret(line.type) or secret(line.leftText) then hidden = hidden + 1
    elseif line.type == Enum.TooltipDataLineType.QuestObjective then lines = lines + 1 end
  end
  print("  Quest lines on it: " .. lines .. "   Hidden lines: " .. hidden)
  -- what each quest line says, and who we are, to see whose need a mark comes from
  local first, last = UnitName("player")
  print("  You are: " .. first .. (last and last ~= "" and " " .. last or ""))
  local types = Enum.TooltipDataLineType
  local kinds = { [types.QuestTitle or 0] = "quest", [types.QuestPlayer or 0] = "player", [types.QuestObjective or 0] = "goal" }
  for _, line in ipairs(got and data and data.lines or {}) do
    if not secret(line.type) and kinds[line.type] and not secret(line.leftText) then
      local done = line.type == types.QuestObjective and not secret(line.completed) and line.completed
      print("    " .. kinds[line.type] .. ": " .. tostring(line.leftText) .. (done and " (done)" or ""))
    end
  end
  local got2, found = pcall(readObjectives, "target")
  local names = got2 and needers(creatureOf("target"), found) or {}
  print("  Group members who need it: " .. (#names > 0 and table.concat(names, ", ") or "none found"))
  -- what is really drawn, to catch a "!" that stays when it shouldn't
  local names = { mine = "yours", group = "your group's" }
  for i = 1, 40 do
    local unit = "nameplate" .. i
    local same = UnitIsUnit and UnitIsUnit(unit, "target")
    if not secret(same) and same then
      local mark = active[unit]
      local read, now = pcall(questUnit, unit)
      print("  Drawn on its nameplate: " .. (mark and names[mark.kind] or "nothing")
        .. "   Reading the nameplate now: " .. (not read and "error" or names[now] or "not marked"))
    end
  end
  local used, left = {}, 0
  for _, mark in pairs(active) do used[mark] = true end
  for _, mark in pairs(marks) do
    if not used[mark] and mark.kind then left = left + 1 end
  end
  print("  Leftover marks: " .. left)
  local fine, kind = pcall(questUnit, "target")
  creatures.target = nil
  print("  Result: " .. (not fine and "error" or kind == "mine" and "yours" or kind == "group" and "your group's" or "not marked"))
end

SLASH_QUESTHIGHLIGHT1 = "/qh"
SlashCmdList.QUESTHIGHLIGHT = function(msg)
  if (msg or ""):lower():match("^%s*dungeons?%s*$") then
    QuestHighlightDB.dungeons = QuestHighlightDB.dungeons == false
    updateAll()
    say("quest mob markers in dungeons and raids: " .. (QuestHighlightDB.dungeons and "on" or "off"))
    return
  end
  if (msg or ""):lower():match("^%s*check%s*$") then return check() end
  if (msg or ""):lower():match("^%s*icons?%s*$") then
    QuestHighlightDB.bangWithQuestie = not QuestHighlightDB.bangWithQuestie
    updateAll()
    refreshPanel()
    say("\"!\" when Questie also marks the mob: " .. (QuestHighlightDB.bangWithQuestie and "on" or "off"))
    return
  end
  if (msg or ""):lower():match("^%s*options?%s*$") then return openPanel() end
  if InCombatLockdown() then say("try again after combat.") return end
  QuestHighlightDB.enabled = not QuestHighlightDB.enabled
  if QuestHighlightDB.enabled then applySettings() else restoreSettings() end
  updateAll()
  updateBags()
  updateButton()
  say(QuestHighlightDB.enabled and "on" or "off. Restart the game to clear the quest object sparkles.")
end
