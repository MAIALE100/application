-- Run with Lua 5.4 from the repository root; no server or database is touched.
dofile('flecity_base/config.lua')
dofile('flecity_base/server/database.lua')
dofile('flecity_base/server/custom_fields.lua')

local callbacks = {}
GetCurrentResourceName = function() return 'flecity_base' end
GetResourceState = function() return 'started' end
GetResourceMetadata = function() return '0.11.0-dev' end
IsPlayerAceAllowed = function() return false end
RegisterCommand = function() end
AddEventHandler = function() end
Wait = function() end
CreateThread = function(fn) fn() end
exports = {['lb-phone']={RegisterCallback=function(_, name, fn) callbacks[name]=fn end}}
FlecityBaseFramework = {
    GetIdentifier=function(source) return source == 1 and 'OWNER' or 'INVITEE' end,
    GetCharacterName=function(source) return source == 1 and 'Owner' or 'Invitee' end,
    GetJob=function() return nil end,
    IsReady=function() return true end
}
FlecityBaseDatabase.Ensure = function() return true end
FlecityBaseDatabase.Selftest = function() return true end
MySQL = {
    ready=function(fn) fn() end,
    single={await=function(sql)
        if sql:find('JOIN flecity_base_members', 1, true) then
            return {id=7, name='Shared BASE', owner_citizenid='OWNER', role='owner', is_personal=0}
        end
        return nil
    end},
    query={await=function(sql)
        if sql:find('FROM flecity_base_members m', 1, true) then return {{id=7, name='Shared BASE'}} end
        return {}
    end}
}

local steps
MySQL.startTransaction = function(callback)
    local count = 0
    local result = callback(function(sql)
        count = count + 1
        local step = assert(steps[count], 'unexpected transaction query')
        assert(sql:find(step[1], 1, true), 'query order changed: '..sql)
        return {step[2], {}} -- oxmysql/mysql2 [rows or header, fields]
    end)
    assert(count == #steps, 'transaction stopped at the wrong query')
    return result == true
end

dofile('flecity_base/server/main.lua')
local invite = assert(callbacks['flecity_base:workspaceInvite'])
local accept = assert(callbacks['flecity_base:inviteAccept'])

steps = {
    {'FROM flecity_base_workspaces WHERE id=? FOR UPDATE', {{id=7}}},
    {'COUNT(*) AS total FROM flecity_base_members', {{total=1}}},
    {'SELECT citizenid FROM flecity_base_members', {}},
    {'UPDATE flecity_base_invites', {affectedRows=0}},
    {'COUNT(*) AS total FROM flecity_base_invites', {{total=0}}},
    {'INSERT INTO flecity_base_invites', {insertId=41, affectedRows=1}}
}
local created = invite(1, {workspaceId=7, citizenid='INVITEE'})
assert(created.ok and created.inviteId == 41, 'invite creation failed with mysql2 tuples')

steps = {
    {'FROM flecity_base_invites', {{workspace_id=7}}},
    {'FROM flecity_base_workspaces WHERE id=? FOR UPDATE', {{id=7}}},
    {'FROM flecity_base_invites', {{id=41, workspace_id=7, inviter_citizenid='OWNER'}}},
    {'COUNT(*) AS total FROM flecity_base_members', {{total=1}}},
    {'SELECT citizenid FROM flecity_base_members', {}},
    {'INSERT INTO flecity_base_members', {insertId=0, affectedRows=1}},
    {"UPDATE flecity_base_invites SET status='accepted'", {affectedRows=1}}
}
assert(accept(2, {inviteId=41}).ok, 'invite acceptance failed with mysql2 tuples')

steps[7][2] = {affectedRows=0}
local rejected = accept(2, {inviteId=41})
assert(not rejected.ok and rejected.error == 'INVITE_NOT_FOUND', 'failed acceptance must roll back')

print('BASE invite transaction tuple regression: PASS')
