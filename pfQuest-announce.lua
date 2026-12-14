if PFQUESTTURTLE_CLASSICAPI_MISSING then return end
local objectiveState = {}

-- Finds the quest and objective behind a progress message, for example
-- "Young Stranglethorn Tiger slain: 3/10". An unfinished objective is preferred,
-- in case two quests ask for the same thing.
local function FindQuestForObjective(objectiveName)
    objectiveName = string.lower(objectiveName)
    local best, bestQuest, bestScore

    for _, quest in ipairs((pfDatabase:GetQuestLogRows())) do
        for i = 1, tonumber(GetNumQuestLeaderBoards(quest.row)) or 0 do
            local objective = pfDatabase:GetQuestLogObjective(i, quest.row)
            local name = objective and string.lower(objective.name)
            local score
            if name == objectiveName then
                score = 3
            elseif name and string.find(name, objectiveName, 1, true) then
                score = 1
            end
            if score and not objective.done then score = score + 1 end
            if score and (not bestScore or score > bestScore) then
                best, bestQuest, bestScore = objective, quest, score
            end
        end
    end

    return bestQuest, best
end

local function GetQuestLink(quest)
    if not quest.id or pfQuest_config["questlinks"] ~= "1" then return quest.title end
    return "|cffffff00|Hquest:" .. quest.id .. ":" .. (tonumber(quest.level) or 0) .. "|h[" .. quest.title .. "]|h|r"
end

local function BuildItemLink(itemId)
    local itemName, _, itemQuality = GetItemInfo(itemId)
    if not itemName then return nil end

    local _, _, _, itemColor = GetItemQualityColor(itemQuality or 1)
    return (itemColor or "|cffffffff") .. "|Hitem:" .. itemId .. pfQuestCompat.itemsuffix .. "|h[" .. itemName .. "]|h|r"
end

local pendingAnnounces = {}
local announceDelayFrame = CreateFrame("Frame")
announceDelayFrame:SetScript("OnUpdate", function()
    if table.getn(pendingAnnounces) == 0 then return end

    local elapsed = arg1 or 0
    local i = 1
    while i <= table.getn(pendingAnnounces) do
        local entry = pendingAnnounces[i]
        entry.timer = entry.timer - elapsed

        if entry.timer <= 0 then
            entry.fn()
            table.remove(pendingAnnounces, i)
        else
            i = i + 1
        end
    end
end)

local function ScheduleAnnounce(delay, fn)
    table.insert(pendingAnnounces, {timer = delay, fn = fn})
end

local function OnQuestUpdate(message, previewOnly)
    if GetNumPartyMembers() == 0 and not previewOnly then
        return
    end

    if not message or type(message) ~= "string" then
        return
    end

    local _, _, itemName, numItems, numNeeded = string.find(message, "(.*):%s*([-%d]+)%s*/%s*([-%d]+)%s*$")

    if itemName and numItems and numNeeded then
        local iNumItems = tonumber(numItems)
        local iNumNeeded = tonumber(numNeeded)
        local stillNeeded = iNumNeeded - iNumItems

        if not objectiveState[itemName] then
            objectiveState[itemName] = {lastCount = 0, announced = false}
        end

        if objectiveState[itemName].lastCount == iNumItems then
            return
        end

        objectiveState[itemName].lastCount = iNumItems

        local quest, objective = FindQuestForObjective(itemName)
        local questDisplay = quest and GetQuestLink(quest)
        local itemId = objective and objective.kind == "I" and objective.id

        local isFinishing = false
        if stillNeeded < 1 then
            if pfQuest_config["announceFinished"] == "1" and not objectiveState[itemName].announced then
                objectiveState[itemName].announced = true
                isFinishing = true
            end
        else
            objectiveState[itemName].announced = false
        end

        if isFinishing or (stillNeeded >= 1 and pfQuest_config["announceRemaining"] == "1") then
            ScheduleAnnounce(0.3, function()
                local itemLink = itemId and BuildItemLink(itemId)

                local outMessage

                if isFinishing then
                    if pfQuest_config["announceShowItem"] == "1" and itemLink then
                        if questDisplay then
                            outMessage = "Finished " .. itemLink .. " for " .. questDisplay .. "."
                        else
                            outMessage = "I have finished collecting " .. itemLink .. "."
                        end
                    else
                        if questDisplay then
                            outMessage = "Finished " .. itemName .. " for " .. questDisplay .. "."
                        else
                            outMessage = "I have finished " .. itemName .. "."
                        end
                    end
                else
                    local displayItem = itemLink or itemName

                    if questDisplay then
                        outMessage = "" .. displayItem .. " for " .. questDisplay .. " (" .. stillNeeded .. " left)"
                    else
                        outMessage = "" .. displayItem .. " (" .. stillNeeded .. " left)"
                    end
                end

                if outMessage and outMessage ~= "" then
                    if previewOnly then
                        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffcc[Announce preview]|r " .. outMessage)
                    else
                        SendChatMessage(outMessage, "PARTY")
                    end
                end
            end)
        end
    end
