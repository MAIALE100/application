-- The real BASE client bridge with FiveM/LB Phone mocked; never starts a client.
local callback, events, timers = nil, {}, {}
local messages, focuses, forwarded, returned = {}, {}, {}, 0
local phoneState = 'started'
FlecityBaseConfig = {App={identifier='base',name='BASE',ui='web/index.html',icon='web/icon.webp'}}
GetCurrentResourceName = function() return 'flecity_base' end
GetGameTimer = function() return 123 end
GetResourceState = function(resource) return resource == 'lb-phone' and phoneState or 'started' end
GetResourceMetadata = function() return 'test' end
Wait = function() end
CreateThread = function(fn) fn() end
SetTimeout = function(_, fn) timers[#timers+1] = fn end
SendNUIMessage = function(message) messages[#messages+1] = message end
SetNuiFocus = function(keyboard, mouse) focuses[#focuses+1] = {keyboard, mouse} end
SetNuiFocusKeepInput = function() end
AddEventHandler = function(name, fn) events[name] = fn end
RegisterNUICallback = function(_, fn) callback = fn end
exports = {['lb-phone']={
    AddCustomApp = function() return true end,
    RemoveCustomApp = function() end,
    AwaitCallback = function(_, name, payload) forwarded[#forwarded+1] = {name, payload}; return {ok=true} end,
    ToggleOpen = function(_, open) assert(open); returned = returned + 1 end,
    SendCustomAppMessage = function(_, app, message) assert(app == 'base' and message.type == 'baseScreenReturn') end
}}

assert(loadfile('flecity_base/client/main.lua'))()
local function request(action, surface, lease, payload)
    local result
    callback({action=action,surface=surface,lease=lease,payload=payload}, function(value) result=value end)
    assert(result, 'missing NUI response')
    return result
end

local opened = request('screenOpen','phone','',{workspaceId=7,tab='members'})
assert(opened.ok and opened.lease == '123-1')
assert(messages[#messages].type == 'baseScreenOpen' and messages[#messages].workspaceId == 7)
assert(#focuses == 0, 'screen must not take focus before the iframe is ready')
assert(request('workspaceInvite','phone','',{workspaceId=7}).error == 'APP_SUSPENDED')
assert(#forwarded == 0, 'parked phone must not write')
assert(request('bootstrap','expanded','wrong').error == 'APP_SUSPENDED')
assert(request('bootstrap','expanded',opened.lease).ok and #forwarded == 1)
assert(request('screenReady','expanded','wrong').error == 'STALE_SCREEN' and #focuses == 0)
assert(request('screenReady','expanded',opened.lease).ok and focuses[#focuses][1] == true)
assert(request('screenClose','expanded','wrong').error == 'STALE_SCREEN')
assert(request('screenClose','expanded',opened.lease).ok and focuses[#focuses][1] == false)
assert(messages[#messages].type == 'baseScreenHide' and returned == 1)
assert(request('bootstrap','phone','').ok)

local second = request('screenOpen','phone','',{workspaceId=7})
assert(second.ok and #focuses == 2)
timers[#timers]() -- iframe never reported ready
assert(messages[#messages].type == 'baseScreenHide' and #focuses == 2 and returned == 2)
assert(request('screenReady','expanded',second.lease).error == 'STALE_SCREEN')

local third = request('screenOpen','phone','',{workspaceId=7})
assert(third.ok)
assert(request('screenReady','expanded',third.lease).ok)
phoneState = 'stopped'
events.onClientResourceStop('lb-phone')
assert(messages[#messages].type == 'baseScreenHide' and focuses[#focuses][1] == false and returned == 2)
assert(request('screenClose','expanded',third.lease).error == 'STALE_SCREEN')
phoneState = 'started'
local fourth = request('screenOpen','phone','',{workspaceId=7})
assert(fourth.ok and request('screenReady','expanded',fourth.lease).ok)
events.onResourceStop('flecity_base')
assert(messages[#messages].type == 'baseScreenHide' and focuses[#focuses][1] == false)
print('BASE client large-screen bridge: PASS')
