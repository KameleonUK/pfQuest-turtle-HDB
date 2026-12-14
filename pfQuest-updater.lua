if PFQUESTTURTLE_CLASSICAPI_MISSING then return end
local function hcstrsplit(delimiter, subject)
  if not subject then return nil end
  local delimiter, fields = delimiter or ":", {}
  local pattern = string.format("([^%s]+)", delimiter)
  string.gsub(subject, pattern, function(c) fields[table.getn(fields)+1] = c end)
  return unpack(fields)
end

local function ParseVersion(label)
  label = tostring(label or "")
  local _, _, major, minor, patch, stage, sequence = string.find(
    label, "^(%d+)%.(%d+)%.(%d+)%-([%a]+)%.(%d+)$"
  )
  local rank
  if major then
    local stages = { alpha = 0, beta = 3000, rc = 6000 }
    rank = stages[stage]
    sequence = tonumber(sequence)
    if not rank or sequence > 999 then return nil end
    rank = rank + sequence
  else
    _, _, major, minor, patch = string.find(label, "^(%d+)%.(%d+)%.(%d+)$")
    if not major then return nil end
    rank = 9999
  end
  return tonumber(major) * 100000000 + tonumber(minor) * 1000000
    + tonumber(patch) * 10000 + rank
end

local localLabel = tostring(GetAddOnMetadata("pfQuest-turtle", "Version") or "")
local alreadyshown = false
local localversion = ParseVersion(localLabel)
-- read from the saved pfqtupdateavailable once saved variables are loaded
local remoteLabel, remoteversion
local loginchannels = { "RAID", "GUILD", "PARTY" }
local groupchannels = { "RAID", "PARTY" }
local addonPrefix = "pfqtHDB"
local turtleReleaseURL = "https://github.com/rivi-s/pfQuest-turtle-HDB/releases"

local function ShowUpdateNotice(availableLabel)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest-turtle |cff00aeff[HDB]|r: the original author has a newer version")
    DEFAULT_CHAT_FRAME:AddMessage("Current: |cff66ccff" .. localLabel .. "|r -> Available: |cff66ccff" .. availableLabel .. "|r")
    DEFAULT_CHAT_FRAME:AddMessage("This is the ClassicAPI edition. Do not install that version over it: |cff66ccff" .. turtleReleaseURL .. "|r")
end

local function SafeSendAddonMessage(prefix, text, chatType, target)
    pcall(SendAddonMessage, prefix, text, chatType, target)
end
local manualPings = {}

local function StripRealmName(fullName)
    if fullName and string.find(fullName, "-") then
        local _, _, name = string.find(fullName, "^([^-]+)")
        return name
    end
    return fullName
end

local pfqtupdater = CreateFrame("Frame")
pfqtupdater:RegisterEvent("CHAT_MSG_ADDON")
pfqtupdater:RegisterEvent("PLAYER_ENTERING_WORLD")
pfqtupdater:RegisterEvent("PARTY_MEMBERS_CHANGED")
pfqtupdater:SetScript("OnEvent", function()
    if event == "CHAT_MSG_ADDON" then
        if arg1 == addonPrefix then
            local v, remotever = hcstrsplit(":", arg2)
            local remoteCode = ParseVersion(remotever)
            if v == "VERSION" and remoteCode then
                if localversion and remoteCode > localversion then
                    pfqtupdateavailable = remotever
                    remoteLabel = remotever
                    remoteversion = remoteCode
                    if not alreadyshown then
                        ShowUpdateNotice(remotever)
                        alreadyshown = true
                    end
                end
            end
            if v == "PING?" then
                if arg3 == "WHISPER" then
                    SafeSendAddonMessage(addonPrefix, "PONG!:"..localLabel, "WHISPER", arg4)
                else
                    for _, chan in ipairs(loginchannels) do
                        SafeSendAddonMessage(addonPrefix, "PONG!:"..localLabel, chan)
                    end
                end
            end
            if v == "PONG!" then
                -- reply to a manual /pfqt PLAYERNAME
                local strippedName = StripRealmName(arg4)
                if manualPings[strippedName] then
                    DEFAULT_CHAT_FRAME:AddMessage("|cffff8000" .. arg4 .. "|r - |cff66ccffv" .. tostring(remotever) .. "|r")
                    manualPings[strippedName] = nil
                end
            end
        end
    elseif event == "PARTY_MEMBERS_CHANGED" then
        local groupsize = GetNumPartyMembers() > 0 and GetNumPartyMembers() or 0
        if (pfqtupdater.group or 0) < groupsize then
            for _, chan in ipairs(groupchannels) do
                SafeSendAddonMessage(addonPrefix, "VERSION:" .. localLabel, chan)
            end
        end
        pfqtupdater.group = groupsize
    elseif event == "PLAYER_ENTERING_WORLD" then
        if type(pfqtupdateavailable) == "string" then
            remoteLabel = pfqtupdateavailable
            remoteversion = ParseVersion(remoteLabel)
        end
        if not alreadyshown and localversion and remoteversion and localversion < remoteversion then
            ShowUpdateNotice(remoteLabel)
            alreadyshown = true
        end
        for _, chan in ipairs(loginchannels) do
            SafeSendAddonMessage(addonPrefix, "VERSION:" .. localLabel, chan)
        end
    end
end)

SLASH_PFQTPING1 = "/pfqt"
SlashCmdList["PFQTPING"] = function(msg)
    if msg == "" then
        DEFAULT_CHAT_FRAME:AddMessage("Usage: /pfqt PLAYERNAME")
        return
    end
    local strippedName = StripRealmName(msg)
    manualPings[strippedName] = true
    SafeSendAddonMessage(addonPrefix, "PING?", "WHISPER", msg)
end
