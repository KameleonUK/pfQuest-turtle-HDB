-- Loaded only by the plain pfQuest-turtle.toc, i.e. on a client WITHOUT ClassicAPI.
-- With ClassicAPI present, pfQuest-turtle_ClassicAPI.toc is loaded instead and this file
-- never runs. The plain TOC lists no SavedVariables, so a stock client never
-- touches the saved data.
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
  DEFAULT_CHAT_FRAME:AddMessage("|cffff4040pfQuest-turtle requires the ClassicAPI DLL. The addon is disabled.|r")
  this:UnregisterAllEvents()
end)
