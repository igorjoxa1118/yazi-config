--- @sync entry

local M = {
    focus = "current",
    selected_index = 1,
    entries = {},
    scroll_offset = 0,
    sidebar_width = 24,
}

local Sidebar = {
    _id = "workspace-sidebar",
}

local home = os.getenv("HOME") or ""
local favorites_file = home .. "/.config/yazi/workspace-favorites.json"
local width_file = home .. "/.config/yazi/workspace-width"

-- Системная корзина XDG
local data_home = os.getenv("XDG_DATA_HOME")
    or (home .. "/.local/share")

local trash_files = data_home .. "/Trash/files"
local trash_info = data_home .. "/Trash/info"

M.trash_count = 0
M.trash_scan_pending = false
M.trash_scan_at = 0

local function load_sidebar_width()
    local file = io.open(width_file, "r")
    if not file then return end

    local value = tonumber(file:read("*a"))
    file:close()

    if value then
        M.sidebar_width = math.max(16, math.min(40, math.floor(value)))
    end
end

local function save_sidebar_width()
    local file = io.open(width_file, "w")
    if not file then
        notify("Workspace", "Не удалось сохранить ширину", "warn")
        return false
    end

    file:write(tostring(M.sidebar_width))
    file:close()
    return true
end

-- Единая геометрия всех вертикальных разделителей.
local function shortened_vertical_area(area)
    return area {
        y = area.y + 1,
        h = math.max(0, area.h - 2),
    }
end

-- Перетаскиваемая граница Workspace | Current
local WorkspaceDivider = {
    _id = "workspace-divider",
}

function WorkspaceDivider:new(area, origin_x, max_width)
    return setmetatable({
        _area = area,
        _origin_x = origin_x,
        _max_width = max_width,
    }, { __index = self })
end

function WorkspaceDivider:reflow()
    return { self }
end

function WorkspaceDivider:redraw()
    return {
        ui.Bar(ui.Edge.RIGHT)
            :area(shortened_vertical_area(self._area))
            :style(th.mgr.border_style),
    }
end

-- Общий компонент визуальных границ панелей.
local PanelBorders = {
    _id = "workspace-panel-borders",
}

function PanelBorders:new(bars)
    return setmetatable({ _bars = bars }, { __index = self })
end

function PanelBorders:reflow()
    return {}
end

function PanelBorders:redraw()
    return self._bars
end

function WorkspaceDivider:click(event, up) end

function WorkspaceDivider:drag(event)
    if event.type ~= "legacy" then
        return
    end

    local new_width = math.max(
        16,
        math.min(
            self._max_width,
            event.x - self._origin_x + 1
        )
    )

    if new_width ~= M.sidebar_width then
        M.sidebar_width = new_width
        save_sidebar_width()
        ui.render()
    end
end

-- Верхняя двухстрочная панель Workspace
-- Нижняя панель подсказок Workspace / Current
local WorkspaceCommandBar = {
    _id = "workspace-command-bar",
}

function WorkspaceCommandBar:new(area)
    return setmetatable({ _area = area }, { __index = self })
end

function WorkspaceCommandBar:reflow()
    return { self }
end

