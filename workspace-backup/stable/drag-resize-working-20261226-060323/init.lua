require("zoxide"):setup({
    update_db = false,
})

require("git"):setup()

require("starship"):setup()

require("sshfs"):setup()

-- Zellij: сохраняем текущий каталог Yazi для синхронизации с Zsh
local zellij_session = os.getenv("ZELLIJ_SESSION_NAME")

if zellij_session and zellij_session ~= "" then
    local session_key = zellij_session:gsub("[^%w_-]", "_")

    ps.sub("cd", function()
        local cwd = tostring(cx.active.current.cwd)

        ya.async(function()
            local cache_dir = os.getenv("HOME") .. "/.cache/yazi"
            fs.create("dir_all", Url(cache_dir))

            local path = cache_dir .. "/zellij-cwd-" .. session_key
            local ok, err = fs.write(Url(path), cwd .. "\n")

            if not ok then
                ya.err("Zellij cwd sync: " .. tostring(err))
            end
        end)
    end)
end

-- Индикатор свободного места на текущем разделе
Status:children_add(function()
    local cwd = tostring(cx.active.current.cwd)
    local quoted = "'" .. cwd:gsub("'", "'\\''") .. "'"

    local pipe = io.popen(
        "df -hP -- " .. quoted .. " 2>/dev/null | awk 'NR==2 {print $4}'"
    )

    if not pipe then return "" end

    local free = pipe:read("*l")
    pipe:close()

    if not free or free == "" then return "" end

    return ui.Span("  " .. free .. " свободно"):fg("#89b4fa")
end, 1500, Status.RIGHT)

-- Workspace: единый список мест
local workspace = require("workspace")
workspace:setup()

-- Передаём места и постоянное избранное Workspace в Bunny
local bunny_hops = {}
local used_keys = {}

for _, place in ipairs(workspace.places) do
    table.insert(bunny_hops, {
        key = place.key,
        path = place.path,
        desc = place.name,
    })
    used_keys[place.key] = true
end

-- Свободные клавиши для FAVORITES (без цифр, зарезервированных вкладками Bunny)
local favorite_keys = {
    "!", "@", "#", "$", "%", "^", "&", "*", "(", ")",
    "-", "_", "=", "+", "[", "]", "{", "}", ";", ":",
    ",", ".", "/", "?", "a", "b", "c", "e", "f", "g",
    "j", "k", "l", "n", "o", "q", "r", "s", "t", "u",
    "x", "y", "z",
}

local favorites_file = (os.getenv("HOME") or "") .. "/.config/yazi/workspace-favorites.json"
local file = io.open(favorites_file, "r")

if file then
    local content = file:read("*a")
    file:close()

    local ok, favorites = pcall(ya.json_decode, content)

    if ok and type(favorites) == "table" then
        local key_index = 1
        local known_paths = {}

        for _, place in ipairs(workspace.places) do
            known_paths[place.path] = true
        end

        for _, favorite in ipairs(favorites) do
            if type(favorite) == "table"
                and type(favorite.path) == "string"
                and favorite.path ~= ""
                and not known_paths[favorite.path]
            then
                while key_index <= #favorite_keys
                    and used_keys[favorite_keys[key_index]]
                do
                    key_index = key_index + 1
                end

                if key_index > #favorite_keys then
                    break
                end

                local key = favorite_keys[key_index]
                key_index = key_index + 1
                used_keys[key] = true
                known_paths[favorite.path] = true

                table.insert(bunny_hops, {
                    key = key,
                    path = favorite.path,
                    desc = favorite.name or favorite.path,
                })
            end
        end
    end
end

-- Bunny: быстрые переходы и закладки
require("bunny"):setup({
    hops = bunny_hops,
    desc_strategy = "path",
    ephemeral = true,
    tabs = true,
    notify = false,
    fuzzy_cmd = "fzf",
})
