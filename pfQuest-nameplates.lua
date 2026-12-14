if PFQUESTTURTLE_CLASSICAPI_MISSING then return end
-- Quest icons on nameplates: a sword for creatures to kill, a bag for creatures
-- that drop a needed item. Creatures are recognised by ID, so shortened names
-- and different creatures sharing a name don't matter.
local ICON_SIZE = 16
local SWORD_ICON = "Interface\\AddOns\\pfQuest-turtle\\img\\slay"
local BAG_ICON = "Interface\\AddOns\\pfQuest-turtle\\img\\loot"
local MAX_PLATE_TOKENS = 200

local questCreatures = {} -- creature ID -> icon
local plates = {}         -- "nameplateN" -> nameplate frame
local icons = {}          -- "nameplateN" -> icon frame
local unusedIcons = {}
local iconCount = 0
local active = false
local scanGeneration = 0

local function Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpfQuest-turtle:|r " .. text)
end

local function PlaceIcon(icon)
    local size = ICON_SIZE * (tonumber(pfQuest_config["nameplateScale"]) or 1)
    icon:SetWidth(size)
    icon:SetHeight(size)
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", tonumber(pfQuest_config["nameplateX"]) or -20, tonumber(pfQuest_config["nameplateY"]) or -8)
end

local function ReleaseIcon(unit)
    local icon = icons[unit]
    if not icon then return end
    icons[unit] = nil
    icon:Hide()
    table.insert(unusedIcons, icon)
end

local function GetCreatureIcon(unit)
    -- A tamed creature keeps its ID
    if UnitPlayerControlled(unit) then return nil end
    local id = UnitCreatureID(unit)
    return id and questCreatures[id]
end

local function UpdatePlate(unit)
    local plate = plates[unit]
    local texture = plate and GetCreatureIcon(unit)
    if not texture then
        ReleaseIcon(unit)
        return
    end

    local icon = icons[unit]
    if not icon then
        icon = table.remove(unusedIcons)
        if not icon then
            icon = CreateFrame("Frame")
            icon.Icon = icon:CreateTexture(nil, "ARTWORK")
            icon.Icon:SetAllPoints(icon)
            iconCount = iconCount + 1
        end
        icons[unit] = icon
        icon:SetParent(plate)
        -- Quest decorations belong below ordinary windows and dropdown menus.
        icon:SetFrameStrata("BACKGROUND")
        icon:SetFrameLevel(plate:GetFrameLevel() + 5)
        icon:EnableMouse(false)
        PlaceIcon(icon)
    end
    icon.Icon:SetTexture(texture)

    -- World-space nameplates can render over a windowed world map even when
    -- their icons use a lower frame level.
    if WorldMapFrame and WorldMapFrame:IsShown() then
        icon:Hide()
    else
        icon:Show()
    end
end

local function UpdateAllPlates()
    for unit in pairs(plates) do UpdatePlate(unit) end
end

local function RemovePlate(unit)
    plates[unit] = nil
    ReleaseIcon(unit)
end

local function AddPlate(unit, isRetry)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    ReleaseIcon(unit)
    plates[unit] = plate
    if plate then
        UpdatePlate(unit)
    elseif not isRetry then
        C_Timer.After(0.2, function()
            if active and not plates[unit] and UnitExists(unit) then AddPlate(unit, true) end
        end)
    end
end

-- The events report every change; this covers plates that were there before we
-- listened.
local function SyncPlates()
    for index = 1, MAX_PLATE_TOKENS do
        local unit = "nameplate" .. index
        if UnitExists(unit) then
            AddPlate(unit)
        elseif plates[unit] then
            RemovePlate(unit)
        end
    end
end

-- As on the map, an unknown or zero chance is not filtered out: those are
-- often scripted drops.
local function MeetsDropThreshold(chance)
    chance = tonumber(chance) or 0
    return chance <= 0 or chance >= (tonumber(pfQuest_config["mindropchance"]) or 0)
end

