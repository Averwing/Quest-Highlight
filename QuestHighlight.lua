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
  bubble:SetSize(128, 64)
  bubble:Hide()
  local back = bubble:CreateTexture(nil, "ARTWORK")
  back:SetTexture(ART .. "bubble")
  back:SetAllPoints(bubble)
  bubble.text = bubble:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  bubble.text:SetPoint("CENTER", bubble, "CENTER", 0, 8)
  bubble.text:SetTextColor(0, 0, 0)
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
-- preview: the pretend mob on the settings page. Its pictures must stay at the window's own level,
-- because the level used on nameplates is behind the window.
local function createMark(frame, preview)
  local raise = preview and function(part) return part end or bringForward
  return { frame = frame, preview = preview, parts = {
    bang = raise(createBang(frame)), arrows = raise(createArrows(frame)), count = raise(createCount(frame)),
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
  for _, name in ipairs({ "bang", "arrows" }) do
    mark.parts[name]:ClearAllPoints()
    mark.parts[name]:SetPoint("BOTTOM", top, "TOP", 0, lift)
  end
  mark.countAlone = nil -- placeCount puts it back
end

-- The kill count sits beside the "!" or arrows, or in the middle when neither is shown.
local function placeCount(mark, alone)
  if mark.countAlone == alone then return end
  mark.countAlone = alone
  local part, top, lift = mark.parts.count, mark.top or mark.frame, mark.lift or 2
  part:ClearAllPoints()
  part.text:ClearAllPoints()
  if alone then
    part:SetPoint("BOTTOM", top, "TOP", 0, lift)
    part.text:SetPoint("CENTER", part, "CENTER", 0, 0)
  else
    part:SetPoint("BOTTOMLEFT", top, "TOP", 18, lift + 8)
    part.text:SetPoint("LEFT", part, "LEFT", 0, 0)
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
  if kind then placeCount(mark, not (mark.parts.bang:IsShown() or mark.parts.arrows:IsShown())) end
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

-- Glimmer the firefly. Each picture in Art holds her four poses. Her tail is a separate white picture,
-- so it can glow in the player's highlight color.
local POSES = { point = 0, cheer = 1, wave = 2, sleep = 3 }
local LINES = {
  done = { "We make a great team!", "I lit it, you hit it!", "Another one glows in the books!", "High four! Wait, let me count my hands." },
  poke = { "Ooh! That one! Right there!", "Hee hee! That tickles my tail.", "I never lose my keys. I AM the light.",
    "Pick a color! I look good in all of them.", "Quest mobs can't hide from me. I've tried to let them.",
    "My satchel? Snacks. And one quest. Mostly snacks.", "A bee once asked for directions. I said, follow me!",
    "If it glows, it goes!" },
  asleep = { "Zzz... five more minutes...", "Zzz... lights out... zzz...", "Zzz... wake me when there's a quest..." },
  hello = { "Hi! I'm Glimmer. I light up the mobs you need for your quests!" },
}
local HOLIDAYS = {
  { key = "newyear", name = "New Year", art = "NewYear",
    hello = { "Happy New Year! I stayed lit until midnight!", "New year, new quests! Happy New Year!" },
    done = { "First of many this year!", "Three... two... one... DONE!" },
    poke = { "My resolution? Glow more.", "I was the one who dropped the ball. Sorry!", "Confetti in my wings. Worth it." } },
  { key = "winter", name = "Winter Veil", art = "Winter",
    hello = { "Merry Winter Veil! I'm helping with the lights.", "Happy holidays! May your days be bright!" },
    done = { "Wrapped up with a bow!", "That one goes on the nice list!" },
    poke = { "Red nose? I have a whole glowing tail.", "I'm not a tree light! Well, maybe just tonight.", "Cocoa! Careful, my wings fog up." } },
  { key = "lunar", name = "Lunar New Year", art = "Lunar",
    hello = { "Happy Lunar New Year! It's the Year of the %s!", "Gong xi fa cai! Wishing you good fortune!", "Gung hay fat choy! The lanterns are my cousins." },
    done = { "Good fortune AND good aim!", "What a lucky start!" },
    poke = { "Lantern Festival? That's my family reunion!", "A red envelope! It's the perfect size for my satchel.", "Dumplings first. Then quests." } },
  { key = "love", name = "Valentine's Day", art = "Hearts",
    hello = { "Happy Valentine's Day! You light me up!", "Love is in the air. So am I!" },
    done = { "I love it when a quest comes together!", "You stole the show. And my heart!" },
    poke = { "Be my Valen-shine?", "My heart's all aglow. Oh wait, that's my tail.", "Roses are red, my tail's... what did you pick?" } },
  { key = "lucky", name = "St. Patrick's Day", art = "Lucky",
    hello = { "Happy St. Patrick's Day! Lucky you, lucky me!", "Top of the morning! Top hat, too!" },
    done = { "Luck had nothing to do with it!", "That's gold at the end of the rainbow!" },
    poke = { "I found a four-leaf clover. I ate it. Oops.", "Follow my light to the pot of gold!", "Don't pinch me! I'm wearing the hat." } },
  { key = "easter", name = "Easter", art = "Easter",
    hello = { "Happy Easter! I can light up eggs, too!", "Hoppy Easter! Do my ears look real?" },
    done = { "Egg-cellent work!", "All the quests in one basket!" },
    poke = { "I hid the eggs. Then I glowed next to them. Oops.", "Hop, hop, flutter, hop!", "Chocolate melts near my tail. I've learned to eat fast." } },
  { key = "children", name = "Children's Week", art = "Beanie",
    hello = { "It's Children's Week! My hat can fly, too!", "Happy Children's Week! Let's go on an adventure!" },
    done = { "Gold star for you!", "Yay! Ice cream time!" },
    poke = { "Wheee! Extra propeller!", "I'm not afraid of the dark. I'm a night light!", "Can we go again? Can we? Can we?" } },
  { key = "summer", name = "Midsummer", art = "Flowers",
    hello = { "Happy Midsummer! Firefly season is MY season!", "Warm nights, bright lights. Happy Midsummer!" },
    done = { "Hot, hot, hot!", "You're on fire! In a good way!" },
    poke = { "Please don't put me in a jar.", "A bee keeps landing on my hat.", "Shortest night of the year. I get to sleep in!" } },
  { key = "pirate", name = "Pirates' Day", art = "Pirate",
    hello = { "Ahoy! Captain Glimmer, lighting the way!", "Arrr! Follow me tail to treasure!" },
    done = { "That be treasure, matey!", "Another one walks the plank!" },
    poke = { "X marks the spot. So do I!", "I be a lighthouse with wings. Arrr!", "Shiver me antennae!" } },
  { key = "brew", name = "Brewfest", art = "Brewer",
    hello = { "Happy Brewfest! Cheers from me!", "Happy Brewfest! I brought root beer!" },
    done = { "A toast to you!", "Cheers! Quest's on the house!" },
    poke = { "I only wobble because I'm flying.", "This feather isn't from Zippy. I asked!", "One root beer, extra fizz!" } },
  { key = "hallow", name = "Hallow's End", art = "Witch",
    hello = { "Happy Hallow's End! Boo! Did I scare you?", "Trick or treat! I brought my own lantern!" },
    done = { "Frightfully good work!", "You were spook-tacular!" },
    poke = { "I don't need a broom. I've got wings!", "Something's glowing behind me! Oh. It's me.", "Pumpkins and I have the same job tonight." } },
  { key = "harvest", name = "Pilgrim's Bounty", art = "Harvest",
    hello = { "Happy Thanksgiving! I'm thankful for you!", "Happy Pilgrim's Bounty! Save me some pie!" },
    done = { "That deserves seconds!", "I'm thankful we got that one done!" },
    poke = { "It's a pumpkin. On my head. Fashion!", "I ate so much I can hardly fly.", "Pie is a quest item. Trust me." } },
}
local byKey = {}
for _, h in ipairs(HOLIDAYS) do byKey[h.key] = h end

-- First day of the Lunar New Year, as month * 100 + day.
local LUNAR = { [2027] = 206, [2028] = 126, [2029] = 213, [2030] = 203, [2031] = 123, [2032] = 211, [2033] = 131,
  [2034] = 219, [2035] = 208, [2036] = 128, [2037] = 215, [2038] = 204, [2039] = 124, [2040] = 212 }
local ANIMALS = { "Rat", "Ox", "Tiger", "Rabbit", "Dragon", "Snake", "Horse", "Goat", "Monkey", "Rooster", "Dog", "Pig" }

local function noon(y, m, d) return time({ year = y, month = m, day = d, hour = 12 }) end
local function yearDay(y, m, d) return tonumber(date("%j", noon(y, m, d))) end
local function weekday(y, m, d) return tonumber(date("%w", noon(y, m, d))) end -- 0 is Sunday
local function easterDay(y)
  local f = math.floor
  local a, b, c = y % 19, f(y / 100), y % 100
  local h = (19 * a + b - f(b / 4) - f((b - f((b + 8) / 25) + 1) / 3) + 15) % 30
  local l = (32 + 2 * (b % 4) + 2 * f(c / 4) - h - c % 4) % 7
  local n = h + l - 7 * f((a + 11 * h + 22 * l) / 451) + 114
  return yearDay(y, f(n / 31), n % 31 + 1)
end

-- The holiday on a date, or nil. Where two meet, the first one here wins.
local function holidayOn(y, m, d)
  local md, day = m * 100 + d, yearDay(y, m, d)
  if md == 1231 or md <= 102 then return byKey.newyear end
  if md >= 1215 then return byKey.winter end
  local moon = LUNAR[y] and yearDay(y, math.floor(LUNAR[y] / 100), LUNAR[y] % 100)
  if moon and (day == moon - 1 or day == moon) then return byKey.lunar end
  if md >= 212 and md <= 214 then return byKey.love end
  if moon and day > moon and day <= moon + 14 then return byKey.lunar end
  if md >= 315 and md <= 317 then return byKey.lucky end
  local egg = easterDay(y)
  if day >= egg - 2 and day <= egg + 1 then return byKey.easter end
  if md >= 501 and md <= 507 then return byKey.children end
  if md >= 621 and md <= 704 then return byKey.summer end
  if md == 919 then return byKey.pirate end
  if m == 10 then -- Thanksgiving in Canada: the second Monday, with its weekend
    local monday = 8 + (1 - weekday(y, 10, 1)) % 7
    if d >= monday - 2 and d <= monday then return byKey.harvest end
  end
  if md >= 920 and md <= 1005 then return byKey.brew end
  if md >= 1018 and md <= 1101 then return byKey.hallow end
  if m == 11 then -- and in the United States: the fourth Thursday
    local thursday = 22 + (4 - weekday(y, 11, 1)) % 7
    if d >= thursday - 3 and d <= thursday + 3 then return byKey.harvest end
  end
end

local trying -- a costume being tried on with /qh costume
local function costume()
  if trying then return trying end
  if not QuestHighlightDB.costumes then return end
  return holidayOn(tonumber(date("%Y")), tonumber(date("%m")), tonumber(date("%d")))
end

local lastLine
local function glimmerLine(about)
  local h = costume()
  local list = {}
  for _, line in ipairs(h and h[about] or {}) do list[#list + 1] = line end
  -- on a holiday she still says some of her usual things when clicked
  if not h or about == "poke" or not h[about] then
    for _, line in ipairs(LINES[about]) do list[#list + 1] = line end
  end
  local line
  repeat line = list[math.random(#list)] until line ~= lastLine or #list == 1
  lastLine = line
  return (line:gsub("%%s", ANIMALS[(tonumber(date("%Y")) - 4) % 12 + 1]))
end

local glimmers = {}
local function dressGlimmer(g)
  local h = costume()
  local pose = type(g.pose) == "function" and g.pose() or g.pose
  local cell = POSES[pose]
  local left, right, top = (cell % 2) / 2, (cell % 2) / 2 + 0.5, math.floor(cell / 2) / 2
  if g.flip and pose ~= "sleep" then left, right = right, left end
  g.tail:SetTexture(ART .. (h and "GlimmerTailHat" or "GlimmerTail"))
  g.body:SetTexture(ART .. "Glimmer" .. (h and h.art or ""))
  g.tail:SetTexCoord(left, right, top, top + 0.5)
  g.body:SetTexCoord(left, right, top, top + 0.5)
  local c = currentColor("mine")
  if pose == "sleep" then g.tail:SetVertexColor(0.45, 0.43, 0.5) else g.tail:SetVertexColor(c[3], c[4], c[5]) end
end

-- pose: a name from POSES, or a function that returns one
local function createGlimmer(parent, size, pose, flip)
  local g = CreateFrame("Frame", nil, parent)
  g:SetSize(size, size)
  g.pose, g.flip = pose, flip
  g.tail = g:CreateTexture(nil, "ARTWORK", nil, 1)
  g.body = g:CreateTexture(nil, "ARTWORK", nil, 2)
  g.tail:SetAllPoints(g)
  g.body:SetAllPoints(g)
  g:SetScript("OnShow", dressGlimmer)
  dressGlimmer(g)
  glimmers[#glimmers + 1] = g
  return g
end

local function createSpeech(parent, width, height)
  local box = CreateFrame("Frame", nil, parent)
  box:SetSize(width, height)
  local edge = box:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints(box)
  edge:SetColorTexture(0.8, 0.62, 0.15, 1)
  local back = box:CreateTexture(nil, "BORDER")
  back:SetPoint("TOPLEFT", 1, -1)
  back:SetPoint("BOTTOMRIGHT", -1, 1)
  back:SetColorTexture(0.08, 0.07, 0.12, 1)
  box.text = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  box.text:SetPoint("TOPLEFT", 10, -6)
  box.text:SetPoint("BOTTOMRIGHT", -10, 6)
  return box
end

local helperRefresh = function() end -- set by the settings page
local function refreshGlimmer()
  for _, g in ipairs(glimmers) do dressGlimmer(g) end
  helperRefresh()
end

-- Her own little window, for her first hello and for holidays.
-- left and right are the two buttons: { label, what to do }; without them it's Thanks! and Settings.
local toast
local THANKS = { "Thanks!" }
local SETTINGS_BUTTON = { "Settings", function() SlashCmdList.QUESTHIGHLIGHT("options") end }
local function showToast(words, seconds, pose, left, right)
  if not toast then
    toast = CreateFrame("Frame", "QuestHighlightGlimmer", UIParent)
    toast:SetSize(470, 130)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -150)
    toast:SetFrameStrata("HIGH")
    toast:EnableMouse(true)
    toast.glimmer = createGlimmer(toast, 130, "wave")
    toast.glimmer:SetPoint("LEFT", toast, "LEFT", 0, 0)
    toast.speech = createSpeech(toast, 330, 116)
    toast.speech:SetPoint("LEFT", toast.glimmer, "RIGHT", 4, 0)
    toast.speech.text:SetPoint("BOTTOMRIGHT", -10, 32)
    local function button(x)
      local b = CreateFrame("Button", nil, toast.speech, "UIPanelButtonTemplate")
      b:SetSize(110, 22)
      b:SetPoint("BOTTOM", toast.speech, "BOTTOM", x, 7)
      b:SetScript("OnClick", function() toast:Hide() if b.click then b.click() end end)
      return b
    end
    toast.left, toast.right = button(-60), button(60)
  end
  left, right = left or THANKS, right or SETTINGS_BUTTON
  toast.left:SetText(left[1])
  toast.left.click = left[2]
  toast.right:SetText(right[1])
  toast.right.click = right[2]
  toast.glimmer.pose = pose or "wave"
  toast.glimmer.flip = pose == "point" -- towards her words
  local turn = {} -- a newer message cancels this one's timer
  toast.turn = turn
  toast.speech.text:SetText(words)
  dressGlimmer(toast.glimmer)
  toast:Show()
  if seconds then
    C_Timer.After(seconds, function() if toast.turn == turn then toast:Hide() end end)
  end
end

-- Her first hello: a short tour, one thing at a time.
local TOUR = {
  { "wave", LINES.hello[1] .. "\n\nLook for the glow and the \"!\"." },
  { "point", "Quest objects sparkle on the ground, and quest items glow in your bags.\n\nWhen you finish a quest, I'll cheer!" },
  { "cheer", "Left-click my minimap button for colors and styles. Right-click it to turn the highlights on or off.\n\nIn a group? You can mark their mobs too!" },
}
local function glimmerHello(page)
  page = page or 1
  local pose, words = TOUR[page][1], TOUR[page][2]
  if page == #TOUR then return showToast(words, nil, pose) end
  showToast(words, nil, pose, { "Skip" }, { "Next (" .. page .. "/" .. #TOUR .. ")", function() glimmerHello(page + 1) end })
end

-- A little after login: her first hello, once ever, or a holiday wish, once a day.
local function glimmerLogin()
  local db = QuestHighlightDB
  if not db.glimmer or not db.enabled or InCombatLockdown() then return end
  local today, h = date("%Y-%m-%d"), costume()
  if not db.metGlimmer then
    db.metGlimmer = true
    db.greeted = today
    glimmerHello()
  elseif h and db.greeted ~= today then
    db.greeted = today
    showToast(glimmerLine("hello"), 12)
  end
end

-- /qh costume: the next costume each time, then back to today's own look.
local function tryCostume()
  local at = 0
  for i, h in ipairs(HOLIDAYS) do if h == trying then at = i end end
  trying = HOLIDAYS[at + 1]
  refreshGlimmer()
  if not trying then
    if toast then toast:Hide() end
    return say("that was the last costume. Glimmer is back to today's look.")
  end
  say(trying.name .. " costume (" .. at + 1 .. " of " .. #HOLIDAYS .. "). Type /qh costume for the next one.")
  showToast(glimmerLine("hello"), 12)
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
    banner:SetPoint("TOP", UIParent, "TOP", 0, -205)
    local head = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    head:SetPoint("TOP", banner, "TOP", 0, 0)
    head:SetText("Job's done!")
    banner.titles = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    banner.titles:SetPoint("TOP", head, "BOTTOM", 0, -6)
    banner.titles:SetWidth(560) -- very long names wrap onto a second line
    banner.glimmer = createGlimmer(banner, 100, "cheer")
    banner.glimmer:SetPoint("BOTTOM", head, "TOP", 0, 4) -- above the words, so she never covers them
    banner.line = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    banner.line:SetPoint("TOP", banner.titles, "BOTTOM", 0, -6)
    banner.fade = banner:CreateAnimationGroup()
    local fade = banner.fade:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetStartDelay(3)
    fade:SetDuration(0.8)
    banner.fade:SetScript("OnFinished", function() banner:Hide() end)
  end
  banner.titles:SetText(titles)
  banner.glimmer:SetShown(QuestHighlightDB.glimmer)
  banner.line:SetText(QuestHighlightDB.glimmer and glimmerLine("done") or "")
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
Version 1.1.2
- Fixed: Glimmer no longer covers the words when a job's done

Version 1.1.1
- New: Glimmer's hello is now a short tour of what the addon does
- Type /qh glimmer to see it again

Older versions are listed in CHANGELOG.md in the addon folder.]]

-- A pretend mob on the settings page, so each choice can be seen straight away.
local function createPreview(panel)
  local frame = CreateFrame("Frame", nil, panel)
  frame:SetSize(120, 30)
  frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 450, -430) -- leaves room above for the biggest size and its speech bubble
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetSize(120, 11)
  bar:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
  local red = bar:CreateTexture(nil, "ARTWORK")
  red:SetAllPoints(bar)
  red:SetColorTexture(0.75, 0.13, 0.1, 1)
  local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  name:SetPoint("BOTTOM", bar, "TOP", 0, 5)
  name:SetText("Quest mob")
  local mark = createMark(frame, true)
  useBar(mark, bar)
  return mark
end

local refreshPanel, openPanel = function() end, function() end
local updateButton
local function buildPanel()
  local panel = CreateFrame("Frame")
  local function text(font, x, y, value, width)
    local t = panel:CreateFontString(nil, "ARTWORK", font)
    t:SetPoint("TOPLEFT", x, y)
    t:SetWidth(width or 560)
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
    refreshGlimmer()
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
    b:SetSize(27, 27)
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
  box(14, -44, "Enable Quest Highlight", function() return QuestHighlightDB.enabled end,
    function() SlashCmdList.QUESTHIGHLIGHT("") end)
  box(14, -71, "Mark mobs in dungeons and raids", function() return QuestHighlightDB.dungeons ~= false end,
    function() SlashCmdList.QUESTHIGHLIGHT("dungeon") end)
  option(14, -98, "Show progress, like 3/8", "counts")
  option(14, -125, "Mark mobs my group needs (Beta)", "group")
  option(14, -152, "Glow on quest items in bags", "bags")
  option(310, -44, "Minimap button", "minimap", function() updateButton() end)
  option(310, -71, "Show \"Job's done!\" for finished quests", "doneText", function(on)
    if on then showBanner("Your quest's name") end
  end)
  option(310, -98, "Play a sound for finished quests", "doneSound", function(on)
    if on then PlaySoundFile(WORK_COMPLETE, "Master") end
  end)
  box(310, -152, "If you prefer, Questie markers instead", function() return not QuestHighlightDB.bangWithQuestie end,
    function()
      QuestHighlightDB.bangWithQuestie = not QuestHighlightDB.bangWithQuestie
      changed()
    end)
  option(310, -125, "Quest mobs call out \"Over here!\"", "callouts", function(on)
    if on then sayBubble(preview, CALLS[1]) else hideBubble(preview) end
  end)
  option(14, -179, "Show Glimmer the firefly", "glimmer", function() refreshGlimmer() end)
  option(310, -179, "Glimmer dresses up for holidays", "costumes", function() refreshGlimmer() end)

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

  text("GameFontHighlightSmall", 18, -264, "Group color: some quests may not show, mostly in dungeons, because the game hides their details.", 410)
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
  text("GameFontHighlight", 16, -322, CHANGELOG, 410) -- the preview sits to its right

  -- Glimmer points at the preview. Click her and she talks.
  local helper = CreateFrame("Button", nil, panel)
  helper:SetSize(110, 110)
  helper:SetPoint("TOPLEFT", 325, -462)
  local glimmer = createGlimmer(helper, 110, function() return QuestHighlightDB.enabled and "point" or "sleep" end, true)
  glimmer:SetPoint("CENTER", helper, "CENTER", 0, 0)
  local speech = createSpeech(helper, 296, 52)
  speech:SetPoint("RIGHT", helper, "LEFT", -6, 0)
  local function talk() speech.text:SetText(glimmerLine(QuestHighlightDB.enabled and "poke" or "asleep")) end
  helper:SetScript("OnClick", talk)
  helperRefresh = function()
    helper:SetShown(QuestHighlightDB.glimmer and true or false)
    if helper.on ~= QuestHighlightDB.enabled or helper.wearing ~= costume() then talk() end
    helper.on, helper.wearing = QuestHighlightDB.enabled, costume()
  end

  panel:SetScript("OnShow", function() talk() refresh() end)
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
      style = "glow", color = "gold", groupColor = "auto", size = 1, minimapAngle = 200, glimmer = true, costumes = true,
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
    if arg or arg2 then
      applySettings()
      C_Timer.After(8, glimmerLogin)
    end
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
  if (msg or ""):lower():match("^%s*costumes?%s*$") then return tryCostume() end
  if (msg or ""):lower():match("^%s*glimmer%s*$") then return glimmerHello() end
  if InCombatLockdown() then say("try again after combat.") return end
  QuestHighlightDB.enabled = not QuestHighlightDB.enabled
  if QuestHighlightDB.enabled then applySettings() else restoreSettings() end
  updateAll()
  updateBags()
  updateButton()
  say(QuestHighlightDB.enabled and "on" or "off. Restart the game to clear the quest object sparkles.")
end
