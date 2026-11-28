-- Simula apenas leituras e callbacks. Executar da raiz com Lua 5.3.
local callbacks, events, owned = {}, {}, {}
local tick, held, coins = 0, 0, 0
local config = {GetCollectibles=function() return {Size=6} end,
                GetCollectible=function(_,id) return {Name="item"..id} end}
local player = {
    GetActiveItem=function(_,slot) return slot==0 and held or 0 end,
    GetCollectibleNum=function(_,id,trueOnly) assert(trueOnly); return owned[id] or 0 end,
    GetNumCoins=function() return coins end, GetNumBombs=function() return 1 end,
    GetNumKeys=function() return 0 end, GetHearts=function() return 6 end,
    GetSoulHearts=function() return 0 end, GetPlayerType=function() return 0 end
}
function RegisterMod() return {AddCallback=function(_,id,fn) callbacks[id]=fn end} end
ModCallbacks=setmetatable({}, {__index=function(_,key) return key end})
PickupVariant={PICKUP_COLLECTIBLE=100}; EntityType={ENTITY_PLAYER=1}
package.loaded.json={encode=function(data) events[#events+1]=data; return "record" end}
Isaac={GetItemConfig=function() return config end, GetPlayer=function() return player end,
       DebugString=function(s) assert(s=="ISAAC_AUDIT record") end}
local level={GetStage=function() return 1 end,GetStageType=function() return 0 end,
             GetCurrentRoomIndex=function() return 84 end}
local room={IsFirstVisit=function() return true end,GetType=function() return 1 end,
            IsClear=function() return false end}
function Game()
    return {GetLevel=function() return level end,GetFrameCount=function() return tick end,
            GetNumPlayers=function() return 1 end,GetRoom=function() return room end,
            GetSeeds=function() return {GetStartSeedString=function() return "TEST" end} end,
            Difficulty=0,Challenge=0}
end
dofile("benchmark/run_audit_mod/main.lua")
owned[3]=1
callbacks.MC_POST_GAME_STARTED(nil,false)
local function touch(id)
    callbacks.MC_PRE_PICKUP_COLLISION(nil,{SubType=id,InitSeed=130+id},{ToPlayer=function() return player end})
end
tick=1; touch(2)
tick=2; touch(4)
tick=5; held=4; coins=2; callbacks.MC_POST_UPDATE()
tick=6; callbacks.MC_POST_ENTITY_KILL()
local changes, starting, resources, contacts, ended=0,0,0,0,0
for i,e in ipairs(events) do
    assert(e.seq==i)
    if e.event=="item_change" then
        changes=changes+1
        assert(e.item_id==4 and e.before==0 and e.after==1 and e.pedestal_seed==134)
    elseif e.event=="starting_item" then starting=starting+1; assert(e.item_id==3)
    elseif e.event=="resource_change" then resources=resources+1; assert(e.resource=="coins" and e.after==2)
    elseif e.event=="pedestal_contact" then contacts=contacts+1
    elseif e.event=="end" then ended=ended+1; assert(e.outcome=="death") end
end
assert(changes==1 and starting==1 and resources==1 and contacts==2 and ended==1)
print("OK: item inicial, contato sem ganho, ativo adquirido, recurso e morte.")