end

local questAnnounceFrame = CreateFrame("Frame", "pfQuestTurtleAnnounce")
questAnnounceFrame:RegisterEvent("UI_INFO_MESSAGE")
questAnnounceFrame:SetScript("OnEvent", function()
    if event == "UI_INFO_MESSAGE" and arg1 then
        OnQuestUpdate(arg1)
    end
end)

local function ExtendPfQuestConfig()
    if not pfQuest_defconfig or not pfQuestConfig then
        return false
    end

    local found = false
    for _, entry in pairs(pfQuest_defconfig) do
        if entry.config == "announceFinished" then
            found = true
            break
        end
    end

    if found then
        return true
    end

    table.insert(pfQuest_defconfig, { text = "Quest Announcements", type = "header", page = "automation" })
    table.insert(pfQuest_defconfig, { text = "Announce Finished Quest Objectives", default = "0", type = "checkbox", config = "announceFinished" })
    table.insert(pfQuest_defconfig, { text = "Announce Remaining Quest Objectives", default = "0", type = "checkbox", config = "announceRemaining" })
    table.insert(pfQuest_defconfig, { text = "Show Item Link in Finished Announcement", default = "1", type = "checkbox", config = "announceShowItem", needs = "announceFinished" })

    pfQuest_config["announceFinished"] = pfQuest_config["announceFinished"] or "0"
    pfQuest_config["announceRemaining"] = pfQuest_config["announceRemaining"] or "0"
    pfQuest_config["announceShowItem"] = pfQuest_config["announceShowItem"] or "1"

    return true
end

local configExtenderFrame = CreateFrame("Frame")
configExtenderFrame:RegisterEvent("VARIABLES_LOADED")
configExtenderFrame:SetScript("OnEvent", function()
    ExtendPfQuestConfig()
end)
if pfQuest_defconfig and pfQuest_config then ExtendPfQuestConfig() end

local function SetupAnnounceCommands()
    local currentHandler = SlashCmdList["PFDB"]

    SlashCmdList["PFDB"] = function(input, editbox)
        local commandlist = {}

        for word in string.gfind(input, "[^%s]+") do
            table.insert(commandlist, word)
        end

        local arg1local = commandlist[1] and string.lower(commandlist[1])
        local arg2local = commandlist[2] and string.lower(commandlist[2])
        local arg3local = commandlist[3] and string.lower(commandlist[3])

        if arg1local == "announce" then
            if arg2local == "finished" then
                if arg3local == "on" then
                    pfQuest_config["announceFinished"] = "1"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Finished quest announcements enabled")
                    return
                elseif arg3local == "off" then
                    pfQuest_config["announceFinished"] = "0"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Finished quest announcements disabled")
                    return
                end
            elseif arg2local == "remaining" then
                if arg3local == "on" then
                    pfQuest_config["announceRemaining"] = "1"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Remaining quest announcements enabled")
                    return
                elseif arg3local == "off" then
                    pfQuest_config["announceRemaining"] = "0"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Remaining quest announcements disabled")
                    return
                end
            elseif arg2local == "item" then
                if arg3local == "on" then
                    pfQuest_config["announceShowItem"] = "1"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Item links in announcements enabled")
                    return
                elseif arg3local == "off" then
                    pfQuest_config["announceShowItem"] = "0"
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Item links in announcements disabled")
                    return
                end
            elseif arg2local == "test" then
                local _, _, fakeMessage = string.find(input, "test%s+(.+)$")
                if fakeMessage then
                    OnQuestUpdate(fakeMessage, true)
                else
                    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: Usage: /pfdb announce test ItemName: 3/10")
                end
                return
            elseif not arg2local then
                DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r Announce commands:")
                DEFAULT_CHAT_FRAME:AddMessage("  /pfdb announce finished on|off")
                DEFAULT_CHAT_FRAME:AddMessage("  /pfdb announce remaining on|off")
                DEFAULT_CHAT_FRAME:AddMessage("  /pfdb announce item on|off")
                DEFAULT_CHAT_FRAME:AddMessage("  /pfdb announce test <ItemName>: <cur>/<total> - preview a progress popup, never sent to party")
                return
            end
        end

        if currentHandler then
            currentHandler(input, editbox)
        end
    end
end

local commandSetupFrame = CreateFrame("Frame")
commandSetupFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
commandSetupFrame:SetScript("OnEvent", function()
    local timer = 0
    this:SetScript("OnUpdate", function()
        timer = timer + 1
        if timer > 60 then
            SetupAnnounceCommands()
            this:SetScript("OnUpdate", nil)
            this:UnregisterAllEvents()
        end
    end)
end)

table.insert(pfQuestConfig.debugCommands, { "/db announce test <item>: 3/10", "Preview a progress message" })