function WorkspaceCommandBar:redraw()
    local hints

    if M.focus == "workspace" then
        hints = {
            { "↑↓", "Select" },
            { "Enter", "Open" },
            { "Del", "Remove favorite" },
            { "Alt←/→", "Resize" },
            { "Tab", "Focus / Pane" },
        }
    else
        hints = {
            { "↑↓", "Navigate" },
            { "Enter", "Open" },
            { "s", "Search" },
            { "Ctrl+Space", "Help" },
            { "e", "Open with" },
            { "~", "Tasks" },
            { "\\", "2 panes" },
            { "Tab", "Focus / Pane" },
        }
    end

    local spans = { ui.Span("  "):fg("#6c7086") }

    for index, hint in ipairs(hints) do
        if index > 1 then
            spans[#spans + 1] = ui.Span("   ·   "):fg("#6c7086")
        end
        spans[#spans + 1] = ui.Span(hint[1]):fg("#89b4fa"):bold()
        spans[#spans + 1] = ui.Span(" " .. hint[2]):fg("#cdd6f4")
    end

    return { ui.Line(spans):area(self._area) }
end

-- Нижняя панель Processes: штатный индикатор Yazi.
local ProcessesPanel = {
    _id = "workspace-processes-panel",
}

function ProcessesPanel:new(area)
    return setmetatable({ _area = area }, { __index = self })
end

function ProcessesPanel:reflow()
    return { self }
end

function ProcessesPanel:redraw()
    local area = self._area
    local rows = {}

    rows[#rows + 1] = ui.Line({
        ui.Span("  PROCESSES"):fg("#89b4fa"):bold(),
    }):area(area { y = area.y, h = 1 })

    local summary = cx.tasks and cx.tasks.summary

    if not summary or (tonumber(summary.total) or 0) == 0 then
        if area.h > 1 then
            rows[#rows + 1] = ui.Line({
                ui.Span("  No background tasks"):fg("#6c7086"),
            }):area(area { y = area.y + 1, h = 1 })
        end
        return rows
    end

    if area.h > 1 and area.w > 4 then
        local x = area.x + 2
        local y = area.y + 1
        local width = area.w - 4
        local height = 1

        local gauge_area = ui.Rect {
            x = x,
            y = y,
            w = width,
            h = height,
        }

        local gauge = ui.Gauge():area(gauge_area)

        if summary.failed == 0 then
            gauge:gauge_style(th.status.progress_normal)
        else
            gauge:gauge_style(th.status.progress_error)
        end

        local percent = summary.percent or 0
        local label = string.format("%3d%%, %d left",
            math.floor(percent),
            summary.total - summary.success
        )

        rows[#rows + 1] = ui.Clear(gauge_area)
        rows[#rows + 1] = gauge
            :percent(percent)
            :label(ui.Span(label):style(th.status.progress_label))
    end

    return rows
end

local WorkspaceHeader = {
    _id = "workspace-header",
}

function WorkspaceHeader:new(area)
    return setmetatable({
        _area = area,
        _title_area = area { h = 1 },
        _path_area = area { y = area.y + 1, h = 1 },
    }, { __index = self })
end

function WorkspaceHeader:reflow()
    return { self }
end

function WorkspaceHeader:redraw()
    local title = ui.Line({
        ui.Span("  WORKSPACE"):fg("#b4befe"):bold(),
        ui.Span("  /  "):fg("#585b70"),
        ui.Span(string.rep("─", math.max(1, self._area.w - 16)))
            :fg("#45475a"),
    }):area(self._title_area)

    local path = ui.Line({
        ui.Span("    "):fg("#89b4fa"):bold(),
        ui.Span(ya.readable_path(tostring(cx.active.current.cwd)))
            :fg("#a6adc8"),
    }):area(self._path_area)

    return { title, path }
end

local places = {
    { key = "h", name = "Домашняя папка", path = home },
    { key = "w", name = "Рабочий стол", path = home .. "/Рабочий стол" },
    { key = "d", name = "Загрузки", path = home .. "/Загрузки" },
    { key = "D", name = "Документы", path = home .. "/Документы" },
    { key = "i", name = "Изображения", path = home .. "/Изображения" },
    { key = "v", name = "Видео", path = home .. "/Видео" },
    { key = "m", name = "Музыка", path = home .. "/Музыка" },
    { key = "p", name = "Проекты", path = home .. "/Проекты" },
}

M.places = places

local favorites = {}

local function notify(title, content, level)
    ya.notify({
        title = title,
        content = content,
        timeout = 3,
        level = level or "info",
    })
end

-- Подсчёт элементов штатной виртуальной корзины Yazi.
local finish_trash_scan = ya.sync(function(_, count)
    if count ~= nil then
        M.trash_count = count
    end
    M.trash_scan_pending = false
    ui.render()
end)

local function refresh_trash_count(force)
    local now = os.time()

    if M.trash_scan_pending then
        return
    end

    if not force and now - M.trash_scan_at < 5 then
        return
    end

    M.trash_scan_pending = true
    M.trash_scan_at = now

    ya.async(function()
        local entries = fs.trash.list()
        finish_trash_scan(entries and #entries or nil)
    end)
end

local function load_favorites()
    local file = io.open(favorites_file, "r")

    if not file then
        favorites = {}
        return
    end

    local content = file:read("*a")
    file:close()

    if not content or content == "" then
        favorites = {}
        return
    end

    local ok, decoded = pcall(ya.json_decode, content)

    if ok and type(decoded) == "table" then
        favorites = decoded
    else
        favorites = {}
        notify("Workspace", "Не удалось прочитать список избранного", "warn")
    end
end

local function save_favorites()
    local ok, encoded = pcall(ya.json_encode, favorites)

    if not ok then
        notify("Workspace", "Не удалось сформировать JSON", "error")
        return false
    end

    local file, err = io.open(favorites_file, "w")

    if not file then
        notify("Workspace", "Не удалось сохранить избранное: " .. tostring(err), "error")
        return false
    end

    file:write(encoded)
    file:close()
    return true
end

local function folder_name(path)
    return path:match("([^/]+)/?$") or path
end

local function add_favorite(path)
    for _, favorite in ipairs(favorites) do
        if favorite.path == path then
            notify("Workspace", "Эта папка уже в избранном")
            return
        end
    end

    table.insert(favorites, {
        name = folder_name(path),
        path = path,
    })

    if save_favorites() then
        notify("Workspace", "Добавлено в избранное: " .. folder_name(path))
        ui.render()
    end
end

local remove_favorite_sync = ya.sync(function(_, path)
    for index, favorite in ipairs(favorites) do
        if favorite.path == path then
            table.remove(favorites, index)

            if not save_favorites() then
                table.insert(favorites, index, favorite)
                return
            end

            M.selected_index = math.min(
                M.selected_index,
                #places + #favorites + 1
            )

            notify("Workspace", "Удалено из избранного: " .. favorite.name)
            ui.render()
            return
        end
    end
end)

local function add_current_folder()
    local path = tostring(cx.active.current.cwd)
    local hovered = cx.active.current.hovered

    if hovered and hovered.cha and hovered.cha.is_dir then
        path = tostring(hovered.url)
    end

    add_favorite(path)
end

local open_usb_drive

local function activate_entry(index)
    local entry = M.entries[index]
    if not entry then return end

    if entry.kind == "place" or entry.kind == "favorite" then
        ya.emit("cd", { Url(entry.value.path) })
    elseif entry.kind == "usb" then
        open_usb_drive(entry.value)
    elseif entry.kind == "trash" then
        refresh_trash_count(true)
        ya.emit("plugin", { "trash" })
    elseif entry.kind == "add" then
        add_current_folder()
    end
end

function Sidebar:new(area)
    return setmetatable({
        _area = area,
        _entry_rows = {},
    }, { __index = self })
end

function Sidebar:reflow()
    return { self }
end

-- Снимок внутреннего Clipboard Yazi.
-- cx.yanked читается только в синхронном контексте.
local clipboard_snapshot = ya.sync(function(_)
    local items = {}

    for _, file in pairs(cx.yanked) do
        items[#items + 1] = file.name
    end

    return {
        count = #cx.yanked,
        is_cut = cx.yanked.is_cut,
        items = items,
    }
end)

-- Правая нижняя панель Clipboard.
local ClipboardPanel = {
    _id = "workspace-clipboard-panel",
}

function ClipboardPanel:new(area)
    return setmetatable({ _area = area }, { __index = self })
end

function ClipboardPanel:reflow()
    return { self }
end

function ClipboardPanel:redraw()
    local area = self._area
    local clipboard = clipboard_snapshot()
    local rows = {}

    local function add(spans)
        if #rows >= area.h then return end

        rows[#rows + 1] = ui.Line(spans):area(
            area { y = area.y + #rows, h = 1 }
        )
    end

    add({
        ui.Span("  CLIPBOARD"):fg("#94e2d5"):bold(),
    })

    if clipboard.count == 0 then
        add({
            ui.Span("  Empty"):fg("#6c7086"),
        })
        return rows
    end

    local mode = clipboard.is_cut and "CUT" or "COPY"
    local mode_color = clipboard.is_cut and "#fab387" or "#a6e3a1"
    local suffix = clipboard.count == 1 and " item" or " items"

    add({
        ui.Span("  " .. mode):fg(mode_color):bold(),
        ui.Span("  ·  " .. clipboard.count .. suffix):fg("#cdd6f4"),
    })

    local visible = math.min(
        #clipboard.items,
        math.max(0, area.h - 3)
    )

    for index = 1, visible do
        add({
            ui.Span("  • "):fg("#6c7086"),
            ui.Span(ui.printable(clipboard.items[index])):fg("#cdd6f4"),
        })
    end

    if clipboard.count > visible then
        add({
            ui.Span("  + " .. (clipboard.count - visible) .. " more")
                :fg("#6c7086"),
        })
    end

    return rows
end

-- Обнаружение USB-дисков, включая ещё не смонтированные.
M.usb_drives = M.usb_drives or {}
M.usb_scan_pending = false
M.usb_scan_again = false
M.usb_scan_at = 0

local refresh_usb_drives

local finish_usb_scan = ya.sync(function(_, devices)
    M.usb_drives = devices
    M.usb_scan_pending = false
    ui.render()

    if M.usb_scan_again then
        M.usb_scan_again = false
        refresh_usb_drives(true)
    end
end)

refresh_usb_drives = function(force)
    local now = os.time()

    if M.usb_scan_pending then
        if force then
            M.usb_scan_again = true
        end
        return
    end

    if not force and now - M.usb_scan_at < 30 then
        return
    end

    M.usb_scan_pending = true
    M.usb_scan_at = now

    ya.async(function()
        local output = Command("lsblk")
            :arg({
                "--json",
                "--paths",
                "--output",
                "NAME,TRAN,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINTS,MODEL",
            })
            :output()

        local devices = {}

        if output and output.status.success then
            local ok, data = pcall(ya.json_decode, output.stdout)

            if ok and type(data) == "table" then
                for _, node in ipairs(data.blockdevices or {}) do
                    if node.type == "disk" and node.tran == "usb" then
                        local drive = {
                            drive_device = node.name,
                            partitions = {},
                            icon = "󰋊",
                            color = "#94e2d5",
                        }

                        local model = node.model
                            or node.name:match("([^/]+)$")
                            or node.name

                        drive.name = model .. " · " .. (node.size or "?")

                        local children = node.children or {}

                        if #children == 0 and node.fstype then
                            children = { node }
                        end

                        for _, part in ipairs(children) do
                            if part.type == "part" or part.fstype then
                                local mountpoint

                                for _, point in ipairs(part.mountpoints or {}) do
                                    if type(point) == "string"
                                        and point ~= ""
                                        and point ~= "[SWAP]"
                                    then
                                        mountpoint = point
                                        break
                                    end
                                end

                                drive.partitions[#drive.partitions + 1] = {
                                    device = part.name,
                                    fstype = part.fstype,
                                    label = part.label,
                                    size = part.size,
                                    mountpoint = mountpoint,
                                }

                                if mountpoint and not drive.path then
                                    drive.path = mountpoint
                                end
                            end
                        end

                        if node.size == "0B" then
                            drive.name = drive.name .. " · не готов"
                        elseif #drive.partitions == 0 then
                            drive.name = drive.name .. " · нет разделов"
                        elseif not drive.path then
                            drive.name = drive.name .. " · не смонтирован"
                        end

                        devices[#devices + 1] = drive
                    end
                end
            end
        end

        finish_usb_scan(devices)
    end)
end

open_usb_drive = function(drive)
    ya.async(function()
        if not drive then return end

        for _, part in ipairs(drive.partitions or {}) do
            if part.mountpoint then
                ya.emit("cd", { Url(part.mountpoint) })
                return
            end
        end

        local target

        for _, part in ipairs(drive.partitions or {}) do
            if part.fstype then
                target = part
                break
            end
        end

        if not target then
            notify(
                "USB",
                "Устройство пока недоступно. Проверь подключение и состояние диска.",
                "warn"
            )
            return
        end

        local result = Command("udisksctl")
            :arg({ "mount", "--block-device", target.device })
            :output()

        if not result or not result.status.success then
            local message = result
                and (result.stderr ~= "" and result.stderr or result.stdout)
                or "Не удалось выполнить mount"

            notify("USB: ошибка монтирования", message, "error")
            refresh_usb_drives(true)
            return
        end

        local mountpoint = (result.stdout or ""):match(" at (.+)%.$")

        if mountpoint then
            notify("USB", "Накопитель смонтирован")
            ya.emit("cd", { Url(mountpoint) })
        else
            notify(
                "USB",
                "Монтирование выполнено, но путь не удалось определить. Обнови список.",
                "warn"
            )
        end

        refresh_usb_drives(true)
    end)
end

local function eject_usb_drive(drive)
    if not drive then return end

    ya.async(function()
        local answer = ya.confirm {
            pos = { "center", w = 58, h = 10 },
            title = "Безопасное извлечение USB",
            body = "Извлечь «" .. drive.name .. "»?\n"
                .. "Все смонтированные разделы будут размонтированы,\n"
                .. "затем будет отключён весь USB-диск.",
        }

        if not answer then return end

        for _, part in ipairs(drive.partitions or {}) do
            if part.mountpoint then
                local result = Command("udisksctl")
                    :arg({
                        "unmount",
                        "--block-device",
                        part.device,
                    })
                    :output()

                if not result or not result.status.success then
                    local message = result
                        and (result.stderr ~= "" and result.stderr or result.stdout)
                        or "Не удалось размонтировать раздел"

                    notify(
                        "USB: извлечение остановлено",
                        "Не удалось размонтировать " .. part.device
                            .. ". Диск не отключён.\n" .. message,
                        "error"
                    )
                    refresh_usb_drives(true)
                    return
                end
            end
        end

        local result = Command("udisksctl")
            :arg({
                "power-off",
                "--block-device",
                drive.drive_device,
            })
            :output()

        if not result or not result.status.success then
            local message = result
                and (result.stderr ~= "" and result.stderr or result.stdout)
                or "Не удалось отключить устройство"

            notify(
                "USB: не удалось извлечь",
                "Разделы размонтированы, но отключение диска не удалось.\n"
                    .. message,
                "error"
            )
            refresh_usb_drives(true)
            return
        end

        notify("USB", "Накопитель безопасно отключён")
        refresh_usb_drives(true)
    end)
end

function Sidebar:redraw()
    refresh_usb_drives()
    refresh_trash_count()

    local cwd = tostring(cx.active.current.cwd)

    local C = {
        blue = "#89b4fa",
        lavender = "#b4befe",
        green = "#a6e3a1",
        yellow = "#f9e2af",
        text = "#cdd6f4",
        muted = "#6c7086",
        surface = "#313244",
        teal = "#94e2d5",
        peach = "#fab387",
        pink = "#f5c2e7",
        mauve = "#cba6f7",
        sapphire = "#74c7ec",
    }

    local place_icons = {
        h = { "", C.blue },
        w = { "", C.sapphire },
        d = { "", C.green },
        D = { "", C.yellow },
        i = { "", C.pink },
        v = { "", C.peach },
        m = { "", C.mauve },
        p = { "", C.teal },
    }

    local function header(text, color)
        return ui.Line(
            ui.Span("  " .. text):fg(color):bold()
        )
    end

    local function separator()
        return ui.Line(
            ui.Span("  " .. string.rep("─", math.max(1, self._area.w - 4)))
                :fg("#45475a")
        )
    end

    local fixed = {}
    local body = {}
    local body_entry_rows = {}

    M.entry_rows = {}
    M.entry_positions = {}
    M.entries = {}

    local function add_entry(kind, value, name, path, icon, icon_color)
        local index = #M.entries + 1

        M.entries[index] = {
            kind = kind,
            value = value,
        }

        local position = #body + 1
        M.entry_positions[index] = position
        body_entry_rows[position] = index

        local active = path and cwd == path
        local selected = M.focus == "workspace"
            and M.selected_index == index

        local prefix = selected and "  ▎ "
            or active and "  * "
            or "    "

        local bg = selected and "#45475a" or "reset"

        local prefix_color = selected and C.blue
            or active and C.green
            or C.muted

        local name_color = selected and "#f5f5ff"
            or active and C.green
            or C.text

        body[#body + 1] = ui.Line({
            ui.Span(prefix):fg(prefix_color):bg(bg):bold(),
            ui.Span(icon .. " "):fg(icon_color):bg(bg):bold(),
            ui.Span(name):fg(name_color):bg(bg),
        })
    end

    body[#body + 1] = header("PLACES", C.blue)

    for _, place in ipairs(places) do
        local icon = place_icons[place.key] or { "", C.text }

        add_entry(
            "place",
            place,
            place.name,
            place.path,
            icon[1],
            icon[2]
        )
    end

    body[#body + 1] = ui.Line("")
    body[#body + 1] = separator()

    add_entry(
        "trash",
        {
            path = trash_files,
            name = "Корзина",
        },
        "Корзина (" .. tostring(M.trash_count) .. ")",
        trash_files,
        "",
        C.peach
    )

    body[#body + 1] = ui.Line("")
    body[#body + 1] = separator()
    body[#body + 1] = header("FAVORITES", C.yellow)

    for _, favorite in ipairs(favorites) do
        add_entry(
            "favorite",
            favorite,
            favorite.name,
            favorite.path,
            "",
            C.yellow
        )
    end

    body[#body + 1] = ui.Line("")
    body[#body + 1] = separator()
    body[#body + 1] = header("DRIVES", C.teal)

    local drives = {
        {
            name = "System",
            path = "/",
            icon = "",
            color = C.blue,
        },
        {
            name = "EFI",
            path = "/boot/efi",
            icon = "",
            color = C.yellow,
        },
    }

    for _, drive in ipairs(drives) do
        add_entry(
            "place",
            drive,
            drive.name,
            drive.path,
            drive.icon,
            drive.color
        )
    end

    for _, drive in ipairs(M.usb_drives) do
        add_entry(
            "usb",
            drive,
            drive.name,
            drive.path,
            drive.icon,
            drive.color
        )
    end

    body[#body + 1] = ui.Line("")

    add_entry(
        "add",
        nil,
        "Add current folder",
        nil,
        "",
        C.green
    )

    local capacity = math.max(1, self._area.h - #fixed)
    local max_offset = math.max(0, #body - capacity)

    M.scroll_capacity = capacity
    M.max_scroll_offset = max_offset
    M.scroll_offset = math.max(
        0,
        math.min(M.scroll_offset or 0, max_offset)
    )

    local lines = {}

    for _, line in ipairs(fixed) do
        lines[#lines + 1] = line
    end

    local first = M.scroll_offset + 1
    local last = math.min(#body, M.scroll_offset + capacity)

    for body_row = first, last do
        local screen_row = #fixed + body_row - M.scroll_offset
        lines[#lines + 1] = body[body_row]

        local index = body_entry_rows[body_row]
        if index then
            M.entry_rows[screen_row] = index
        end
    end

    return {
        ui.List(lines):area(self._area),
    }
end

function Sidebar:scroll(event, step)
    if not step or step == 0 then
        return
    end

    local count = #M.entries
    if count == 0 then
        return
    end

    M.focus = "workspace"

    local direction = step > 0 and 1 or -1

    M.selected_index =
        ((M.selected_index - 1 + direction) % count) + 1

    local position = M.entry_positions
        and M.entry_positions[M.selected_index]

    if position then
        local capacity = M.scroll_capacity or 1
        local offset = M.scroll_offset or 0

        if position <= offset then
            M.scroll_offset = position - 1
        elseif position > offset + capacity then
            M.scroll_offset = position - capacity
        end

        M.scroll_offset = math.max(
            0,
            math.min(
                M.scroll_offset,
                M.max_scroll_offset or 0
            )
        )
    end

    ui.render()
end

function Sidebar:click(event, up)
    if up or not event.is_left then
        return
    end

    local row = event.y - self._area.y + 1
    local index = M.entry_rows and M.entry_rows[row]

    if index then
        M.focus = "workspace"
        M.selected_index = index
        activate_entry(index)
        ui.render()
    end
end

-- Keyboard handler:
-- Workspace: navigate through Sidebar.
-- Current: preserve normal Yazi navigation.

function M.entry(_, job)
    job = type(job) == "string" and { args = { job } } or job

    local action = job and job.args and job.args[1]

    if action == "up" or action == "down" then
        if M.focus == "workspace" then
            local count = #M.entries

            if count > 0 then
                local step = action == "up" and -1 or 1

                M.selected_index =
                    ((M.selected_index - 1 + step) % count) + 1

                local position = M.entry_positions
                    and M.entry_positions[M.selected_index]

                if position then
                    local capacity = M.scroll_capacity or 1
                    local offset = M.scroll_offset or 0

                    if position <= offset then
                        M.scroll_offset = position - 1
                    elseif position > offset + capacity then
                        M.scroll_offset = position - capacity
                    end

                    M.scroll_offset = math.max(
                        0,
                        math.min(
                            M.scroll_offset,
                            M.max_scroll_offset or 0
                        )
                    )
                end
            end

            ui.render()
        else
            ya.emit("arrow", { action == "up" and -1 or 1 })
        end

    elseif action == "narrow" or action == "widen" then
        local delta = action == "widen" and 2 or -2
        local new_width = math.max(
            16,
            math.min(40, M.sidebar_width + delta)
        )

        if new_width ~= M.sidebar_width then
            M.sidebar_width = new_width
            save_sidebar_width()
        end

        ui.render()

    elseif action == "enter" then
        if M.focus == "workspace" then
            activate_entry(M.selected_index)
            ui.render()
        else
            local hovered = cx.active.current.hovered

            ya.emit(
                hovered and hovered.cha.is_dir and "enter" or "open",
                { hovered = true }
            )
        end

    elseif action == "eject" then
        if M.focus ~= "workspace" then
            notify("USB", "Сначала переключи фокус на Workspace")
            return
        end

        local entry = M.entries[M.selected_index]

        if not entry or entry.kind ~= "usb" then
            notify("USB", "Выбери USB-накопитель в DRIVES")
            return
        end

        eject_usb_drive(entry.value)

    elseif action == "remove" then
        if M.focus ~= "workspace" then
            notify("Workspace", "Сначала переключи фокус на Workspace")
            return
        end

        local entry = M.entries[M.selected_index]

        if not entry or entry.kind ~= "favorite" then
            notify("Workspace", "Выбери папку в FAVORITES")
            return
        end

        local path = entry.value.path
        local name = entry.value.name

        ya.async(function()
            local answer = ya.confirm {
                pos = { "center", w = 52, h = 10 },
                title = "Удалить из избранного?",
                body = "Убрать «" .. name
                    .. "» из FAVORITES?\n"
                    .. "Папка на диске останется без изменений.",
            }

            if answer then
                remove_favorite_sync(path)
            end
        end)
    end
end

-- Информационная панель выбранного файла под Preview
local media_cache = {}
local media_pending = {}

local function media_cache_key(file)
    local cha = file.cha
    return tostring(file.url) .. "\0"
        .. tostring(cha.mtime or "") .. "\0"
        .. tostring(cha.len or "")
end

local is_current_media = ya.sync(function(_, key)
    local file = cx.active.current.hovered
    local current_key = file and media_cache_key(file) or nil
    return current_key == key
end)

local finish_media_job = ya.sync(function(_, key, info, store)
    media_pending[key] = nil

    if store then
        media_cache[key] = info or false

        local count = 0
        for _ in pairs(media_cache) do count = count + 1 end

        if count > 64 then
            for old_key in pairs(media_cache) do
                if old_key ~= key then
                    media_cache[old_key] = nil
                    break
                end
            end
        end
    end

    ui.render()
end)

local Metadata = {
    _id = "workspace-metadata",
}

function Metadata:new(area)
    return setmetatable({ _area = area }, { __index = self })
end

function Metadata:reflow()
    return { self }
end

function Metadata:redraw()
    local area = self._area
    local hovered = cx.active.current.hovered
    local rows = {}

    local C = {
        blue = "#89b4fa",
        lavender = "#b4befe",
        green = "#a6e3a1",
        yellow = "#f9e2af",
        peach = "#fab387",
        pink = "#f5c2e7",
        mauve = "#cba6f7",
        teal = "#94e2d5",
        text = "#cdd6f4",
        muted = "#6c7086",
    }

    local function add(icon, label, value, color)
        if #rows >= area.h then return end

        rows[#rows + 1] = ui.Line({
            ui.Span("  " .. icon .. "  "):fg(color or C.blue),
            ui.Span(label .. "  "):fg(C.muted),
            ui.Span(tostring(value)):fg(color or C.text),
        }):area(area { y = area.y + #rows, h = 1 })
    end

    rows[#rows + 1] = ui.Line({
        ui.Span("    METADATA"):fg(C.lavender):bold(),
        ui.Span("   FILE INFO"):fg(C.muted),
    }):area(area { h = 1 })

    if not hovered then
        add("", "Status", "No file selected", C.muted)
        return rows
    end

    local cha = hovered.cha
    local mime = hovered:mime()
    local kind = "File"
    local icon = ""
    local color = C.text

    if cha.is_link then
        kind = cha.is_orphan and "Broken symlink" or "Symlink"
        icon, color = "", C.teal
    elseif cha.is_dir then
        kind = "Directory"
        icon, color = "", C.blue
    elseif cha.is_exec then
        kind = "Executable"
        icon, color = "", C.green
    elseif mime and mime:match("^image/") then
        kind = "Image"
        icon, color = "", C.pink
    elseif mime and mime:match("^video/") then
        kind = "Video"
        icon, color = "", C.peach
    elseif mime and mime:match("^audio/") then
        kind = "Audio"
        icon, color = "", C.mauve
    elseif mime and (mime:match("zip") or mime:match("compressed")
        or mime:match("archive") or mime:match("tar")) then
        kind = "Archive"
        icon, color = "", C.yellow
    elseif mime and (mime:match("pdf") or mime:match("document")
        or mime:match("text")) then
        kind = "Document"
        icon, color = "", C.teal
    end

    local size = hovered:size()
    size = size and (ya.readable_size(size) .. " (" .. tostring(size) .. " B)")
        or (cha.is_dir and "Directory" or "—")

    local modified = "—"
    if cha.mtime and cha.mtime > 0 then
        modified = os.date("%Y-%m-%d %H:%M", math.floor(cha.mtime))
    end

    local permissions = cha:perm() or "—"
    local owner = cha.uid ~= nil and tostring(cha.uid) or "—"
    local group = cha.gid ~= nil and tostring(cha.gid) or "—"

    add(icon, "Name", ui.printable(hovered.name), color)
    add("", "Type", kind, color)
    add("󰈔", "MIME", mime or "Not available", C.teal)
    add("󰋊", "Size", size, C.yellow)
    add("", "Modified", modified, C.peach)
    add("", "Permissions", permissions, C.green)
    add("", "UID / GID", owner .. " / " .. group, C.lavender)

    local media_type
    if not cha.is_dir and not cha.is_link and mime then
        if mime:match("^image/") then
            media_type = "image"
        elseif mime:match("^video/") then
            media_type = "video"
        elseif mime:match("^audio/") then
            media_type = "audio"
        end
    end

    if media_type then
        local key = media_cache_key(hovered)
        local info = media_cache[key]

        if info == nil and not media_pending[key] then
            media_pending[key] = true

            local path = tostring(hovered.url)

            ya.async(function()
                ya.sleep(0.2)

                if not is_current_media(key) then
                    finish_media_job(key, nil, false)
                    return
                end

                local result

                if media_type == "image" then
                    local output = Command("identify")
                        :arg({ "-ping", "-format", "%w %h", "--", path })
                        :output()

                    if output and output.status.success then
                        local w, h = output.stdout:match("(%d+)%s+(%d+)")
                        if w and h then
                            result = {
                                resolution = w .. " × " .. h,
                            }
                        end
                    end
                else
                    local output = Command("ffprobe")
                        :arg({
                            "-v", "error",
                            "-show_entries",
                            "stream=codec_type,width,height:format=duration",
                            "-of", "json",
                            path,
                        })
                        :output()

                    if output and output.status.success then
                        local ok, data = pcall(ya.json_decode, output.stdout)

                        if ok and type(data) == "table" then
                            result = {}

                            for _, stream in ipairs(data.streams or {}) do
                                if stream.codec_type == "video"
                                    and stream.width and stream.height
                                then
                                    result.resolution =
                                        tostring(stream.width) .. " × "
                                        .. tostring(stream.height)
                                    break
                                end
                            end

                            local duration = tonumber(
                                data.format and data.format.duration
                            )

                            if duration then
                                local seconds = math.floor(duration + 0.5)
                                local hours = math.floor(seconds / 3600)
                                local minutes = math.floor(seconds % 3600 / 60)
                                local remainder = seconds % 60

                                if hours > 0 then
                                    result.duration = string.format(
                                        "%d:%02d:%02d",
                                        hours, minutes, remainder
                                    )
                                else
                                    result.duration = string.format(
                                        "%d:%02d", minutes, remainder
                                    )
                                end
                            end

                            if not next(result) then result = nil end
                        end
                    end
                end

                finish_media_job(key, result, true)
            end)
        end

        if info == nil then
            add("󰔟", "Media", "Scanning…", C.muted)
        elseif info == false then
            add("󰋔", "Media", "Information unavailable", C.muted)
        else
            if info.resolution then
                add("󰍉", "Resolution", info.resolution, C.pink)
            end

            if info.duration then
                add("󰥔", "Duration", info.duration, C.peach)
            end
        end
    end

    return rows
end

function M:setup()
    if self._loaded then
        return
    end

    self._loaded = true

    load_favorites()
    load_sidebar_width()

    -- Фоновый монитор событий UDisks.
    M.usb_monitor_starting = true
    M.usb_monitor_running = false
    M.usb_monitor_stop_requested = false

    ps.sub("key-quit", function()
        if M.usb_monitor_starting or M.usb_monitor_running then
            M.usb_monitor_stop_requested = true
            return
        end

        ya.emit("quit", {})
    end)

    ya.async(function()
        local child = Command("udisksctl")
            :arg("monitor")
            :stdout(Command.PIPED)
            :stderr(Command.PIPED)
            :spawn()

        M.usb_monitor_starting = false

        if not child then
            M.usb_monitor_running = false

            if M.usb_monitor_stop_requested then
                ya.emit("quit", {})
            end

            return
        end

        M.usb_monitor_running = true
        local dirty = false

        while not M.usb_monitor_stop_requested do
            local line, event = child:read_line_with({ timeout = 500 })

            if event == 0 or event == 1 then
                if line and line ~= "" then
                    dirty = true
                end
            elseif event == 3 then
                if dirty then
                    dirty = false
                    refresh_usb_drives(true)
                end
            elseif event == 2 then
                break
            end
        end

        if dirty and not M.usb_monitor_stop_requested then
            refresh_usb_drives(true)
        end

        if M.usb_monitor_stop_requested then
            child:start_kill()
        end

        child:wait_with_output()
        M.usb_monitor_running = false

        if M.usb_monitor_stop_requested then
            ya.emit("quit", {})
        end
    end)

    -- Bifold сообщает Workspace о нажатии Tab,
    -- когда режим двух панелей выключен.
    ps.sub("workspace-yazi-tab", function()
        M.focus = M.focus == "workspace" and "current" or "workspace"
        ui.render()
    end)

    local original_layout = Tab.layout
    local original_build = Tab.build

    Tab.layout = function(tab)
        local area = tab._area
        local sidebar_width = 0

        local header_height = area.h >= 6 and 2 or 0
        tab._workspace_header_area = header_height > 0
            and area { h = header_height }
            or nil

        local body_area = area {
            y = area.y + header_height,
            h = area.h - header_height,
        }

        if area.w >= 52 then
            sidebar_width = math.max(
                16,
                math.min(M.sidebar_width, 40, area.w - 34)
            )
        end

        tab._workspace_sidebar_area = nil
        tab._workspace_divider_area = nil
        tab._workspace_sidebar_frame_area = nil

        if sidebar_width > 0 then
            tab._workspace_sidebar_frame_area = body_area {
                w = sidebar_width - 2,
            }

            tab._workspace_sidebar_area =
                tab._workspace_sidebar_frame_area {
                    x = area.x + 1,
                    y = body_area.y + 1,
                    w = sidebar_width - 4,
                    h = math.max(0, body_area.h - 2),
                }

            tab._workspace_divider_area = body_area {
                x = area.x + sidebar_width - 1,
                w = 1,
            }
        end

        local content_area = body_area {
            x = area.x + sidebar_width,
            w = area.w - sidebar_width,
        }

        local ratio = rt.mgr.ratio
        local all = ratio[1] + ratio[2] + ratio[3]

        tab._chunks = ui.Layout()
            :direction(ui.Layout.HORIZONTAL)
            :constraints({
                ui.Constraint.Ratio(0, all),
                ui.Constraint.Ratio(ratio[1] + ratio[2], all),
                ui.Constraint.Ratio(ratio[3], all),
            })
            :split(content_area)

        tab._area = area
    end

    Tab.build = function(tab)
        original_build(tab)

        -- Убираем штатную направляющую между Current и Preview.
        table.remove(tab._children, 4)

        local bars = {}

        local function add_card(area)
            if not area or area.w < 3 or area.h < 3 then
                return
            end

            table.insert(
                bars,
                ui.Border(ui.Edge.ALL)
                    :type(ui.Border.ROUNDED)
                    :area(area)
                    :style(th.mgr.border_style)
            )
        end

        local function inner_area(area)
            return ui.Rect {
                x = area.x + 1,
                y = area.y + 1,
                w = math.max(0, area.w - 2),
                h = math.max(0, area.h - 2),
            }
        end

        -- Левая карточка Workspace.
        add_card(tab._workspace_sidebar_frame_area)

        -- Current: отдельная карточка.
        -- Отступ от края chunk оставляет место для разделителя Yazi
        -- и не позволяет рамке соприкасаться с рамкой Preview.
        local current_chunk = tab._chunks[2]
        if current_chunk and current_chunk.w >= 5 then
            local current_frame = ui.Rect {
                x = current_chunk.x + 1,
                y = current_chunk.y,
                w = current_chunk.w - 2,
                h = math.max(0, current_chunk.h - 1),
            }

            local current_content_area = inner_area(current_frame)
            local tabs_height = Tabs.height()

            -- Штатная панель вкладок внутри верхней части Current.
            if tabs_height > 0 then
                local tabs_area = current_content_area { h = 1 }
                local tabs = Tabs:new(tabs_area)
                local original_tabs_redraw = tabs.redraw

                -- Корректируем координаты мыши с учётом положения карточки.
                tabs.redraw = function(self)
                    local result = original_tabs_redraw(self)

                    for i, offset in pairs(self._offsets) do
                        self._offsets[i] = offset + self._area.x
                    end

                    return result
                end

                table.insert(tab._children, tabs)

                current_content_area = ui.Rect {
                    x = current_content_area.x,
                    y = current_content_area.y + 1,
                    w = current_content_area.w,
                    h = math.max(0, current_content_area.h - 1),
                }
            end

            if tab._children[2] then
                tab._children[2]._area = current_content_area
            end

            -- Сдвигаем маркер выделения вместе с содержимым Current.
            if tab._children[4]
                and tab._children[4]._children
                and tab._children[4]._children[2]
            then
                tab._children[4]._children[2]._area = current_content_area
            end

            add_card(current_frame)
        end

        -- Preview: самостоятельная карточка с таким же отступом.
        -- Между Current и Preview остаётся небольшой промежуток.
        local preview_chunk = tab._chunks[3]
        if preview_chunk and preview_chunk.w >= 5 then
            local preview_frame = ui.Rect {
                x = preview_chunk.x + 1,
                y = preview_chunk.y,
                w = preview_chunk.w - 2,
                h = math.max(0, preview_chunk.h - 1),
            }

            if tab._children[3] then
                tab._children[3]._area = inner_area(preview_frame)
            end

            add_card(preview_frame)
        end

        if #bars > 0 then
            table.insert(tab._children, PanelBorders:new(bars))
        end

        if tab._workspace_header_area then
            table.insert(
                tab._children,
                WorkspaceHeader:new(tab._workspace_header_area)
            )
        end

        if tab._workspace_sidebar_area then
            table.insert(
                tab._children,
                Sidebar:new(tab._workspace_sidebar_area)
            )
        end
    end

    -- Убираем штатный Header Yazi, сохраняя остальные компоненты Root.
    Root.layout = function(root)
        local height = root._area.h
        local bottom_height = height >= 25 and 10 or 0

        root._chunks = ui.Layout()
            :direction(ui.Layout.VERTICAL)
            :constraints({
                ui.Constraint.Length(0),
                ui.Constraint.Fill(1),
                ui.Constraint.Length(1),
                ui.Constraint.Length(1),
                ui.Constraint.Length(1),
            })
            :split(root._area)

        if bottom_height > 0 then
            local split = ui.Layout()
                :direction(ui.Layout.VERTICAL)
                :constraints({
                    ui.Constraint.Fill(1),
                    ui.Constraint.Length(1),
                    ui.Constraint.Length(bottom_height),
                })
                :split(root._chunks[2])

            root._tab_area = split[1]
            root._gap_area = split[2]
            root._bottom_area = split[3]

            local panels = ui.Layout()
                :direction(ui.Layout.HORIZONTAL)
                :constraints({
                    ui.Constraint.Ratio(1, 3),
                    ui.Constraint.Ratio(1, 3),
                    ui.Constraint.Ratio(1, 3),
                })
                :split(root._bottom_area)

            root._processes_area = panels[1]
            root._metadata_area = panels[2]
            root._clipboard_area = panels[3]
        else
            root._tab_area = root._chunks[2]
            root._gap_area = nil
            root._bottom_area = nil
            root._processes_area = nil
            root._metadata_area = nil
            root._clipboard_area = nil
        end
    end

    Root.build = function(root)
        local workspace_status = Status:new(root._chunks[4], cx.active)

        workspace_status.redraw = function(self)
            local right = self:children_redraw(self.RIGHT)
            local hints = WorkspaceCommandBar:new(self._area):redraw()

            return {
                ui.Text(""):area(self._area):style(th.status.overall),
                hints[1],
                ui.Line(right):area(self._area):align(ui.Align.RIGHT),
            }
        end

        root._children = {
            Backdrop:new(root._area),
            Tab:new(root._tab_area, cx.active),
            workspace_status,
            Modal:new(root._area),
        }

        if root._bottom_area then
            table.insert(
                root._children,
                ProcessesPanel:new(root._processes_area)
            )

            table.insert(
                root._children,
                Metadata:new(root._metadata_area)
            )

            table.insert(
                root._children,
                ClipboardPanel:new(root._clipboard_area)
            )

            -- Горизонтальная граница между рядами
            -- и вертикальные границы нижних панелей.
            local bars = {
                ui.Bar(ui.Edge.TOP)
                    :area(root._bottom_area { h = 1 })
                    :style(th.mgr.border_style),
            }

            local function vertical_bar(area)
                return ui.Bar(ui.Edge.RIGHT)
                    :area(ui.Rect {
                        x = area.x + area.w - 1,
                        y = area.y + 1,
                        w = 1,
                        h = math.max(0, area.h - 2),
                    })
                    :style(th.mgr.border_style)
            end

            table.insert(bars, vertical_bar(root._processes_area))
            table.insert(bars, vertical_bar(root._metadata_area))

            table.insert(root._children, PanelBorders:new(bars))
        end
    end
end

return M