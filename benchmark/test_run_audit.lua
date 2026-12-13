-- Simula apenas leituras e callbacks. Executar da raiz com Lua 5.3.
local callbacks, events, owned = {}, {}, {}
local tick, held, coins, curses, charge = 0, 0, 0, 0, 0
local config = {GetCollectibles=function() return {Size=6} end,
                GetCollectible=function(_,id) return {Name="item"..id} end}
local player = {
    GetActiveItem=function(_,slot) return slot==0 and held or 0 end,
    GetActiveCharge=function() return charge end,
    GetBatteryCharge=function() return 0 end,
    NeedsCharge=function() return charge<6 end,
    GetCollectibleNum=function(_,id,trueOnly) assert(trueOnly); return owned[id] or 0 end,
    GetNumCoins=function() return coins end, GetNumBombs=function() return 1 end,
    GetNumKeys=function() return 0 end, GetHearts=function() return 6 end,
    GetSoulHearts=function() return 0 end, GetPlayerType=function() return 0 end
}
function RegisterMod() return {AddCallback=function(_,id,fn) callbacks[id]=fn end} end
ModCallbacks=setmetatable({}, {__index=function(_,key) return key end})
PickupVariant={PICKUP_COLLECTIBLE=100}; EntityType={ENTITY_PLAYER=1,ENTITY_PICKUP=5}
LevelCurse={CURSE_OF_BLIND=1}
CollectibleType={COLLECTIBLE_D6=4}
package.loaded.json={encode=function(data) events[#events+1]=data; return "record" end}
Isaac={GetItemConfig=function() return config end, GetPlayer=function() return player end,
       DebugString=function(s) assert(s=="ISAAC_AUDIT record") end}
local vector={__add=function(a,b) return {X=a.X+b.X,Y=a.Y+b.Y} end}
local function observation(index,kind,variant,subtype,boss)
    return {Index=index,InitSeed=100+index,Type=kind,Variant=variant,SubType=subtype,
        Visible=true,Color={A=1},GetSprite=function() return {Color={A=1}} end,
        Position=setmetatable({X=20,Y=20},vector),PositionOffset={X=0,Y=0},
        IsBoss=function() return boss end,ToPickup=function() return {Price=15} end}
end
local offer,boss=observation(90,5,100,2,false),observation(91,501,0,0,true)
Isaac.GetRoomEntities=function() return {offer,boss} end
Isaac.WorldToScreen=function(point) return point end
Isaac.GetScreenWidth=function() return 100 end
Isaac.GetScreenHeight=Isaac.GetScreenWidth
local level={GetStage=function() return 1 end,GetStageType=function() return 0 end,
             GetCurrentRoomIndex=function() return 84 end,GetCurses=function() return curses end}
local room={IsFirstVisit=function() return true end,GetType=function() return 1 end,
            IsClear=function() return false end}
function Game()
    return {GetLevel=function() return level end,GetFrameCount=function() return tick end,
            GetNumPlayers=function() return 1 end,GetRoom=function() return room end,
            GetSeeds=function() return {GetStartSeedString=function() return "TEST" end,
                                        GetStartSeed=function() return -1 end} end,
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
tick=6; charge=6
tick=10; callbacks.MC_POST_UPDATE()
tick=11; callbacks.MC_USE_ITEM(nil,4,nil,player,1,0)
tick=12; callbacks.MC_POST_UPDATE()
tick=15; curses=1; callbacks.MC_POST_UPDATE()
tick=16; callbacks.MC_POST_NPC_DEATH(nil,boss)
tick=17; callbacks.MC_POST_ENTITY_KILL()
local changes, starting, resources, contacts, ended=0,0,0,0,0
local offers, bossSeen, bossDeaths=0,0,0
local activeStates, activeUses, d6Offers=0,0,0
for i,e in ipairs(events) do
    assert(e.seq==i)
    if e.event=="item_change" then
        changes=changes+1
        assert(e.item_id==4 and e.before==0 and e.after==1 and e.pedestal_seed==134)
    elseif e.event=="starting_item" then starting=starting+1; assert(e.item_id==3)
    elseif e.event=="resource_change" then resources=resources+1; assert(e.resource=="coins" and e.after==2)
    elseif e.event=="pedestal_contact" then contacts=contacts+1
    elseif e.event=="pedestal_offer" then
        offers=offers+1
        assert(e.price==15 and (offers==1 and e.item_id==2 or offers==2 and e.hidden and e.item_id==nil))
    elseif e.event=="boss_seen" then bossSeen=bossSeen+1; assert(e.type==501)
    elseif e.event=="boss_death" then bossDeaths=bossDeaths+1; assert(e.entity=="91:191")
    elseif e.event=="active_state" then
        activeStates=activeStates+1
        assert(e.item_id==4 and e.slot==0 and e.charge==(activeStates==1 and 0 or 6))
    elseif e.event=="active_use" then activeUses=activeUses+1; assert(e.item_id==4 and e.slot==0)
    elseif e.event=="d6_pedestal_ready" then
        d6Offers=d6Offers+1
        assert(d6Offers==1 and e.tick==10 and e.item_id==2 or d6Offers==2 and e.hidden and e.item_id==nil)
    elseif e.event=="end" then ended=ended+1; assert(e.outcome=="death") end
end
assert(changes==1 and starting==1 and resources==1 and contacts==2 and ended==1)
assert(offers==2 and bossSeen==1 and bossDeaths==1)
assert(activeStates==2 and activeUses==1 and d6Offers==2)
print("OK: itens, ofertas, ocultação, chefes, recursos e morte.")

assert(events[1].run_id == nil)
_G.IsaacAgentPair={seed=4294967295,run_id="S1"}
local offset=#events
callbacks.MC_POST_GAME_STARTED(nil,false)
_G.IsaacAgentPair.run_id="S2"
callbacks.MC_PRE_GAME_EXIT()
assert(events[#events].event=="end")
for i=offset+1,#events do assert(events[i].run_id=="S1") end
_G.IsaacAgentPair.seed=123
callbacks.MC_POST_GAME_STARTED(nil,false)
assert(events[#events].run_id==nil)
_G.IsaacAgentPair=nil
print("OK: identificador da tentativa preservado e seed alheia ignorada.")
