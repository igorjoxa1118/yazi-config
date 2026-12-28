
local get_hovered = ya.sync(function()
    local h = cx.active.current.hovered
    return h and tostring(h.url) or nil
end)

local audio_extensions = {
    mp3 = true,
    flac = true,
    wav = true,
    ogg = true,
    opus = true,
    m4a = true,
    aac = true,
    wma = true,
    ape = true,
    alac = true,
    aiff = true,
    mid = true,
    midi = true,
    mod = true,
    tracker = true,
}

local function entry()
    local path = get_hovered()

    if not path then
        return
    end

    local ext = path:match("%.([^./]+)$")
    ext = ext and ext:lower() or ""

    if audio_extensions[ext] then
        ya.emit("plugin", { "audio-players" })
    else
        ya.emit("plugin", { "open-with-menu" })
    end
end

return {
    entry = entry,
}