-- Finds the creatures that unfinished objectives need. Returns the number of
-- quest-log rows whose quest ID isn't known yet.
local function ScanQuestObjectives()
    scanGeneration = scanGeneration + 1
    if not active or not pfQuestHearthDB then return 0 end

    local generation = scanGeneration
    local creatures = {}
    local quests = {}
    local pending, unresolvedRows = 0, 0
    for _, quest in ipairs((pfDatabase:GetQuestLogRows())) do
        if not quest.complete and not quest.id then
            unresolvedRows = unresolvedRows + 1
        elseif not quest.complete then
            local objectives = {}
            for i = 1, tonumber(GetNumQuestLeaderBoards(quest.row)) or 0 do
                local objective = pfDatabase:GetQuestLogObjective(i, quest.row)
                if objective and not objective.done and objective.current < objective.total then
                    table.insert(objectives, objective)
                    -- The game's own ID, in case the database lacks the creature
                    if objective.kind == "U" and objective.id then creatures[objective.id] = SWORD_ICON end
                end
            end
            if table.getn(objectives) > 0 then
                quests[quest.id] = objectives
                pending = pending + 1
            end
        end
    end

    -- Swap the finished list in, so icons don't blink while it is being built
    local function Finish()
        questCreatures = creatures
        UpdateAllPlates()
    end
    if pending == 0 then Finish() end

    for questID, questObjectives in pairs(quests) do
        local objectives = questObjectives
        pfQuestHearthDB:GetQuestObjectiveSummaryAsync(questID, function(targets, err)
            if generation ~= scanGeneration then return end
            for _, target in ipairs(not err and targets or {}) do
                local id = target.targetKind == "U" and target.phase == "obj" and tonumber(target.targetID)
                if id then
                    for _, objective in ipairs(objectives) do
                        if pfDatabase:ObjectiveMatchesTarget(objective, target) then
                            if target.originKind ~= "I" then
                                creatures[id] = SWORD_ICON
                            elseif not creatures[id] and MeetsDropThreshold(target.chance) then
                                creatures[id] = BAG_ICON
                            end
                        end
                    end
                end
            end
            pending = pending - 1
            if pending == 0 then Finish() end
        end)
    end
    return unresolvedRows
end

local objectiveScan = CreateFrame("Frame")
objectiveScan:Hide()
objectiveScan:SetScript("OnUpdate", function()
    this.elapsed = this.elapsed + arg1
    if this.elapsed < 0.5 then return end
    this.elapsed = 0
    -- The core deliberately waits for the login quest-log burst to settle.
    -- Do not resolve the same rows ahead of that scan or while its queue
    -- is draining; reuse the canonical IDs once the core is ready.
    if not pfDatabase or not pfDatabase.localized
        or (pfQuest.lock and pfQuest.lock > GetTime())
        or (pfQuest.queueCount or 0) > 0 or pfQuest.updateQuestLog then
        return
    end
    this.attempts = this.attempts + 1
    -- Retry only while rows remain without an ID
    if ScanQuestObjectives() == 0 or this.attempts >= 20 then this:Hide() end
end)

local function QueueObjectiveScan()
    if not active or objectiveScan:IsShown() then return end
    objectiveScan.elapsed = 0
    objectiveScan.attempts = 0
    objectiveScan:Show()
end

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function()
    if event == "NAME_PLATE_UNIT_ADDED" then
        AddPlate(arg1)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        RemovePlate(arg1)
    elseif event == "PLAYER_ENTERING_WORLD" then
        SyncPlates()
        QueueObjectiveScan()
    else
        QueueObjectiveScan()
    end
end)

-- Starts or stops everything after the setting changed
local function ApplyNameplateSetting()
    local enabled = pfQuest_config["nameplatesEnabled"] == "1"
    if enabled == active then return end
    active = enabled

    if enabled then
        eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        eventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
        eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
        SyncPlates()
        QueueObjectiveScan()
    else
        eventFrame:UnregisterAllEvents()
        objectiveScan:Hide()
        scanGeneration = scanGeneration + 1
        for index = 1, MAX_PLATE_TOKENS do RemovePlate("nameplate" .. index) end
    end
end

if WorldMapFrame then
    local previousOnShow = WorldMapFrame:GetScript("OnShow")
    WorldMapFrame:SetScript("OnShow", function()
        if previousOnShow then previousOnShow() end
        for _, icon in pairs(icons) do icon:Hide() end
    end)
    local previousOnHide = WorldMapFrame:GetScript("OnHide")
    WorldMapFrame:SetScript("OnHide", function()
        if previousOnHide then previousOnHide() end
        for _, icon in pairs(icons) do icon:Show() end
    end)
end

