if PFQUESTTURTLE_CLASSICAPI_MISSING then return end
local function ExtendPfQuestConfig()
    -- Check if already added (prevents duplicates)
    for _, entry in pairs(pfQuest_defconfig) do
        if entry.config == "autoQuests" then
            return true
        end
    end

    table.insert(
        pfQuest_defconfig,
        {
            text = "Quest Log Automation",
            type = "header",
            page = "automation"
        }
    )

    table.insert(pfQuest_defconfig,
    {
        text = "Automatically accept and complete quests",
        default = "0",
        type = "checkbox",
        config = "autoQuests",
        note = "Also accepts every quest that a party member shares, and joins escorts they start. Hold Shift to do it yourself. Choosing a reward, paying gold and donating cloth are always left to you."
    })

    table.insert(pfQuest_defconfig,
    {
        text = "Skip accepting low level quests",
        default = "1",
        type = "checkbox",
        config = "autoQuestsSkipLowLevel",
        needs = "autoQuests"
    })

    if not pfQuest_config["autoQuests"] then
        pfQuest_config["autoQuests"] = "0"
    end

    if not pfQuest_config["autoQuestsSkipLowLevel"] then
        pfQuest_config["autoQuestsSkipLowLevel"] = "1"
    end

    -- an old setting that never did anything
    pfQuest_config["automateRuneclothDonations"] = nil

    return true
end

local configExtenderFrame = CreateFrame("Frame")
configExtenderFrame:RegisterEvent("VARIABLES_LOADED")
configExtenderFrame:SetScript("OnEvent", function()
    ExtendPfQuestConfig()
end)
if pfQuest_defconfig and pfQuest_config then ExtendPfQuestConfig() end

local questLogFrame = CreateFrame("Frame")
questLogFrame:RegisterEvent("QUEST_DETAIL")
questLogFrame:RegisterEvent('GOSSIP_SHOW')
questLogFrame:RegisterEvent('QUEST_COMPLETE')
questLogFrame:RegisterEvent('QUEST_GREETING')
questLogFrame:RegisterEvent('QUEST_PROGRESS')
questLogFrame:RegisterEvent('QUEST_FINISHED')
questLogFrame:RegisterEvent('QUEST_ACCEPT_CONFIRM')
questLogFrame:RegisterEvent('QUEST_DATA_LOAD_RESULT')

-- Diagnostic aid for the quest-dialog automation. Several talk-only quests
-- have been reported as not auto-completing despite passing static review of
-- IsQuestReady/SelectAutoQuestDialog; this prints what each selector
-- actually observes so a live report can include real telemetry instead of
-- guesswork. Opt-in and silent by default.
local hdbAutoDebugEnabled = false
local function DebugAuto(message)
    if not hdbAutoDebugEnabled then return end
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccHDB auto:|r " .. message)
end

SLASH_HDBAUTO1 = "/hdbauto"
SlashCmdList["HDBAUTO"] = function(message)
    message = string.lower(message or "")
    if message == "on" or (message == "" and not hdbAutoDebugEnabled) then
        hdbAutoDebugEnabled = true
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccHDB auto:|r ON")
    elseif message == "off" or message == "" then
        hdbAutoDebugEnabled = false
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccHDB auto:|r OFF")
    elseif message == "status" then
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccHDB auto:|r " .. (hdbAutoDebugEnabled and "ON" or "OFF"))
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccHDB auto:|r use /hdbauto on, /hdbauto off, or /hdbauto status")
    end
end

-- Selecting a quest changes the dialog asynchronously. Repeated right-clicks
-- can emit another greeting/gossip event before that transition completes.
-- Use a short debounce instead of persistent state: some Turtle dialogs do not
-- emit a follow-up event, which must never leave automation locked forever.
local interactionLockedUntil = 0
local rewardedCurrentDialog = false

local function BeginInteraction()
    local now = GetTime()
    if now < interactionLockedUntil then
        return false
    end
    interactionLockedUntil = now + 0.25
    return true
end

local function EndInteraction()
    interactionLockedUntil = 0
end

