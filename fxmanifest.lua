fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-lapraces'
author 'Vanta Core (based on qb-lapraces by Kakarot)'
description 'Street races for Vanta Core: tracks recorded and races run by the server, entry fees and prizes, checked lap times'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-lapraces'

-- Resources that use qb-lapraces's names (qb-phone's racing app) keep working.
provide 'qb-lapraces'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'config.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}
client_script 'client/main.lua'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/vanta.css',
    'html/races.css',
    'html/app.js',
}

dependencies {
    'vanta-core',
    'oxmysql',
}
