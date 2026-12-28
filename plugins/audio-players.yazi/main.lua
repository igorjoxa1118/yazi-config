
local players = {
    ["DeaDBeeF"] = "deadbeef %s",
    ["Lollypop"] = "lollypop %s",
    ["Strawberry"] = "strawberry %s",
    ["SMPlayer"] = "smplayer %s",
    ["MPlayer"] = "mplayer %s",
    ["MPV"] = "mpv --player-operation-mode=pseudo-gui -- %s",
    ["VLC"] = "vlc --started-from-file %s",
}

local function entry()
    local menu = [[
printf '%s\n' \
    'DeaDBeeF' \
    'Lollypop' \
    'Strawberry' \
    'SMPlayer' \
    'MPlayer' \
    'MPV' \
    'VLC' | rofi -dmenu -i -p 'Play with' -no-custom \
    -theme "$HOME/.config/rofi/themes/catppuccin-mocha-blue.rasi"
]]

    local output, err = Command("sh")
        :arg({ "-c", menu })
        :output()

    if not output then
        ya.notify({
            title = "Audio players",
            content = tostring(err),
            level = "error",
            timeout = 5,
        })
        return
    end

    local choice = output.stdout:gsub("%s+$", "")
    local command = players[choice]

    if not command then
        return
    end

    ya.emit("shell", {
        command,
        orphan = true,
    })
end

return {
    entry = entry,
}
