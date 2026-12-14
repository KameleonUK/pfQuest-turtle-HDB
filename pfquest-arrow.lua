if PFQUESTTURTLE_CLASSICAPI_MISSING then return end
local function ExtendPfQuestConfig()
    for _, entry in pairs(pfQuest_defconfig) do
        if entry.config == "arrowscale" then
            return true
        end
    end

    local insertPos = nil
    for id, data in pairs(pfQuest_defconfig) do
        if data.config and data.config == "arrow" then
            insertPos = id
            break
        end
    end

    if insertPos == nil then
        return  -- shouldn't happen but don't insert the setting at a random place either
    end

    table.insert(pfQuest_defconfig, insertPos + 1,
    {
        text = "Arrow Scale",
        default = "1.0",
        type = "slider",
        min = 0.5,
        max = 3,
        step = 0.1,
        needs = "arrow",
        config = "arrowscale",
    })

    if not pfQuest_config["arrowscale"] then
        pfQuest_config["arrowscale"] = "1.0"
    end
end

local configExtenderFrame = CreateFrame("Frame")
configExtenderFrame:RegisterEvent("VARIABLES_LOADED")
configExtenderFrame:SetScript("OnEvent", function()
    ExtendPfQuestConfig()
    ResizeArrow()
    pfQuestConfig.onChange["arrowscale"] = ResizeArrow
end)
if pfQuest_defconfig and pfQuest_config then ExtendPfQuestConfig() end

function ResizeArrow()
    local scale = tonumber(pfQuest_config["arrowscale"]) or 1
    scale = max(0.5, min(3.0, scale))
    scale = floor(scale * 10 + 0.5) / 10
    pfQuest_config["arrowscale"] = tostring(scale)
    pfQuest.route.arrow:SetScale(pfQuest_config["arrowscale"])
end

-- While dead/a ghost, repurpose the tracking arrow to point at your corpse
-- instead, with a random (and pointed) message, since you're not tracking
-- anything useful while dead anyway.
local corpseMessages = {
    "Skill Issue, have fun running back",
    "Git Gud Scrub",
    "You Died LOL",
    "Walk of Shame Initiated",
    "Corpse Run Express",
    "Better Luck Next Time",
    "RIP Your Repair Bill",
    "Death Tax Collector Awaits",
    "Your Body is Over There Dummy",
    "Congratulations, You're Dead",
    "Achievement Unlocked: Floor Tank",
    "Press F to Pay Respects",
    "This is Why We Can't Have Nice Things",
    "Maybe Try Reading the Tactics Next Time",
    "Outstanding Move, Chief",
    "Welcome to the Spirit World",
    "Ghost Mode: ACTIVATED",
    "That Went Well",
    "Professional Grave Digger",
    "Another Happy Landing",
    "Task Failed Successfully",
    "Speedrun: Any% Death Category",
    "You've Been Disconnected from Life",
    "Error 404: HP Not Found",
    "Critical Hit: Your Pride",
    "Respawn Timer: Your Dignity",
    "New Personal Best: Worst Decision",
    "Plot Twist: You're the Bad Guy",
    "Congratulations, You Played Yourself",
    "Tutorial Complete: How to Die",
    "Achievement: First Time?",
    "Pro Tip: Don't Die Next Time",
    "Your Performance Review: Needs Improvement",
    "Status Update: Currently Deceased",
    "That's a Bold Strategy Cotton",
    "The Afterlife Called, They're Expecting You",
    "Death Certificate: Cause of Death - Bad Decision",
}

local originalArrowOnUpdate = pfQuest.route.arrow:GetScript("OnUpdate")
local corpseMessage = ""
local wasDeadLastFrame = false

-- The corpse's position on the player's map, or 0, 0. The client only gives it for
-- the map on display, so remember it while another map is browsed.
local corpseMap, corpseX, corpseY
local function GetCorpsePosition()
    local map = pfMap:GetPlayerMapID()
    if pfMap:GetMapID() == map then
        corpseMap = map
        corpseX, corpseY = GetCorpseMapPosition()
    end
    if corpseMap ~= map then return 0, 0 end
    return corpseX or 0, corpseY or 0
