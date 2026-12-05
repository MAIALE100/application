-- Run from repository root: lua5.4 flecity_camera/tests/runtime.lua
-- Mocks verify contracts/lifecycle; game rendering and screenshot-basic require FiveM.
dofile('flecity_camera/config.lua')
dofile('flecity_camera/shared/settings.lua')
local F = FlecityCamera
local checkCount = 0
local function check(value, message)
    checkCount = checkCount + 1
    assert(value, message or ('check '..checkCount))
end
local original = F.Copy(F.Defaults)
for key, limit in pairs(F.Limits) do
    check(F.Normalize({[key]=limit[1]}) ~= nil)
    check(F.Normalize({[key]=limit[2]}) ~= nil)
    check(F.Normalize({[key]=limit[1]-1}) == nil)
    check(F.Normalize({[key]=limit[2]+1}) == nil)
    check(F.Normalize({[key]='1'}) == nil)
end
check(F.Normalize({fov=0/0}) == nil)
check(F.Normalize({exposure=math.huge}) == nil)
check(F.Normalize({filter='../../anything'}) == nil)
check(F.Normalize({native='SetEntityCoords'}) == nil)
check(F.Normalize(false) == nil)
check(F.Normalize({fov=40, exposure=99}, original) == nil)
check(original.fov == 55 and F.Defaults.fov == 55)
check(F.Visual(assert(F.Normalize({filter='mono'}))).postfx_desaturation == 0)
check(F.Visual(assert(F.Normalize({warmth=1}))).postfx_correct_col_r >
    F.Visual(assert(F.Normalize({warmth=1}))).postfx_correct_col_b)

local threads, timeouts, events, exportFns = {}, {}, {}, {}
local cameras = {[1]={fov=70},[2]={fov=80}}
local modifiers = {weather={index=5, vars={postfx_noise={0.2,0.0}}}}
local currentName, strength, nextIndex, hiDof = 'weather', 0.4, 10, 0
local invoking = 'adapter-a'
function GetCurrentResourceName() return 'flecity_camera' end
function GetInvokingResource() return invoking end
function DoesCamExist(cam) return cameras[cam] ~= nil end
function GetCamFov(cam) return cameras[cam].fov end
function SetCamFov(cam, value) cameras[cam].fov=value end
function SetCamUseShallowDofMode(cam, value) cameras[cam].dof=value end
function SetCamDofStrength(cam,value) cameras[cam].blur=value end
function SetCamNearDof(cam,value) cameras[cam].near=value end
function SetCamFarDof(cam,value) cameras[cam].far=value end
function SetUseHiDof() hiDof=hiDof+1 end
function GetTimecycleModifierIndex() return currentName and modifiers[currentName].index or -1 end
function GetTimecycleModifierNameByIndex(index)
    for name,modifier in pairs(modifiers) do if modifier.index==index then return name end end
end
function GetTimecycleModifierStrength() return strength end
function CreateTimecycleModifier(name)
    nextIndex=nextIndex+1; modifiers[name]={index=nextIndex,vars={}}; return nextIndex
end
function CloneTimecycleModifier(source,name)
    local index=CreateTimecycleModifier(name)
    for k,v in pairs(modifiers[source].vars) do modifiers[name].vars[k]={v[1],v[2]} end
    return index
end
function GetTimecycleModifierVar(name,var)
    local value=modifiers[name].vars[var]
    if value then return true, value[1], value[2] end
    return false