local function ExtendPfQuestConfig()
    local found = false
    for _, entry in pairs(pfQuest_defconfig) do
        if entry.config == "nameplatesEnabled" then
            found = true
            break
        end
    end

    if not found then
        table.insert(pfQuest_defconfig, { text = "Nameplate Quest Icons", type = "header", page = "questing" })
        table.insert(pfQuest_defconfig, { text = "Show Quest Icons on Nameplates", default = "1", type = "checkbox", config = "nameplatesEnabled" })
        table.insert(pfQuest_defconfig, { text = "Icon Scale", default = "1", type = "text", config = "nameplateScale" })
        table.insert(pfQuest_defconfig, { text = "Icon X Position", default = "-20", type = "text", config = "nameplateX" })
        table.insert(pfQuest_defconfig, { text = "Icon Y Position", default = "-8", type = "text", config = "nameplateY" })
    end

    pfQuest_config["nameplatesEnabled"] = pfQuest_config["nameplatesEnabled"] or "1"
    pfQuest_config["nameplateScale"] = pfQuest_config["nameplateScale"] or "1"
    pfQuest_config["nameplateX"] = pfQuest_config["nameplateX"] or "-20"
    pfQuest_config["nameplateY"] = pfQuest_config["nameplateY"] or "-8"
end

local function HookConfigWindow()
    if pfQuestConfig then
        local originalOnHide = pfQuestConfig:GetScript("OnHide")
        pfQuestConfig:SetScript("OnHide", function()
            if originalOnHide then
                originalOnHide()
            end
            for _, icon in pairs(icons) do PlaceIcon(icon) end
            ApplyNameplateSetting()
            QueueObjectiveScan() -- the minimum drop chance may have changed
        end)
        pfQuestConfig.onToggle["nameplatesEnabled"] = ApplyNameplateSetting
    end
end

local initialized = false
local function InitializeNameplates()
    if initialized or not pfQuest_defconfig or not pfQuest_config then return end
    initialized = true
    ExtendPfQuestConfig()
    HookConfigWindow()
    ApplyNameplateSetting()
end
local configExtenderFrame = CreateFrame("Frame")
configExtenderFrame:RegisterEvent("VARIABLES_LOADED")
configExtenderFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
configExtenderFrame:SetScript("OnEvent", InitializeNameplates)
InitializeNameplates()

SLASH_PFQUESTNP1 = "/pfqnp"
SlashCmdList["PFQUESTNP"] = function(msg)
    if msg == "debug" then
        Print("nameplate icons are " .. (active and "on" or "off"))
        local count = 0
        for id, texture in pairs(questCreatures) do
            count = count + 1
            local name = pfDB["units"]["loc"] and pfDB["units"]["loc"][id]
            DEFAULT_CHAT_FRAME:AddMessage("  " .. (name and name .. " " or "") .. "#" .. id .. " - "
                .. (texture == SWORD_ICON and "KILL" or "LOOT"))
        end
        local plateCount, shown = 0, 0
        for _ in pairs(plates) do plateCount = plateCount + 1 end
        for _ in pairs(icons) do shown = shown + 1 end
        Print(count .. " quest creatures, " .. plateCount .. " nameplates, " .. shown .. " icons (" .. iconCount .. " created)")
    elseif msg == "scan" then
        SyncPlates()
        ScanQuestObjectives()
        Print("scanned the quest log. /pfqnp debug shows the result.")
    elseif msg == "inspect" then
        local unit = UnitExists("mouseover") and "mouseover" or UnitExists("target") and "target"
        if not unit then
            Print("point at a creature, or target it, then use /pfqnp inspect")
            return
        end
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        local known = false
        for _, frame in pairs(plates) do
            if plate and frame == plate then known = true end
        end
        Print((UnitName(unit) or UNKNOWN) .. " #" .. tostring(UnitCreatureID(unit))
            .. ": needed=" .. tostring(GetCreatureIcon(unit) ~= nil)
            .. ", has a nameplate=" .. tostring(plate ~= nil)
            .. ", nameplate tracked=" .. tostring(known))
    elseif msg == "on" or msg == "off" then
        pfQuest_config["nameplatesEnabled"] = msg == "on" and "1" or "0"
        ApplyNameplateSetting()
        Print("nameplate icons " .. (msg == "on" and "enabled" or "disabled"))
    else
        Print("nameplate icon commands: |cffffcc00/pfqnp on|r, |cffffcc00off|r, |cffffcc00debug|r, |cffffcc00scan|r, |cffffcc00inspect|r (point at a creature first)")
        Print("icon size and position are in the pfQuest settings")
    end
end