-- Rewarding a quest can reindex the whole quest log a frame later. Re-scan
-- once it settles so another quest from the same NPC is redrawn from its own
-- current completion state instead of the just-removed quest's old slot.
local postRewardRefresh = CreateFrame("Frame")
postRewardRefresh:Hide()
postRewardRefresh.elapsed = 0
postRewardRefresh:SetScript("OnUpdate", function()
    this.elapsed = this.elapsed + arg1
    if this.elapsed < 0.35 then
        return
    end

    if pfQuest and pfQuest.UpdateQuestlog then
        pfQuest:UpdateQuestlog()
        pfQuest.updateQuestLog = true
        -- Do not also force the complete available-quest-giver rescan here.
        -- A completed quest already gets the cheap, correctly-scoped refresh
        -- from quest.lua's own REMOVE handling (RefreshCompletedQuestGiversHDB),
        -- and skill/level unlocks already set this flag from their own events.
        -- Forcing it again on every automated turn-in queued an unfiltered
        -- HDB scan of every eligible quest giver (tens of thousands of rows)
        -- 0.35s after each reward, which reads as a hitch once auto-complete
        -- chains several turn-ins back to back.
    end
    if pfMap then
        pfMap.queue_update = GetTime()
    end

    -- One delayed pass is enough to remove the rewarded quest from the
    -- minimap. Without it, a marker could survive until an unrelated hover
    -- or map refresh when the World Map was closed during turn-in.
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then
        this:Hide()
        return
    end

    -- Scripted dialogue chains can advance their next quest state after the
    -- first reward refresh. Run a second short pass before stopping so an old
    -- yellow turn-in pin cannot remain on the next unfinished quest.
    if this.passes == 0 then
        this.passes = 1
        this.elapsed = 0
        return
    end

    -- Turtle can reindex the remaining quest rows after the reward has been
    -- claimed. Redraw those active entries once, after that reindex, so a
    -- leftover unfinished quest does not retain the rewarded quest's yellow
    -- turn-in marker. This only runs following an automated reward.
    -- Rebuilding every remaining quest is useful only when the World Map is
    -- visible. Doing it immediately after a reward can hitch badly on newer
    -- quests with many objective nodes, even though no map is on screen.
    if WorldMapFrame and WorldMapFrame:IsShown() and pfQuest and pfQuest.questlog and pfDatabase and pfMap then
        for questid, data in pairs(pfQuest.questlog) do
            if type(questid) == "number" and data.qlogid and data.title then
                pfMap:DeleteNode("PFQUEST", data.title)
                pfDatabase:SearchQuestID(questid, { ["addon"] = "PFQUEST", ["qlogid"] = data.qlogid })
            end
        end
        pfMap.queue_update = GetTime()
    end

    this:Hide()
end)

local function SchedulePostRewardRefresh()
    postRewardRefresh.elapsed = 0
    postRewardRefresh.passes = 0
    postRewardRefresh:Show()
end

-- Never pay or donate without asking.
local function IsCostly(title)
    return (GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0) or pfDatabase:IsClothDonation(title)
end

local function IsQuestLogFull()
    local _, quests = GetNumQuestLogEntries()
    return (quests or 0) >= (MAX_QUESTLOG_QUESTS or 20)
end

local function SkipsLowLevel()
    return pfQuest_config["autoQuestsSkipLowLevel"] == "1"
end

-- Can this quest from the log be handed in, or advanced, at the NPC we are
-- talking to? The client's own completion flag misses some Turtle talk quests.
local function IsQuestReady(questID)
    local row = C_QuestLog.GetLogIndexForQuestID(questID)
    if not row then return false end

    local _, _, _, _, _, complete = pfQuestCompat.GetQuestLogTitle(row)
    if complete == 1 or complete == true then return true end
    if complete == -1 then return false end -- failed
    if pfDB.quests.requireClientCompletion and pfDB.quests.requireClientCompletion[questID] then return false end

    -- Report quests have nothing to do except talk to the NPC who lists them.
    local objectives = tonumber(GetNumQuestLeaderBoards(row)) or 0
    if objectives == 0 then return true end

    -- Some Turtle report quests show an objective that the database knows is
    -- not a real one.
    local record = pfQuest.hdbActiveQuestCache and pfQuest.hdbActiveQuestCache[questID]
    if record and not record.loading and record.hasObjectives == false then return true end

    -- Some objectives are to talk to this very NPC: opening the quest here is
    -- what completes them.
    local npcID = UnitCreatureID("npc")
    local npcName = string.lower(UnitName("npc") or "")
    local talk = pfDB.quests.talkObjectives and pfDB.quests.talkObjectives[questID]
    for index = 1, objectives do
        local text, _, done = pfQuestCompat.GetQuestLogLeaderBoard(index, row)
        if not done then
            local id, kind = GetQuestLogLeaderBoardID(index, row)
            if npcID and (talk and talk[npcID] == index or kind == "monster" and id == npcID) then return true end
            local _, _, target = string.find(text or "", "^(.-):")
            if npcName ~= "" and target and string.find(string.lower(target), npcName, 1, true) then return true end
        end
    end
    return false
