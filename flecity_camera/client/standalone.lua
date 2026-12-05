local F, C = FlecityCamera, FlecityCameraConfig
local resource = GetCurrentResourceName()
local current
local closing = false

local function message(action, data)
    SendNUIMessage({action=action, data=data})
end
local function notify(text)
    TriggerEvent('chat:addMessage', {args={'CAMERA', text}})
end
local function sync()
    if current then
        message('state', {settings=current.settings, editing=current.editing,
            capturing=current.capturing, screenshot=GetResourceState(C.ScreenshotResource)=='started'})
    end
end

local function close(reason)
    if not current or closing then return end
    closing = true
    local session = current
    current = nil -- Ignore late screenshot callbacks and release notifications.
    SetNuiFocus(false, false)
    message('close', {})
    F.Engine.Release(session.token, resource, reason)
    if DoesCamExist(session.cam) then
        -- Do not disable a different resource's scripted camera.
        if GetRenderingCam() == session.cam then RenderScriptCams(false, false, 0, true, false) end
        DestroyCam(session.cam, false)
    end
    closing = false
end

local function edit(toggle)
    if not current then return end
    current.editing = toggle
    SetNuiFocus(toggle, toggle)
    sync()
end

local function update(patch)
    if not current then return nil, 'CAMERA_CLOSED' end
    local settings, err = F.Engine.Update(current.token, patch, resource)
    if not settings then return nil, err end
    current.settings = settings
    sync()
    return settings
end

local function capture()
    local session = current
    if not session then return false, 'CAMERA_CLOSED' end
    if session.capturing or (session.lastCapture and GetGameTimer()-session.lastCapture < C.CaptureCooldownMs) then
        return false, 'CAPTURE_BUSY'
    end
    if GetResourceState(C.ScreenshotResource) ~= 'started' then return false, 'SCREENSHOT_UNAVAILABLE' end
    session.capturing = true
    session.lastCapture = GetGameTimer()
    session.captureNumber = (session.captureNumber or 0) + 1
    local attempt = {id=tostring(session.token)..'_'..session.captureNumber}
    session.attempt = attempt
    message('captureStart', {id=attempt.id})
    local function finish(data, err)
        if current ~= session or session.attempt ~= attempt then return end
        session.attempt = nil
        session.capturing = false
        message('captureEnd', {})
        if err then message('error', {code=err})
        else message('photo', {image=data, settings=F.Copy(session.settings)}) end
        sync()
    end
    SetTimeout(C.CaptureTimeoutMs, function() finish(nil, 'CAPTURE_TIMEOUT') end)
    CreateThread(function()
        -- Wait for NUI's acknowledgement that its overlay is actually hidden.
        local deadline = GetGameTimer() + 1500
        while current == session and session.attempt == attempt and not attempt.hidden
            and GetGameTimer() < deadline do Wait(0) end
        if current ~= session or session.attempt ~= attempt then return end
        if not attempt.hidden then finish(nil, 'OVERLAY_TIMEOUT'); return end
        Wait(0); Wait(0)
        local ok = pcall(function()
            exports[C.ScreenshotResource]:requestScreenshot({encoding='jpg', quality=0.92}, function(data)
                if type(data) ~= 'string' or not data:match('^data:image/jpeg;base64,')
                    or #data > C.MaxPhotoBytes then
                    finish(nil, 'INVALID_PHOTO')
                else finish(data) end
            end)
        end)
        if not ok then finish(nil, 'CAPTURE_FAILED') end
    end)
    return true
end

local function direction(rotation)
    local pitch, yaw = math.rad(rotation.x), math.rad(rotation.z)
    return vector3(-math.sin(yaw)*math.cos(pitch), math.cos(yaw)*math.cos(pitch), math.sin(pitch))
end

