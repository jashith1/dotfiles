-- Native resolution of a connector: the first line of its sysfs modes file
-- (the EDID preferred mode), e.g. "3440x1440". nil if unknown.
local function native_resolution(dir)
    local f = io.open(dir .. "/modes", "r")
    if not f then return nil end
    local res = f:read("*l")
    f:close()
    if res and res:match("^%d+x%d+$") then return res end
    return nil
end

-- Returns { name, res } for every connected external output (anything that isn't eDP/Writeback)
local function connected_externals()
    local found = {}
    local handle = io.popen("grep -l '^connected' /sys/class/drm/card*-*/status 2>/dev/null")
    if not handle then return found end
    for path in handle:lines() do
        local dir = path:gsub("/status$", "")
        local name = dir:match("/card%d+%-(.+)$")
        if name and not name:match("^eDP") and not name:match("^Writeback") then
            table.insert(found, { name = name, res = native_resolution(dir) })
        end
    end
    handle:close()
    return found
end

-- Per-output scale overrides for external monitors (default 1)
local external_scales = {
    ["DP-1"] = 1.666,
    ["DP-2"] = 1.666,
}

-- Core monitor layout handler
local function update_monitors()
    local laptop_displays = { "eDP-1", "eDP-2" }
    local externals = connected_externals()

    -- External monitors: native resolution at the highest refresh rate it supports.
    -- Asking for an impossibly high refresh makes Hyprland fall back to the fastest
    -- real mode at that resolution. ("highres" is wrong here: some monitors advertise
    -- a non-native 4K mode over HDMI that has more pixels than their native one.)
    for _, ext in ipairs(externals) do
        hl.monitor({
            output = ext.name,
            mode = ext.res and (ext.res .. "@1000") or "preferred",
            position = "auto",
            scale = external_scales[ext.name] or 1,
        })
    end

    -- Laptop monitors: disabled whenever an external monitor is plugged in
    for _, name in ipairs(laptop_displays) do
        hl.monitor({
            output = name,
            mode = "2560x1600@120",
            disabled = #externals > 0,
            position = "auto",
            scale = 1.666,
        })
    end

    -- Fallback
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
end

-- Executed when script/config loads
update_monitors()

-- Dynamic hotplug event listeners with timer-delayed reload
hl.on("monitor.added", function()
    hl.timer(function()
        hl.dispatch(hl.dsp.exec_cmd("hyprctl reload && sleep 0.1 && pkill quickshell && caelestia-shell"))
    end, { timeout = 10, type = "oneshot" })
end)

hl.on("monitor.removed", function()
    -- 250ms allows the kernel sysfs to update state to 'disconnected' before reloading
    hl.timer(function()
        hl.dispatch(hl.dsp.exec_cmd("hyprctl reload && sleep 0.1 && pkill quickshell && caelestia-shell"))
    end, { timeout = 10, type = "oneshot" })
end)
