-- Compiled into the experimental weight table only. All inputs are visible now.
local function limit(x) return math.min(1,math.max(-1,x)) end
local function point(e)
    return {e.Type,e.Variant,e.Position.X,e.Position.Y,e.Velocity.X,e.Velocity.Y,e.Size}
end
function weights.context(scene,room,p,enemies,target,horizontal,side,last,flight,base)
    local pos,v=target.Position,target.Velocity
    local delta=pos-p.Position
    local across=horizontal and delta.Y or delta.X
    local drift=horizontal and p.Velocity.Y or p.Velocity.X
    local closest,bullet,danger=500,500,0
    local foes,shots,blocks,items,hazards={},{},{},{},{}
    for _,other in ipairs(enemies) do
        if other.Index~=target.Index then
            closest=math.min(closest,(other.Position-pos):Length())
        end
        foes[#foes+1]={other.InitSeed,other.HitPoints,point(other)}
    end
    for _,b in ipairs(scene.bullets) do
        bullet=math.min(bullet,(b.Position-p.Position):Length())
        danger=math.max(danger,1-(b.Position+b.Velocity*5-p.Position):Length()/100)
        shots[#shots+1]=point(b)
    end
    for _,b in ipairs(scene.hazards) do hazards[#hazards+1]=point(b) end
    for _,b in pairs(scene.fires) do hazards[#hazards+1]=point(b) end
    for _,b in ipairs(scene.items) do items[#items+1]=point(b.entity) end
    local near=500
    for i=0,room:GetGridSize()-1 do
        local q=room:GetGridPosition(i)
        if room:IsVisiblePoint(q) then
            local c=room:GetGridCollisionAtPos(q)
            if c~=0 then
                blocks[#blocks+1]={i,c}
                near=math.min(near,(q-pos):Length())
            end
        end
    end
    local ahead=pos+v*flight
    local wall=not room:IsPositionInRoom(ahead,0) or not room:CheckLine(pos,ahead,3,0,false,false)
    local clear=room:CheckLine(p.Position,pos,3,0,false,false)
    local hp=p:GetHearts()+p:GetSoulHearts()
    local x={1,flight/15,limit(math.abs(side)/8),limit((math.abs(side)-math.abs(last))/3),
        limit(math.abs(across)/80),limit(drift*(side>0 and 1 or -1)/6),
        limit(target.Size/30),limit(target.HitPoints/30),limit(#enemies/8),
        1-limit(closest/150),limit(#shots/10),1-limit(bullet/160),danger,
        1-limit(near/100),wall and 1 or 0,clear and 1 or 0,limit(hp/6),
        limit(p.Velocity:Length()/6),limit(#hazards/5),limit(#items/5),
        limit((delta:Length())/300),limit(#blocks/100)}
    local adjustment=0
    for i,value in ipairs(x) do adjustment=adjustment+value*coefficients[i] end
    local gain=math.min(1.5,math.max(0,base+math.min(.4,math.max(-.4,adjustment))))
    scene.log("room_query",{frame=scene.frame,id=target.InitSeed,npc=target.Type,variant=target.Variant,
        axis=horizontal and "y" or "x",origin=horizontal and pos.Y or pos.X,
        side=side,flight=flight,base=base,gain=gain,features=x,
        player=point(p),health=hp,coins=p:GetNumCoins(),keys=p:GetNumKeys(),bombs=p:GetNumBombs(),
        move=scene.walk or "stay",mode=scene.mode,foes=foes,bullets=shots,blocks=blocks,
        width=room:GetGridWidth(),hazards=hazards,items=items})
    return gain
end
return weights
