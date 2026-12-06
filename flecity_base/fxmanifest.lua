fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'Flecity'
description 'BASE - shared workspace app for LB Phone'
version '0.11.0-dev'

shared_script 'config.lua'

ui_page 'web/screen/index.html'

client_script 'client/main.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/framework.lua',
    'server/database.lua',
    'server/custom_fields.lua',
    'server/main.lua'
}

files {
    'web/**/*',
    'sql/*.sql'
}

dependencies {
    'lb-phone',
    'oxmysql',
    'qbx_core'
}