end

-- The client keeps this button disabled for an ordinary unfinished quest. Some
-- scripted Turtle dialogs enable it without completing the quest-log row.
local function IsQuestDialogueContinue()
    local button = QuestFrameCompleteButton
    if not button or not button:IsShown() then return false end
    local enabled = button:IsEnabled()
    return enabled == 1 or enabled == true
end

-- Gossip and greeting windows share these lists. Finished quests go first, then
-- quests to talk about, then new ones.
local function SelectAutoQuestDialog()
    local active = C_GossipInfo.GetActiveQuests()
    for _, quest in ipairs(active) do
        DebugAuto("active: " .. tostring(quest.title) .. " id=" .. tostring(quest.questID)
            .. " complete=" .. tostring(quest.isComplete) .. " ready=" .. tostring(IsQuestReady(quest.questID)))
    end
    for _, quest in ipairs(active) do
        if quest.isComplete and not pfDatabase:IsClothDonation(quest.title) then
            DebugAuto("hand in: " .. tostring(quest.title))
            C_GossipInfo.SelectActiveQuest(quest.questID)
            return true
        end
    end
    for _, quest in ipairs(active) do
        if IsQuestReady(quest.questID) and not pfDatabase:IsClothDonation(quest.title) then
            DebugAuto("talk about: " .. tostring(quest.title))
            C_GossipInfo.SelectActiveQuest(quest.questID)
            return true
        end
    end

    if IsQuestLogFull() then
        DebugAuto("no new quests: the quest log is full")
        return false
    end
    local available = C_GossipInfo.GetAvailableQuests()
    for _, quest in ipairs(available) do
        if quest.isTrivial and SkipsLowLevel() then
            DebugAuto("skipped, low level: " .. tostring(quest.title))
        elseif pfDatabase:IsClothDonation(quest.title) then
            DebugAuto("skipped, donation: " .. tostring(quest.title))
        else
            DebugAuto("open: " .. tostring(quest.title))
            C_GossipInfo.SelectAvailableQuest(quest.questID)
            return true
        end
    end
    return false
end

-- Was the open quest shared by a party member?
local function IsSharedByParty(giver)
    if not giver then return false end
    for index = 1, GetNumPartyMembers() do
        if UnitGUID("party" .. index) == giver then return true end
    end
    return false
end

-- Accepts the quest whose details are open, unless it is gray and those are
-- skipped. A quest shared by the party is always accepted. The client may have to
-- ask the server for the level first; QUEST_DATA_LOAD_RESULT then calls this again.
local pendingDetail
local function AcceptOpenQuest()
    pendingDetail = nil
    local dialog = C_QuestLog.GetQuestDialogInfo()
    if not dialog or dialog.panelType ~= 1 then return end

    local shared = IsSharedByParty(dialog.questGiverGUID)
    if SkipsLowLevel() and not shared and dialog.questID then
        local details = C_QuestLog.GetQuestDetails(dialog.questID)
        if not details then
            pendingDetail = dialog.questID
            C_QuestLog.RequestLoadQuestByID(dialog.questID)
            return
        end
        local level = tonumber(details.level) or 0
        if level > 0 and UnitLevel("player") - level > GetQuestGreenRange() then
            DebugAuto("not accepted, low level: " .. tostring(dialog.title))
            return
        end
    end
    DebugAuto((shared and "accept, shared: " or "accept: ") .. tostring(dialog.title))
    AcceptQuest()
