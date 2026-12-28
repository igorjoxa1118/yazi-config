
local function entry()
    local menu = [[
find "$HOME/.local/share/applications" /usr/local/share/applications /usr/share/applications \
    -type f -name '*.desktop' 2>/dev/null |
while IFS= read -r file; do
    name=$(awk -F= '
        /^\[Desktop Entry\]$/ { section=1; next }
        /^\[/ { if (section) exit }
        section && /^Name=/ { sub(/^Name=/, ""); name=$0 }
        section && /^NoDisplay=true/ { hidden=1 }
        section && /^Hidden=true/ { hidden=1 }
        section && /^Type=/ && $0 != "Type=Application" { hidden=1 }
        END { if (name != "" && !hidden) print name }
    ' "$file")

    if [ -n "$name" ]; then
        id=$(basename "$file" .desktop)
        printf '%s\t%s\n' "$id" "$name"
    fi
done |
sort -t "$(printf '\t')" -k2 |
rofi -dmenu -i -p 'Open with' -no-custom \
    -display-columns 2 -format s \
    -theme "$HOME/.config/rofi/themes/catppuccin-mocha-blue.rasi"
]]

    local output, err = Command("sh")
        :arg({ "-c", menu })
        :output()

    if not output then
        ya.notify({
            title = "Open with",
            content = tostring(err),
            level = "error",
            timeout = 5,
        })
        return
    end

    local choice = output.stdout:gsub("%s+$", "")
    if choice == "" then
        return
    end

    local desktop_id = choice:match("^([^\t]+)")
    if not desktop_id then
        return
    end

    ya.emit("shell", {
        'gtk-launch "' .. desktop_id .. '" %s',
        orphan = true,
    })
end

return {
    entry = entry,
}