end
function SetTimecycleModifier(name) currentName=name end
function SetTimecycleModifierStrength(value) strength=value end
function ClearTimecycleModifier() currentName=nil end
function RemoveTimecycleModifier(name) modifiers[name]=nil end
function SetTimecycleModifierVar(name,var,v1,v2) modifiers[name].vars[var]={v1,v2} end
function RemoveTimecycleModifierVar(name,var) modifiers[name].vars[var]=nil end
function CreateThread(fn) threads[#threads+1]=fn end
function SetTimeout(_, fn) timeouts[#timeouts+1]=fn end
function Wait() end
function AddEventHandler(name, fn)
    events[name]=events[name] or {}; table.insert(events[name],fn)
end
function TriggerEvent(name, ...)
    for _,fn in ipairs(events[name] or {}) do fn(...) end
end
exports=setmetatable({}, {__call=function(_,name,fn) exportFns[name]=fn end})
dofile('flecity_camera/client/effects.lua')
local E=F.Engine
check(exportFns.Acquire(1,false)==nil)
local token, settings=exportFns.Acquire(1,{blur=0.7, focus=8})
check(token ~= nil and settings.focus==8)
check(exportFns.Acquire(2,{})==nil, 'second session must not hijack camera')
local runtimeName=currentName
E.Tick(); E.Tick()
check(hiDof==2 and cameras[1].dof and cameras[1].near < cameras[1].far)
invoking='adapter-b'
check(exportFns.Update(token,{fov=40})==nil)
check(exportFns.Release(token)==false)
invoking='adapter-a'
check(exportFns.Update(token,{fov=40,exposure=99})==nil)
check(cameras[1].fov==55, 'invalid patch must not apply partial fov')
local changed=exportFns.Update(token,{filter='film',exposure=1,fov=40})
changed.fov=1
check(cameras[1].fov==40, 'returned settings must be a copy')
check(modifiers[runtimeName].vars.postfx_noise[1]==0.08)
exportFns.Update(token,{filter='natural',exposure=0})
check(modifiers[runtimeName].vars.postfx_noise[1]==0.2, 'neutral restores inherited variable')
check(exportFns.Release(token))
check(cameras[1].fov==70 and cameras[1].dof==false)
check(currentName=='weather' and strength==0.4 and modifiers[runtimeName]==nil)
check(exportFns.Release(token)==false)

token=exportFns.Acquire(1,{})
runtimeName=currentName
CreateTimecycleModifier('other');SetTimecycleModifier('other')
E.Tick()
check(currentName=='other' and modifiers[runtimeName]==nil, 'do not clear an external effect')
check(exportFns.Update(token,{})==nil)
token=exportFns.Acquire(1,{})
TriggerEvent('onClientResourceStop','adapter-a')
check(exportFns.Update(token,{})==nil, 'owner stop must release session')
token=exportFns.Acquire(2,{})
cameras[2]=nil
E.Tick()
check(exportFns.Release(token)==false, 'destroyed camera must release')

-- Standalone capture lifecycle: UI handshake, timeout, late callback, close,
-- reopen, no dependency and resource stop.
local nui, commands, messages, screenshots = {},{},{},{}
local renderCam=-1
local dependency=true
function RegisterCommand(name,fn) commands[name]=fn end
function RegisterNUICallback(name,fn) nui[name]=fn end
function SendNUIMessage(message) messages[#messages+1]=message end
function SetNuiFocus() end
function GetResourceState() return dependency and 'started' or 'missing' end
function GetGameTimer() return 1000 end
function PlayerPedId() return 10 end
function IsEntityDead() return false end
function IsPedInAnyVehicle() return false end
function IsPauseMenuActive() return false end
function IsNuiFocused() return false end
function GetRenderingCam() return renderCam end
function GetGameplayCamRot() return {x=0,z=0} end
function GetPedBoneCoords() return {x=0,y=0,z=1} end
function CreateCam() cameras[3]={fov=60}; return 3 end
function SetCamNearClip() end
function SetCamRot() end
function SetCamCoord() end
function SetCamActive(cam) renderCam=cam end
function RenderScriptCams(enabled) if not enabled then renderCam=-1 end end
function DestroyCam(cam) cameras[cam]=nil end
exports['screenshot-basic']={requestScreenshot=function(_,_,cb) screenshots[#screenshots+1]=cb end}
dofile('flecity_camera/client/standalone.lua')
local function call(name,data)
    local response
    nui[name](data or {},function(value) response=value end)
    return response
end
local function last(action)
    for i=#messages,1,-1 do if messages[i].action==action then return messages[i] end end
end
local function count(action)
    local total=0;for _,m in ipairs(messages) do if m.action==action then total=total+1 end end
    return total
end
commands.streetcam()
check(renderCam==3)
check(call('capture').ok)
local captureId=last('captureStart').data.id
check(not call('capture').ok)
check(not call('update',{fov=30}).ok, 'settings locked during exposure')
call('overlayHidden',{id=captureId})
threads[#threads]()
check(#screenshots==1)
screenshots[1]('data:image/jpeg;base64,YQ==')
check(count('photo')==1)
timeouts[#timeouts]() -- Completion must cancel the logical timeout.
check(count('photo')==1 and not last('state').data.capturing)
call('close')
check(renderCam==-1 and not cameras[3])
commands.streetcam()
check(call('capture').ok)
call('overlayHidden',{id=last('captureStart').data.id})
threads[#threads]()
timeouts[#timeouts]()
check(last('error').data.code=='CAPTURE_TIMEOUT')
screenshots[2]('data:image/jpeg;base64,YQ==')
check(count('photo')==1, 'late screenshot must be ignored')
call('close')
commands.streetcam()
check(call('capture').ok)
call('overlayHidden',{id=last('captureStart').data.id})
threads[#threads]()
call('close')
screenshots[3]('data:image/jpeg;base64,YQ==')
check(count('photo')==1, 'closed session must not receive photo')
dependency=false
commands.streetcam()
check(call('capture').error=='SCREENSHOT_UNAVAILABLE')
TriggerEvent('onClientResourceStop','flecity_camera')
check(renderCam==-1 and not cameras[3])
print('Flecity Camera runtime: PASS ('..checkCount..' assertions; mocked FiveM natives)')