end

pfQuest.route.arrow:SetScript("OnUpdate", function()
    if not this.parent then return end

    -- Respect the setting before the Turtle corpse-arrow branch can update
    -- the arrow texture or make the frame visible again.
    -- A waypoint or a guard's directions show the arrow without it.
    local enabled = pfQuest_config["arrow"] == "1"
    if not enabled and not pfQuest.route.guideTarget then
        this:Hide()
        return
    end

    local isCurrentlyDead = enabled and (UnitIsDead("player") or UnitIsGhost("player"))

    if isCurrentlyDead then
        if not wasDeadLastFrame then
            corpseMessage = corpseMessages[math.random(1, table.getn(corpseMessages))]
            wasDeadLastFrame = true
        end

        if (this.corpseTick or 0) > GetTime() then return end
        this.corpseTick = GetTime() + 0.05

        local cx, cy = GetCorpsePosition()
        local xplayer, yplayer = pfMap:GetPlayerPosition()
        -- coords are 0-1; 0,0 means "not on this map" (e.g. inside an instance)
        if (cx > 0 or cy > 0) and (xplayer > 0 or yplayer > 0) then
            local dx = (cx - xplayer) * 100 * 1.5
            local dy = (cy - yplayer) * 100

            local corpseDistance = ceil(math.sqrt(dx * dx + dy * dy) * 100) / 100

            local dir = atan2(dx, -dy)
            dir = dir > 0 and (2 * math.pi) - dir or -dir
            if dir < 0 then dir = dir + 360 end
            local angle = math.rad(dir) - pfQuestCompat.GetPlayerFacing()

            -- rotate the arrow model to point at corpse
            -- Lua 5.0 (the 1.12 client) has no % operator, and math.mod keeps
            -- the sign, so shift negative cells into range.
            local cell = math.mod(floor(angle / (2 * math.pi) * 108 + .5), 108)
            if cell < 0 then cell = cell + 108 end
            local col = math.mod(cell, 9)
            local row = floor(cell / 9)
            this.model:SetTexCoord(
                (col * 56) / 512, ((col + 1) * 56) / 512,
                (row * 42) / 512, ((row + 1) * 42) / 512
            )
            this.model:SetVertexColor(1, 1, 1)
            this.model:SetAlpha(1)
            this.texture:SetAlpha(0)

            this.title:SetText("Corpse")
            this.description:SetText("|cffff0000" .. corpseMessage .. "|r")
            this.distance:SetText("|cffaaaaaa" .. (pfQuest_Loc["Distance"] or "Distance") .. ": " .. string.format("%.1f", corpseDistance))
            return
        end
    else
        if wasDeadLastFrame then
            wasDeadLastFrame = false
            corpseMessage = ""
            corpseMap = nil
            this:InvalidateTarget()
        end
    end

    if originalArrowOnUpdate then originalArrowOnUpdate() end
end)

-- A hidden frame gets no OnUpdate, so the arrow cannot show itself after a
-- death without an active route. Watch from a separate frame while dead.
local corpseWatcher = CreateFrame("Frame")
corpseWatcher:Hide()
corpseWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
corpseWatcher:RegisterEvent("PLAYER_DEAD")
corpseWatcher:RegisterEvent("PLAYER_ALIVE")
corpseWatcher:RegisterEvent("PLAYER_UNGHOST")
corpseWatcher:SetScript("OnEvent", function()
    if UnitIsDead("player") or UnitIsGhost("player") then this:Show() else this:Hide() end
end)
corpseWatcher:SetScript("OnUpdate", function()
    if (this.tick or 0) > GetTime() then return end
    this.tick = GetTime() + 0.5
    if not UnitIsDead("player") and not UnitIsGhost("player") then
        this:Hide()
        return
    end
    if pfQuest_config["arrow"] ~= "1" or pfQuest.route.arrow:IsShown() then return end

    local cx, cy = GetCorpsePosition()
    local px, py = pfMap:GetPlayerPosition()
    if (cx > 0 or cy > 0) and (px > 0 or py > 0) then
        pfQuest.route.arrow:Show()
    end
end)