local function focus()
    local session = current
    if not session or session.focusing or session.capturing then return false end
    session.focusing = true
    CreateThread(function()
        local position = GetCamCoord(session.cam)
        local destination = position + direction(GetCamRot(session.cam, 2)) * 100.0
        local ray = StartShapeTestLosProbe(position.x, position.y, position.z,
            destination.x, destination.y, destination.z, -1, session.ped, 7)
        for _=1,60 do
            if current ~= session then return end
            local status, hit, endpoint = GetShapeTestResult(ray)
            if status ~= 1 then
                session.focusing = false
                if status == 2 and (hit == 1 or hit == true) then
                    local distance = math.max(0.3, math.min(100, #(endpoint-position)))
                    if not session.capturing then update({focus=distance}) end
                else message('error', {code='NO_FOCUS_TARGET'}) end
                return
            end
            Wait(0)
        end
        session.focusing = false
        if current == session then message('error', {code='NO_FOCUS_TARGET'}) end
    end)
    return true
end

local function open()
    if current then close('CLOSED'); return end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) or IsPauseMenuActive()
        or IsNuiFocused() or GetRenderingCam() ~= -1 then
        notify('徒歩で、ほかの画面やカメラを閉じてから起動してください。')
        return
    end
    local rotation = GetGameplayCamRot(2)
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', false)
    if not DoesCamExist(cam) then notify('カメラを作成できませんでした。'); return end
    local token, settings = F.Engine.Acquire(cam, {}, resource)
    if not token then DestroyCam(cam, false); notify('カメラを利用できません: '..tostring(settings)); return end
    SetCamNearClip(cam, 0.1)
    SetCamRot(cam, rotation.x, 0.0, rotation.z, 2)
    local head = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.08)
    SetCamCoord(cam, head.x, head.y, head.z)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, false)
    current = {cam=cam, ped=ped, token=token, settings=settings, editing=false, capturing=false}
    message('open', {})
    sync()
end

RegisterCommand(C.Command, open, false)
RegisterNUICallback('ready', function(_, cb)
    if current then message('open', {}); sync() end
    cb({ok=true})
end)
RegisterNUICallback('update', function(data, cb)
    if current and current.capturing then cb({ok=false, error='CAPTURE_BUSY'}); return end
    local settings, err = update(data)
    cb({ok=settings~=nil, error=err, settings=settings})
end)
RegisterNUICallback('close', function(_, cb) close('CLOSED'); cb({ok=true}) end)
RegisterNUICallback('edit', function(_, cb)
    if current and not current.capturing then edit(not current.editing) end
    cb({ok=current~=nil})
end)
RegisterNUICallback('focus', function(_, cb) cb({ok=focus()}) end)
RegisterNUICallback('capture', function(_, cb)
    local ok, err = capture()
    cb({ok=ok, error=err})
end)
RegisterNUICallback('overlayHidden', function(data, cb)
    if current and current.attempt and type(data)=='table' and data.id==current.attempt.id then
        current.attempt.hidden = true
    end
    cb({ok=true})
end)
AddEventHandler('flecity_camera:released', function(token, owner, reason)
    if current and current.token == token and owner == resource then
        close(reason)
        if reason ~= 'CLOSED' then notify('カメラを終了しました: '..tostring(reason)) end
    end
end)
AddEventHandler('onClientResourceStop', function(stopped)
    if stopped == resource then close('RESOURCE_STOPPED') end
end)

CreateThread(function()
    while true do
        local session = current
        if not session then Wait(200)
        else
            Wait(0)
            if PlayerPedId() ~= session.ped or IsEntityDead(session.ped)
                or IsPedInAnyVehicle(session.ped, false) or IsPauseMenuActive()
                or not DoesCamExist(session.cam) or GetRenderingCam() ~= session.cam then
                close('INTERRUPTED')
            else
                DisablePlayerFiring(PlayerId(), true)
                for _,control in ipairs({1,2,24,25,30,31,21,22,23,37,44,75,140,141,142,199,200,201,202,241,242}) do
                    DisableControlAction(0, control, true)
                end
                HideHudAndRadarThisFrame()
                SetEntityLocallyInvisible(session.ped) -- Per-frame; no permanent visibility/freeze change.
                if not session.editing and not session.capturing then
                    local rotation = GetCamRot(session.cam, 2)
                    local scale = session.settings.fov / 55
                    local pitch = math.max(-80, math.min(80, rotation.x - GetDisabledControlNormal(0,2)*7*scale))
                    local yaw = rotation.z - GetDisabledControlNormal(0,1)*7*scale
                    SetCamRot(session.cam, pitch, 0.0, yaw, 2)
                    if IsDisabledControlJustPressed(0,37) then edit(true) end
                    if IsDisabledControlJustPressed(0,200) or IsDisabledControlJustPressed(0,202) then close('CLOSED') end
                    if IsDisabledControlJustPressed(0,201) then capture() end
                    if IsDisabledControlJustPressed(0,23) then focus() end
                    if IsDisabledControlJustPressed(0,241) then update({fov=math.max(20,session.settings.fov-2)}) end
                    if IsDisabledControlJustPressed(0,242) then update({fov=math.min(85,session.settings.fov+2)}) end
                end
                -- Head-mounted, not a free camera: no teleport or remote scene streaming.
                if current == session then
                    local head = GetPedBoneCoords(session.ped, 31086, 0.0, 0.0, 0.08)
                    local offset = direction(GetCamRot(session.cam,2))*0.12
                    SetCamCoord(session.cam, head.x+offset.x, head.y+offset.y, head.z+offset.z)
                end
            end
        end
    end
end)
