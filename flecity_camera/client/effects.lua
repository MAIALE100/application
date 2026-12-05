-- Camera ownership/rendering belongs to the adapter. This module only applies
-- effects to an existing scripted camera. Exactly one local session at a time.
local F = FlecityCamera
local resource = GetCurrentResourceName()
local active, serial = nil, 0
local E = {}
F.Engine = E
local neutral = F.Visual(F.Defaults)

local function owns(token, owner)
    return active and active.token == token and active.owner == owner
end

local function restore(session)
    if DoesCamExist(session.cam) then
        SetCamUseShallowDofMode(session.cam, false)
        SetCamDofStrength(session.cam, 0.0)
        SetCamFov(session.cam, session.originalFov)
    end
    -- An unrelated resource may have replaced our effect. Never clear it.
    if GetTimecycleModifierIndex() == session.modifier then
        if session.previousName then
            SetTimecycleModifier(session.previousName)
            SetTimecycleModifierStrength(session.previousStrength)
        else
            ClearTimecycleModifier()
        end
    end
    RemoveTimecycleModifier(session.name)
end

local function apply(session)
    local settings = session.settings
    SetCamFov(session.cam, settings.fov)
    SetCamUseShallowDofMode(session.cam, settings.blur > 0)
    SetCamDofStrength(session.cam, settings.blur)
    SetCamNearDof(session.cam, math.max(0.1, settings.focus - settings.focusWidth / 2))
    SetCamFarDof(session.cam, settings.focus + settings.focusWidth / 2)
    for name,value in pairs(F.Visual(settings)) do
        local base = session.baseVars[name]
        if value == neutral[name] then
            if base then SetTimecycleModifierVar(session.name, name, base[1], base[2])
            else RemoveTimecycleModifierVar(session.name, name) end
        else
            SetTimecycleModifierVar(session.name, name, value, 0.0)
        end
    end
end

function E.Release(token, owner, reason)
    if not owns(token, owner) then return false, 'INVALID_SESSION' end
    local session = active
    active = nil
    restore(session)
    TriggerEvent('flecity_camera:released', session.token, session.owner, reason or 'CLOSED')
    return true
end

function E.Acquire(cam, patch, owner)
    if active then return nil, 'CAMERA_BUSY' end
    if type(cam) ~= 'number' or cam ~= cam or cam % 1 ~= 0 or not DoesCamExist(cam) then return nil, 'INVALID_CAMERA' end
    local settings, err = F.Normalize(patch == nil and {} or patch)
    if not settings then return nil, err end
    serial = serial + 1
    local previous = GetTimecycleModifierIndex()
    local previousName = previous ~= -1 and GetTimecycleModifierNameByIndex(previous) or nil
    if previousName == '' then previousName = nil end
    local name = resource .. '_session_' .. serial
    local modifier
    if previousName then modifier = CloneTimecycleModifier(previousName, name)
    else modifier = CreateTimecycleModifier(name) end
    if modifier == -1 then return nil, 'EFFECT_UNAVAILABLE' end
    local session = {
        cam=cam, owner=owner, token=serial, name=name, modifier=modifier,
        previousName=previousName, previousStrength=GetTimecycleModifierStrength(),
        originalFov=GetCamFov(cam), settings=settings, baseVars={}
    }
    for var in pairs(neutral) do
        local exists, v1, v2 = GetTimecycleModifierVar(name, var)
        if exists then session.baseVars[var] = {v1,v2} end
    end
    active = session
    SetTimecycleModifier(name)
    SetTimecycleModifierStrength(1.0)
    local ok = pcall(apply, session)
    if not ok then E.Release(serial, owner, 'EFFECT_UNAVAILABLE'); return nil, 'EFFECT_UNAVAILABLE' end
    return serial, F.Copy(settings)
end

function E.Update(token, patch, owner)
    if not owns(token, owner) then return nil, 'INVALID_SESSION' end
    if not DoesCamExist(active.cam) or GetTimecycleModifierIndex() ~= active.modifier then
        E.Release(token, owner, 'CAMERA_CONFLICT')
        return nil, 'CAMERA_CONFLICT'
    end
    local settings, err = F.Normalize(patch, active.settings)
    if not settings then return nil, err end
    active.settings = settings
    apply(active)
    return F.Copy(settings)
end

function E.Tick()
    local session = active
    if not session then return end
    if not DoesCamExist(session.cam) or GetTimecycleModifierIndex() ~= session.modifier then
        E.Release(session.token, session.owner, 'CAMERA_CONFLICT')
    elseif session.settings.blur > 0 then
        SetUseHiDof() -- This native must run every rendered frame.
    end
end

CreateThread(function()
    while true do
        if active then E.Tick(); Wait(0) else Wait(200) end
    end
end)

exports('Acquire', function(cam, settings)
    return E.Acquire(cam, settings, GetInvokingResource() or resource)
end)
exports('Update', function(token, settings)
    return E.Update(token, settings, GetInvokingResource() or resource)
end)
exports('Release', function(token)
    return E.Release(token, GetInvokingResource() or resource)
end)

AddEventHandler('onClientResourceStop', function(stopped)
    if active and (stopped == resource or stopped == active.owner) then
        E.Release(active.token, active.owner, 'RESOURCE_STOPPED')
    end
end)
