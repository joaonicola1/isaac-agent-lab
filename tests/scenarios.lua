-- Harness Lua 5.3. A API simulada implementa apenas a superfície usada no mod.
local registry = {}
ModCallbacks = {}
for _, name in ipairs({"MC_POST_GAME_STARTED", "MC_POST_NEW_ROOM", "MC_POST_UPDATE",
    "MC_POST_NPC_DEATH", "MC_POST_ENTITY_KILL", "MC_POST_GAME_END", "MC_PRE_GAME_EXIT"}) do
    ModCallbacks[name] = name
end
function RegisterMod()
    return {AddCallback = function(_, name, fn, filter) registry[name] = {fn, filter} end}
end
local function call(name, filter, arg)
    local cb = assert(registry[name])
    if cb[2] == nil or cb[2] == filter then cb[1](nil, arg) end
end
EntityType = {ENTITY_MOM = 45, ENTITY_PLAYER = 1, ENTITY_PROJECTILE = 9}
EntityFlag = {FLAG_FRIENDLY = 1}
LevelStage = {STAGE3_1 = 5, STAGE3_2 = 6}
StageType = {STAGETYPE_AFTERBIRTH = 2}
LevelCurse = {CURSE_OF_LABYRINTH = 2}
RoomType = {ROOM_BOSS = 5}
PlayerType = {PLAYER_ISAAC = 0}
Challenge = {CHALLENGE_NULL = 0}
Difficulty = {DIFFICULTY_NORMAL = 0}

local function vec(x, y)
    return setmetatable({X=x, Y=y}, {__add = function(a,b) return vec(a.X+b.X, a.Y+b.Y) end})
end
local function entity(kind, x, y, vx, vy)
    return {Type=kind, Position=vec(x,y), Velocity=vec(vx,vy), PositionOffset=vec(0,0),
            Visible=true, Color={A=1}, GetSprite=function(s) return s end,
            IsActiveEnemy=function() return kind == 10 end,
            HasEntityFlags=function(s) return s.friendly or false end}
end
local hp, players, character, clock = 6, 1, 0, 1000
local clear, roomType, stage, variant, curses = true, 1, 1, 0, 0
local seed = "FIXT 0001"
local player = entity(1,100,100,0,0)
player.GetHearts = function() return hp end
player.GetSoulHearts = function() return 0 end
player.GetPlayerType = function() return character end
local enemy = entity(10,150,100,0,0)
local invisible, outside, friendly = entity(10,10,10,0,0), entity(10,800,0,1,1), entity(10,112,100,0,0)
invisible.Visible, friendly.friendly = false, true
local entities = {}
Isaac = {GetTime=function() return clock end, GetScreenWidth=function() return 400 end,
         GetScreenHeight=function() return 240 end, WorldToScreen=function(v) return v end,
         GetRoomEntities=function() return entities end, GetPlayer=function() return player end,
         DebugString=logLine}
local room = {IsClear=function() return clear end, GetType=function() return roomType end}
local level = {GetStage=function() return stage end, GetStageType=function() return variant end,
               GetCurses=function() return curses end, IsAscent=function() return false end}
local game = {GetRoom=function() return room end, GetLevel=function() return level end,
              GetSeeds=function() return {GetStartSeedString=function() return seed end} end,
              GetNumPlayers=function() return players end, Difficulty=0, Challenge=0}
Game = function() return game end
dofile("mod/isaac_agent_telemetry/main.lua")

local function start(continued)
    call("MC_POST_NEW_ROOM")
    call("MC_POST_GAME_STARTED", nil, continued or false)
end
local function update()
    clock = clock + 34
    call("MC_POST_UPDATE")
end
local function mom(npcVariant)
    call("MC_POST_NPC_DEATH", 45, {Variant=npcVariant or 0})
end

-- Capture distribuída: vitória e morte. Os ticks são abreviados de propósito.
start()
update()
clear, roomType, stage, variant = false, 5, 6, 2
entities = {enemy, entity(9,132,100,-5,0), invisible, outside, friendly}
call("MC_POST_NEW_ROOM")
hp = 5
update()
update()
clear = true
mom()
call("MC_POST_GAME_END", nil, false)
call("MC_PRE_GAME_EXIT")
seed, clear, hp = "FIXT 0002", false, 6
entities = {enemy}
start()
update()
call("MC_POST_ENTITY_KILL", 1, player)
call("MC_POST_GAME_END", nil, true)
call("MC_PRE_GAME_EXIT")

if extended then
    start(true)
    character = 2
    start()
    character, game.Difficulty = 0, 1
    start()
    game.Difficulty = 0
    seed, stage, roomType = "FIXT 0003", 5, 5
    start()
    mom() -- andar I sem XL
    stage, variant = 6, 4
    mom() -- andar alternativo
    variant, roomType = 0, 1
    mom() -- sala comum
    roomType = 5
    mom(10) -- outra variante de entidade
    stage, curses = 5, 2
    update()
    clear = true
    mom() -- XL padrão
    seed = "FIXT 0004"
    start()
    call("MC_POST_GAME_STARTED", nil, false)
    call("MC_PRE_GAME_EXIT")
    call("MC_PRE_GAME_EXIT")
    start(true)
    start()
    players = 2
    update()
end