end

-- Turtle may populate the quest lists shortly after the window opens. Retry
-- briefly instead of depending on which event arrives after the server data.
local questGreetingRetry = CreateFrame("Frame")
questGreetingRetry:Hide()
questGreetingRetry:SetScript("OnUpdate", function()
    if GetTime() < this.nextTry then return end
    this.nextTry = GetTime() + 0.1

    if GetTime() > this.giveUpAt
        or (pfQuest_config["autoQuests"] == "1" and not IsShiftKeyDown() and SelectAutoQuestDialog()) then
        this:Hide()
    end
end)

local function RetryAutoQuestDialog()
    questGreetingRetry.nextTry = GetTime() + 0.1
    questGreetingRetry.giveUpAt = GetTime() + 2.5
    questGreetingRetry:Show()
end

questLogFrame:SetScript("OnEvent", function()
    if event == "QUEST_FINISHED" then
        pendingDetail = nil
        return
    end

    -- A quest window replaced the list, so there is nothing left to retry.
    if event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
        EndInteraction()
        questGreetingRetry:Hide()
        pendingDetail = nil
    end

    if pfQuest_config["autoQuests"] ~= "1" or IsShiftKeyDown() then
        return
    end

    if event == "QUEST_DATA_LOAD_RESULT" then
        if pendingDetail and arg1 == pendingDetail and (arg2 == true or arg2 == 1) then AcceptOpenQuest() end

    elseif event == "QUEST_ACCEPT_CONFIRM" then
        -- A party member started an escort quest. The default window opens on the
        -- same event, possibly after this, so close it a moment later.
        DebugAuto("join escort: " .. tostring(arg2) .. " from " .. tostring(arg1))
        ConfirmAcceptQuest()
        C_Timer.NewTimer(0.05, function() StaticPopup_Hide("QUEST_ACCEPT") end)

    elseif event == "QUEST_DETAIL" then
        -- Accepting a follow-up is a new dialog even when an object-driven
        -- chain emits neither QUEST_GREETING nor GOSSIP_SHOW. Clear the prior
        -- reward guard here so a later direct QUEST_COMPLETE is not mistaken
        -- for a duplicate from the preceding quest (for example quest 285).
        rewardedCurrentDialog = false
        AcceptOpenQuest()

    elseif event == "QUEST_PROGRESS" then
        -- A progress dialog identifies a new turn-in attempt. Reset the reward
        -- guard here so consecutive quests with the same title can both be
        -- completed while duplicate QUEST_COMPLETE events for one dialog are
        -- still ignored.
        rewardedCurrentDialog = false
        local dialog = C_QuestLog.GetQuestDialogInfo()
        if dialog and not IsCostly(dialog.title) and (dialog.isCompletable
            or dialog.questID and IsQuestReady(dialog.questID) or IsQuestDialogueContinue()) then
            CompleteQuest()
        end

    elseif event == "QUEST_COMPLETE" then
        -- Some Turtle clients emit QUEST_COMPLETE more than once after a reward
        -- is claimed. Guard this dialog rather than its title: two different
        -- quests at one NPC may legitimately share that title.
        -- A choice of rewards is always left to the player.
        if rewardedCurrentDialog or GetNumQuestChoices() > 0 or IsCostly(GetTitleText()) then return end
        rewardedCurrentDialog = true
        GetQuestReward()
        SchedulePostRewardRefresh()

    elseif event == "QUEST_GREETING" or event == "GOSSIP_SHOW" then
        if not BeginInteraction() then
            RetryAutoQuestDialog()
            return
        end

        -- This opens a new NPC dialog, distinct from whatever reward guard
        -- applied to a previously closed one. Report quests can jump straight
        -- from here to QUEST_COMPLETE without an intervening QUEST_PROGRESS.
        rewardedCurrentDialog = false

        if not SelectAutoQuestDialog() then
            EndInteraction()
            RetryAutoQuestDialog()
        end
    end
end)

table.insert(pfQuestConfig.debugCommands, { "/hdbauto", "Explain automatic questing in chat" })
