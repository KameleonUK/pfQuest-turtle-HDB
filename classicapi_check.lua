-- First file in pfQuest-turtle_ClassicAPI.toc.
-- ClassicAPI selects that TOC, so the DLL is loaded. This checks that the DLLs
-- provide every function the addon calls. If not, PFQUESTTURTLE_CLASSICAPI_MISSING is set
-- and every other file returns on its first line, so the addon stays off cleanly.
-- Keep REQUIRED in sync with the code.
local REQUIRED = {
  "C_QuestLog.GetAllCompletedQuestIDs",
  "QueryQuestsCompleted",
  "C_QuestLog.GetLogIndexForQuestID",
  "C_QuestLog.GetQuestDetails",
  "C_QuestLog.GetQuestDialogInfo",
  "C_QuestLog.RequestLoadQuestByID",
  "C_GossipInfo.GetActiveQuests",
  "C_GossipInfo.GetAvailableQuests",
  "C_GossipInfo.SelectActiveQuest",
  "C_GossipInfo.SelectAvailableQuest",
  "UnitCreatureID",
  "UnitGUID",
  "C_Timer.NewTimer",
  "C_Timer.After",
  "C_NamePlate.GetNamePlateForUnit",
  "C_Item.GetItemQualityByID",
  "C_Item.GetItemInfoInstant",
  "IsLeftControlKeyDown",
  "IsRightControlKeyDown",
  "hooksecurefunc",
}

local function resolve(path)
  local value = getfenv(0)
  for part in string.gfind(path, "[^%.]+") do
    if type(value) ~= "table" then return nil end
    value = value[part]
  end
  return value
end

local missing = {}
if not CLASSIC_API_VERSION then table.insert(missing, "CLASSIC_API_VERSION") end
for _, path in ipairs(REQUIRED) do
  if type(resolve(path)) ~= "function" then table.insert(missing, path) end
end

local message
if PFQUEST_CLASSICAPI_MISSING then
  message = "pfQuest itself is disabled."
elseif table.getn(missing) > 0 then
  message = "your ClassicAPI is too old, or this is not a Turtle client. Missing: " .. table.concat(missing, ", ") .. "."
end

if message then
  PFQUESTTURTLE_CLASSICAPI_MISSING = true
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  f:SetScript("OnEvent", function()
    DEFAULT_CHAT_FRAME:AddMessage("|cffff4040pfQuest-turtle: " .. message .. " The addon is disabled.|r")
    this:UnregisterAllEvents()
  end)
end
