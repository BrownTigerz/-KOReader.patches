--[[
2-debugging-menu.lua
Version 1.6.1

Adds Add-ons > Debugging (library only) to switch your diagnostic patches on
and off, and to tidy up their logs. Your diagnostic patches are never edited.

  • 1.6.0: with OrbitShelf 2.2.17+ the menu opens in OrbitShelf's settings
    window; without it, KOReader's menu with the same groups: Diagnostics,
    Logging, Logs, Test Mode (when its patch is there) and Help. Every group
    starts with Turn Off All Debug and, while changes wait, Restart Now.
  • Turn Off All Debug: every diagnostic off (from the next restart), plus
    the debug switches inside patches and plugins (debug switch contract
    v1: package.loaded.debug_switches[id] = { label, is_on(), off() }).
    Those go off at once. With the Test Mode patch on, it asks first.
  • Diagnostics: All Diagnostics, and a switch per diagnostic. Switching
    moves the file: on = in patches/, off = in patches/debug/, so an off
    diagnostic isn't loaded. Tap a diagnostic's name for its own page: its
    times (Follow All / Its Own / a time), End Its Logging Now, Clear Its
    Log, Uninstall This Diagnostic.
  • Logging (debug timing contract v1): Logging Time, Stop After, End
    Logging Now, Restart Timers.
  • Logs: every diagnostic writes to koreader/diagnostics.log. Combine Logs
    writes it plus the end of crash.log to koreader/debug-all.log. Clear
    Crash.log; Delete All Logs (everything but version.log, plus OrbitShelf's
    settings/orbitshelf/logs/). Both ask first.
  • Test Mode (2-zz-test-mode.lua): its patch switch and, while it runs, its
    own rows. Switching the patch off waits for its Put Back picker.

Diagnostics are found automatically: any patch with "diagnostic" or
"buildtime" in its name. On the very first start, all of them are switched
off (from the next restart); logs are left alone.

Without the Add-ons patch (2-tweaks-menu.lua), or when Debugging is hidden
there, it shows up as Tools > Debugging instead.

Changelog: changelog/2-debugging-menu.md
]]

local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local VERSION = "1.6.1"
local DATA = DataStorage:getDataDir()
local PATCHES = DATA .. "/patches"
local OFF_DIR = PATCHES .. "/debug"
local SETTINGS_DIR = DataStorage:getSettingsDir()
local CRASH = DATA .. "/crash.log"
local COMBINED = DATA .. "/debug-all.log"
local SHARED_LOG = DATA .. "/diagnostics.log"  -- shared log contract v1:
    -- every diagnostic appends tagged lines here instead of its own file
local FIRST_RUN_KEY = "debugging_menu_first_run_done"
local CRASH_TAIL = 300   -- lines of crash.log added to the combined log

-- Friendlier names for the diagnostics we know; others get a tidied file name.
local NAMES = {
    ["simpleui"]                   = "SimpleUI",
    ["shortcutstoolbar"]           = "Shortcuts Toolbar",
    ["shortcutstoolbar-buildtime"] = "Shortcuts Toolbar build time",
    ["entity-footnotes"]           = "Entity footnotes",
    ["network-tweaks"]             = "Network tweaks",
    ["shelfsync-tweaks"]           = "ShelfSync tweaks",
    ["track-reading-location"]     = "Track reading location",
    ["backup-patches"]             = "Backup patches",
    ["readinginsights-tweaks"]     = "Reading Insights tweaks",
    ["readmastery"]                = "ReadMastery",
    ["sleepscreen-banner"]         = "Sleep screen banner",
    ["tweaks-menu"]                = "Add-ons menu",
    ["xray-direct-lookup"]         = "X-Ray direct lookup",
}

-- ---------------------------------------------------------------------------
-- Debug timing contract v1
-- ---------------------------------------------------------------------------
-- G_reader_settings "debug_timing" = { all = { window_min = n, expire_days = n },
-- per = { [stem] = { window_min = n | "own", expire_days = n | "own" } } }: a
-- diagnostic reads it at start (its own value, else all's, else its default; "own" =
-- its default). package.loaded.debug_timing_ended ["*"] or [stem]: End Logging Now,
-- until the next start. Each diagnostic's own times, as shipped (window: minutes
-- per start, nil when it logs per session / per sleep instead; expire: days):
local DT_KEY = "debug_timing"
local DT_DEFAULTS = {
    ["backup-patches"]               = { window = 15, expire = 3 },
    ["bookorbit"]                    = { window = 30, expire = 3 },
    ["debugging"]                    = { window = 15, expire = 1 },
    ["network-tweaks"]               = { window = 5, expire = 1 },
    ["orbitshelf"]                   = { window = 60, expire = 3 }, -- 1.6.1: OrbitShelf's own Diagnostics (a plugin setting, not a file here)
    ["readinginsights-tweaks"]       = { window = 10, expire = 2, per = "per session" },
    ["readinglog-tweaks"]            = { window = 15, expire = 1 },
    ["readmastery"]                  = { window = 5 * 1440, expire = 10 },
    ["shelfsync-tweaks"]             = { window = 10, expire = 1 },
    ["shortcutstoolbar"]             = { window = 5, expire = 1 },
    ["shortcutstoolbar-quick-shelf"] = { window = 15, expire = 1 },
    ["simpleui"]                     = { window = 30, expire = 3 },
    ["sleepscreen-banner"]           = { expire = 1 / 24, per = "after each sleep" },
    ["track-reading-location"]       = { expire = 5, per = "per session" },
    ["tweaks-menu"]                  = { window = 10, expire = 3 },
}
local WINDOW_CHOICES = { 5, 15, 30, 60, 120, 720, 1440 } -- 1.6.1: 12 h and 24 h, for a full-day test
local EXPIRE_CHOICES = { 1, 3, 7 }

local function dtRead()
    local t = G_reader_settings:readSetting(DT_KEY)
    t = type(t) == "table" and t or {}
    t.all = type(t.all) == "table" and t.all or {}
    t.per = type(t.per) == "table" and t.per or {}
    return t
end

local function dtSave(t)
    for k, v in pairs(t.per) do if next(v) == nil then t.per[k] = nil end end
    if next(t.all) == nil and next(t.per) == nil then
        G_reader_settings:delSetting(DT_KEY)
    else
        G_reader_settings:saveSetting(DT_KEY, { all = next(t.all) and t.all or nil,
            per = next(t.per) and t.per or nil })
    end
    pcall(G_reader_settings.flush, G_reader_settings)
end

local function fmtMinutes(m)
    m = tonumber(m)
    if not m then return "?" end
    if m >= 1440 then
        local d = m / 1440
        return string.format("%g day%s", d, d == 1 and "" or "s")
    end
    if m >= 60 and m % 60 == 0 then return string.format("%d hour%s", m / 60, m == 60 and "" or "s") end
    return string.format("%d min", m)
end

local function fmtDays(d)
    d = tonumber(d)
    if not d then return "?" end
    if d < 1 then return fmtMinutes(math.floor(d * 1440 + 0.5)) end
    return string.format("%g day%s", d, d == 1 and "" or "s")
end

-- the time a diagnostic gets for key ("window_min" | "expire_days"), and from where:
-- "own" (its default), "all" or "set" (its own setting)
local function dtEffective(stem, key)
    local def = DT_DEFAULTS[stem] or {}
    local default = key == "window_min" and def.window or def.expire
    if key == "window_min" and not def.window then return nil, "own" end
    local t = dtRead()
    local per = t.per[stem] and t.per[stem][key]
    if per == "own" then return default, "own" end
    if tonumber(per) then return tonumber(per), "set" end
    if tonumber(t.all[key]) then return tonumber(t.all[key]), "all" end
    return default, "own"
end

local function dtEnded(stem)
    local e = package.loaded.debug_timing_ended
    return type(e) == "table" and (e["*"] or e[stem]) and true or false
end

local function dtEnd(stem)
    local e = package.loaded.debug_timing_ended
    if type(e) ~= "table" then
        e = {}
        package.loaded.debug_timing_ended = e
    end
    e[stem or "*"] = true
end

-- ---------------------------------------------------------------------------
-- Finding diagnostics and their files
-- ---------------------------------------------------------------------------

local function isDiagnostic(name)
    local base = name:match("^(%d+%-.+)%.lua$") or name:match("^(%d+%-.+)%.lua%.disabled$")
    if not base then return nil end
    local low = base:lower()
    if low:find("debugging%-menu") then return nil end
    if low:find("diagnostic") or low:find("buildtime") then return base end
    return nil
end

local function stemOf(base)
    return (base:gsub("^%d+%-", ""):gsub("^zz%-", ""):gsub("%-diagnostics?$", ""))
end

-- Menu items use title case: the first letter of every word capitalized
-- ("clear crash.log" -> "Clear Crash.log").
local function titlecase(s)
    return (s:gsub("%S+", function(w)
        local i = w:find("%a")
        if i and w:sub(i, i):match("%l") then
            return w:sub(1, i - 1) .. w:sub(i, i):upper() .. w:sub(i + 1)
        end
        return w
    end))
end

local function prettyName(stem)
    if NAMES[stem] then return titlecase(NAMES[stem]) end
    return titlecase(stem:gsub("[-_]", " "))
end

local function fileSize(path)
    return lfs.attributes(path, "size")
end

-- Log names the patch writes, read from its own source: "/something.log".
-- Remembered per diagnostic, so each source is read once per session.
local log_cache = {}
local function logNamesFrom(base, path)
    if log_cache[base] then return log_cache[base] end
    local f = io.open(path, "r")
    if not f then return {} end
    local src = f:read("*a") or ""
    f:close()
    local names, seen = {}, {}
    for n in src:gmatch('"/([%w_%.%-]+%.log)"') do
        if not seen[n] and n ~= "crash.log" and n ~= "version.log" then
            seen[n] = true
            names[#names + 1] = n
        end
    end
    log_cache[base] = names
    return names
end

-- State files (e.g. "/simpleui-diagnostics.state") keep each diagnostic's
-- time window; Delete all logs removes them to restart the windows.
-- Remembered per diagnostic, like the log names.
local state_cache = {}
local function stateNamesFrom(base, path)
    if state_cache[base] then return state_cache[base] end
    local f = io.open(path, "r")
    if not f then return {} end
    local src = f:read("*a") or ""
    f:close()
    local names, seen = {}, {}
    for n in src:gmatch('"/([%w_%.%-]+%.state)"') do
        if not seen[n] then
            seen[n] = true
            names[#names + 1] = n
        end
    end
    state_cache[base] = names
    return names
end

-- True when the diagnostic reads the Debugging menu's times (debug timing contract v1).
local timing_cache = {}
local function readsTiming(base, path)
    if timing_cache[base] == nil then
        local f = io.open(path, "r")
        local src = f and f:read("*a") or ""
        if f then f:close() end
        timing_cache[base] = src:find("Debug timing contract v1", 1, true) ~= nil
    end
    return timing_cache[base]
end

-- True when the diagnostic writes to the shared log instead of its own file.
local function isShared(d)
    return #d.logs == 1 and d.logs[1] == "diagnostics.log"
end

-- Where a diagnostic is now: on (patches/x.lua) beats off copies.
local function locate(base)
    local function f(p) return lfs.attributes(p, "mode") == "file" and p or nil end
    local p = f(PATCHES .. "/" .. base .. ".lua")
    if p then return true, p end
    p = f(OFF_DIR .. "/" .. base .. ".lua") or f(OFF_DIR .. "/" .. base .. ".lua.disabled")
        or f(PATCHES .. "/" .. base .. ".lua.disabled")
    if p then return false, p end
    return nil
end

-- { { base=, stem=, name=, on=, path=, logs={...}, prefixes={...} }, ... }
-- 1.6.1 final (speed): one window redraw asks for the list a dozen times (every group's
-- Turn Off All Debug and Restart Now, each row): the folders are read once and kept for
-- the rest of that second, and dropped at once after any move or delete (scanDirty)
local scan_memo, scan_at
local function scanDirty() scan_memo = nil end
local scanFresh
local function scan()
    local now = os.time()
    if scan_memo and scan_at == now then return scan_memo end
    scan_memo, scan_at = scanFresh(), now
    return scan_memo
end
scanFresh = function()
    local list, seen = {}, {}
    local ok = pcall(function()
        for _i, dir in ipairs({ PATCHES, OFF_DIR }) do
            if lfs.attributes(dir, "mode") == "directory" then
                for entry in lfs.dir(dir) do
                    local base = isDiagnostic(entry)
                    if base and not seen[base] then
                        local on, path = locate(base)
                        if path then
                            seen[base] = true
                            local stem = stemOf(base)
                            list[#list + 1] = { base = base, stem = stem, name = prettyName(stem),
                                                on = on, path = path }
                        end
                    end
                end
            end
        end
    end)
    if not ok then return {} end
    for _i, d in ipairs(list) do
        d.logs = logNamesFrom(d.base, d.path)
        if #d.logs == 0 then d.logs = { d.base:gsub("^%d+%-", ""):gsub("^zz%-", "") .. ".log" } end
        d.states = stateNamesFrom(d.base, d.path)
        -- every file starting with a log's name (minus .log) belongs to it:
        -- .log, .log.old, .log.firstload, .stamp, .state, -meta.lua ...
        d.prefixes = {}
        for _j, n in ipairs(d.logs) do d.prefixes[#d.prefixes + 1] = n:gsub("%.log$", "") end
        -- and every file named after the diagnostic itself (its markers and
        -- stamps outlive its own log name once it writes to the shared log)
        local own = d.base:gsub("^%d+%-", ""):gsub("^zz%-", "")
        local have = false
        for _j, p in ipairs(d.prefixes) do if p == own then have = true break end end
        if not have then d.prefixes[#d.prefixes + 1] = own end
    end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    return list
end

local function startsWithAny(name, prefixes)
    for _i, p in ipairs(prefixes) do
        if name:sub(1, #p) == p then
            local rest = name:sub(#p + 1)
            -- only the prefix itself followed by "." or "-" (not "simpleui-diagnosticsX")
            if rest == "" or rest:find("^[%.%-]") then return true end
        end
    end
    return false
end

-- Every leftover file of a diagnostic, in koreader/ and koreader/settings/.
local function filesOf(d)
    local out, seen = {}, {}
    local function add(p)
        if not seen[p] then seen[p] = true out[#out + 1] = p end
    end
    for _i, dir in ipairs({ DATA, SETTINGS_DIR }) do
        pcall(function()
            for entry in lfs.dir(dir) do
                if entry ~= "crash.log" and entry ~= "version.log"
                   and entry ~= "diagnostics.log" and entry ~= "diagnostics.log.old"
                   and startsWithAny(entry, d.prefixes)
                   and lfs.attributes(dir .. "/" .. entry, "mode") == "file" then
                    add(dir .. "/" .. entry)
                end
            end
        end)
    end
    -- state files are named per diagnostic even with the shared log, so
    -- Delete all logs still restarts their time windows
    for _i, n in ipairs(d.states or {}) do
        for _j, dir in ipairs({ DATA, SETTINGS_DIR }) do
            local p = dir .. "/" .. n
            if lfs.attributes(p, "mode") == "file" then add(p) end
        end
    end
    return out
end

-- Remove one diagnostic's lines from the shared log, matched by "[tag]".
-- 1.6.0 (TK): from diagnostics.log.old too (older lines roll over there)
local function deleteTagLines(tag)
    local marker = "[" .. tag .. "]"
    local dropped = 0
    for _i, path in ipairs({ SHARED_LOG, SHARED_LOG .. ".old" }) do
        local f = io.open(path, "r")
        if f then
            local src = f:read("*a") or ""
            f:close()
            local kept, n = {}, 0
            for line in (src .. "\n"):gmatch("([^\n]*)\n") do
                if line:find(marker, 1, true) then n = n + 1
                else kept[#kept + 1] = line end
            end
            if n > 0 then
                local out = io.open(path, "w")
                if out then
                    -- the file ends on a newline, so the next line written starts its own
                    while #kept > 0 and kept[#kept] == "" do kept[#kept] = nil end
                    out:write(table.concat(kept, "\n"), #kept > 0 and "\n" or "")
                    out:close()
                    dropped = dropped + n
                end
            end
        end
    end
    return dropped
end

local function logSize(d)
    local total, any = 0, false
    for _i, n in ipairs(d.logs) do
        for _j, p in ipairs({ DATA .. "/" .. n, DATA .. "/" .. n .. ".old" }) do
            local s = fileSize(p)
            if s then total, any = total + s, true end
        end
    end
    return any and total or nil
end

local function fmtSize(bytes)
    if not bytes then return nil end
    if bytes < 1024 then return bytes .. " B" end
    if bytes < 1024 * 1024 then return string.format("%.0f KB", bytes / 1024) end
    return string.format("%.1f MB", bytes / 1024 / 1024)
end

-- ---------------------------------------------------------------------------
-- Switching
-- ---------------------------------------------------------------------------

local function setOn(d, on)
    local to = on and (PATCHES .. "/" .. d.base .. ".lua") or (OFF_DIR .. "/" .. d.base .. ".lua")
    if d.path == to then d.on = on return true end
    if not on and lfs.attributes(OFF_DIR, "mode") ~= "directory" then lfs.mkdir(OFF_DIR) end
    -- the copy being moved is the current one; an older copy at the target goes
    if lfs.attributes(to, "mode") then os.remove(to) end
    scanDirty()
    local ok, err = os.rename(d.path, to)
    if not ok then
        logger.warn("debugging menu: move failed", d.path, err)
        return false
    end
    d.on, d.path = on, to
    return true
end

-- Old-style "x.lua.disabled" diagnostics in patches/ move into debug/.
local function migrate()
    for _i, d in ipairs(scan()) do
        if not d.on and d.path:sub(-9) == ".disabled" then setOn(d, false) end
    end
end

-- What was switched on when KOReader started (to mark pending changes).
local loaded = {}
-- at start only which diagnostics are on: the folders listed, no file read
pcall(function()
    for _i, dir in ipairs({ PATCHES, OFF_DIR }) do
        if lfs.attributes(dir, "mode") == "directory" then
            for entry in lfs.dir(dir) do
                local base = isDiagnostic(entry)
                if base and loaded[base] == nil then
                    local on, path = locate(base)
                    if path then loaded[base] = on end
                end
            end
        end
    end
end)
do
    local on_t, path_t = locate("2-zz-test-mode")
    if path_t then loaded["2-zz-test-mode"] = on_t end
end

-- Shared notification contract v1: user-facing status notes use one style,
-- resolved in priority order: Network Tweaks' banner/corner note if
-- installed, ReadMastery notify's style if installed, otherwise the
-- patch's own default below. Checks run at call time, so patch load
-- order doesn't matter. Never shows over the sleep screen.
local function shared_note(banner_text, minimal_text, timeout)
    local Device = require("device")
    if Device.screen_saver_mode then return true end -- never over the sleep screen
    local NetworkMgr = require("ui/network/manager")
    if type(NetworkMgr.__network_tweaks_note) == "function" then
        local ok, handled = pcall(NetworkMgr.__network_tweaks_note, banner_text, minimal_text, timeout)
        if ok and handled then return true end
    end
    local rm = _G.__readmastery_note
    if type(rm) == "function" then
        local ok, handled = pcall(rm, banner_text or minimal_text, timeout)
        if ok and handled then return true end
    end
    return false
end

local function notify(text)
    if shared_note(text, text) then return end
    local ok, Notification = pcall(require, "ui/widget/notification")
    if ok then Notification:notify(text) end
end

local asked_restart = false
local function changed(always)
    if asked_restart and not always then
        notify("Debugging: restart KOReader to apply")
        return
    end
    asked_restart = true
    UIManager:askForRestart("Diagnostics change on restart.")
end

local function confirm(text, ok_text, fn)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text, ok_callback = fn })
end

-- 1.6.1 (TK, m70b): every restart shows "Restarting..." until KOReader closes, so a
-- second tap can't land: KOReader's own Restart Now / askForRestart, a plugin or
-- patch calling restartKOReader, or a Restart event (toolbar button, this menu). Set
-- once on UIManager (a field, not a global); any patch carrying the same lines reuses it.
-- Who asked for each restart is traced by the Debugging diagnostic, not here.
do
    if not UIManager._restarting_note then
        UIManager._restarting_note = true
        local shown = false
        local function note()
            if shown then return end
            shown = true
            pcall(function()
                local InfoMessage = require("ui/widget/infomessage")
                UIManager:show(InfoMessage:new{ text = "Restarting…", dismissable = false })
                UIManager:forceRePaint()
            end)
        end
        local orig_restart = UIManager.restartKOReader
        if type(orig_restart) == "function" then
            UIManager.restartKOReader = function(self, ...)
                note()
                return orig_restart(self, ...)
            end
        end
        local orig_broadcast = UIManager.broadcastEvent
        if type(orig_broadcast) == "function" then
            UIManager.broadcastEvent = function(self, ev, ...)
                if type(ev) == "table" and ev.handler == "onRestart" then note() end
                return orig_broadcast(self, ev, ...)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Logs
-- ---------------------------------------------------------------------------

local function readAll(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function tailLines(text, n)
    local lines = {}
    for l in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
    if lines[#lines] == "" then lines[#lines] = nil end
    local first = math.max(1, #lines - n + 1)
    return table.concat(lines, "\n", first), #lines - first + 1
end

local function combine()
    local out = io.open(COMBINED, "w")
    if not out then notify("Debugging: couldn't write debug-all.log") return end
    local Device = require("device")
    out:write("debug-all.log  (Debugging menu ", VERSION, ")\n")
    out:write("Written ", os.date("%Y-%m-%d %I:%M:%S %p"), "  device ",
        tostring(Device.model or "?"), "\n\n")
    local count = 0
    local list = scan()
    for _i, d in ipairs(list) do
        out:write(string.format("%-32s %s\n", d.name, d.on and "on" or "off"))
    end
    -- unique log files: with the shared log every diagnostic lists
    -- diagnostics.log, but it goes in exactly once
    local seen, uniq = {}, {}
    for _i, d in ipairs(list) do
        for _j, n in ipairs(d.logs) do
            if not seen[n] then
                seen[n] = true
                uniq[#uniq + 1] = { name = n,
                    label = (n == "diagnostics.log") and "diagnostics" or d.name }
            end
        end
    end
    for _i, f in ipairs(uniq) do
        for _k, p in ipairs({ DATA .. "/" .. f.name .. ".old", DATA .. "/" .. f.name }) do
            local text = readAll(p)
            if text and text ~= "" then
                count = count + 1
                local when = lfs.attributes(p, "modification")
                out:write("\n\n==================== ", f.label, ": ", p:match("[^/]+$"),
                    "  (", fmtSize(#text), ", last written ",
                    when and os.date("%Y-%m-%d %I:%M %p", when) or "?", ") ====================\n")
                out:write(text)
                if text:sub(-1) ~= "\n" then out:write("\n") end
            end
        end
    end
    local crash = readAll(CRASH)
    if crash and crash ~= "" then
        local tail, n = tailLines(crash, CRASH_TAIL)
        out:write("\n\n==================== crash.log (last ", n, " lines) ====================\n")
        out:write(tail, "\n")
    end
    out:close()
    if count == 0 then
        notify("Debugging: no diagnostic logs yet (debug-all.log has only crash.log)")
    else
        notify(string.format("Debugging: %d log%s combined into debug-all.log",
            count, count == 1 and "" or "s"))
    end
end

local function allLeftovers()
    -- every .log file except version.log and crash.log, plus each
    -- diagnostic's state files (deleting those restarts time windows),
    -- plus orphaned .state files no current diagnostic owns
    -- (left behind after a patch file was deleted outright)
    local files, seen = {}, {}
    local function add(p)
        if not seen[p] then seen[p] = true files[#files + 1] = p end
    end
    local diags = scan()
    for _i, dir in ipairs({ DATA, SETTINGS_DIR }) do
        pcall(function()
            for entry in lfs.dir(dir) do
                local low = entry:lower()
                if (low:sub(-4) == ".log" or low:sub(-8) == ".log.old")
                   and entry ~= "version.log" and entry ~= "crash.log"
                   and lfs.attributes(dir .. "/" .. entry, "mode") == "file" then
                    add(dir .. "/" .. entry)
                end
            end
        end)
    end
    -- 1.5.1 (TK): OrbitShelf's own logs folder (2.2.17+)
    pcall(function()
        local dir = SETTINGS_DIR .. "/orbitshelf/logs"
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for entry in lfs.dir(dir) do
            local low = entry:lower()
            if (low:sub(-4) == ".log" or low:sub(-8) == ".log.old" or low:sub(-6) == ".state")
               and lfs.attributes(dir .. "/" .. entry, "mode") == "file" then
                add(dir .. "/" .. entry)
            end
        end
    end)
    for _i, d in ipairs(diags) do
        for _j, n in ipairs(d.states or {}) do
            for _k, dir in ipairs({ DATA, SETTINGS_DIR }) do
                local p = dir .. "/" .. n
                if lfs.attributes(p, "mode") == "file" then add(p) end
            end
        end
        -- and everything else it owns (markers, stamps, -meta files named
        -- after it): the same files Delete Log takes for one diagnostic
        for _j, p in ipairs(filesOf(d)) do add(p) end
    end
    for _i, dir in ipairs({ DATA, SETTINGS_DIR }) do
        pcall(function()
            for entry in lfs.dir(dir) do
                local low = entry:lower()
                if low:sub(-6) == ".state"
                   and (low:find("diagnostic", 1, true) or low:find("buildtime", 1, true))
                   and lfs.attributes(dir .. "/" .. entry, "mode") == "file" then
                    local is_owned = false
                    for _j, d in ipairs(diags) do
                        for _k, n in ipairs(d.states or {}) do
                            if entry == n then is_owned = true break end
                        end
                        if not is_owned then
                            for _k, p in ipairs(d.prefixes or {}) do
                                if entry:sub(1, #p) == p then is_owned = true break end
                            end
                        end
                        if is_owned then break end
                    end
                    if not is_owned then add(dir .. "/" .. entry) end
                end
            end
        end)
    end
    return files
end

-- 1.5.1 (TK): everything: the logs and state files, OrbitShelf's logs, and crash.log
-- emptied (in place: KOReader keeps writing to it); only version.log stays
local function deleteAll()
    local files = allLeftovers()
    local crash_size = fileSize(CRASH) or 0
    if #files == 0 and crash_size == 0 then notify("Debugging: no logs to delete") return end
    confirm(string.format("Delete %d log and state file%s and empty crash.log?\n\nOnly version.log is kept.",
        #files, #files == 1 and "" or "s"), "Delete", function()
        local n = 0
        for _i, p in ipairs(files) do
            scanDirty()
            if os.remove(p) then n = n + 1 end
        end
        local emptied = false
        if crash_size > 0 then
            local f = io.open(CRASH, "w")
            if f then f:close() emptied = true end
        end
        notify(string.format("Debugging: deleted %d file%s%s", n, n == 1 and "" or "s",
            emptied and ", crash.log emptied" or ""))
    end)
end

local function clearCrash()
    if not fileSize(CRASH) or fileSize(CRASH) == 0 then
        notify("Debugging: crash.log is already empty")
        return
    end
    confirm("Empty crash.log?", "Clear", function()
        -- emptied in place: KOReader keeps writing to the same file
        local f = io.open(CRASH, "w")
        if f then f:close() notify("Debugging: crash.log cleared")
        else notify("Debugging: couldn't clear crash.log") end
    end)
end

local function refresh(tm)
    if tm and tm.updateItems then tm:updateItems() end
end

local function deleteFiles(files)
    scanDirty()
    local n = 0
    for _i, p in ipairs(files) do if os.remove(p) then n = n + 1 end end
    return n
end

-- Every copy of the patch: on, off, old-style .disabled.
local function patchCopies(base)
    local out = {}
    for _i, p in ipairs({ PATCHES .. "/" .. base .. ".lua", OFF_DIR .. "/" .. base .. ".lua",
                          OFF_DIR .. "/" .. base .. ".lua.disabled", PATCHES .. "/" .. base .. ".lua.disabled" }) do
        if lfs.attributes(p, "mode") == "file" then out[#out + 1] = p end
    end
    return out
end

local debugSwitches -- defined below (Debug switches); Restart Timers asks it for OrbitShelf's stamp

-- Restart Timers: every diagnostic's stamp / state files (not its logs), so each
-- starts a fresh window and a fresh stop-after count at the next start
local function timerFiles()
    local files, seen = {}, {}
    local function add(p)
        if not seen[p] and lfs.attributes(p, "mode") == "file" then
            seen[p] = true
            files[#files + 1] = p
        end
    end
    -- 1.6.1: OrbitShelf's Diagnostics stamp (only while OrbitShelf runs)
    for _i, sw in ipairs(debugSwitches()) do if sw.state then add(sw.state) end end
    for _i, d in ipairs(scan()) do
        for _j, n in ipairs(d.states or {}) do
            for _k, dir in ipairs({ DATA, SETTINGS_DIR }) do add(dir .. "/" .. n) end
        end
        for _j, p in ipairs(filesOf(d)) do
            local low = p:lower()
            if not (low:find("%.log$") or low:find("%.log%.old$")) then add(p) end
        end
    end
    return files
end

local function restartTimers()
    local files = timerFiles()
    if #files == 0 then notify("Debugging: no timers to restart") return end
    confirm(string.format("Start every diagnostic's time window again?\n\n%d stamp file%s deleted; logs are kept.",
        #files, #files == 1 and "" or "s"), "Restart Timers", function()
        local n = 0
        scanDirty()
        for _i, p in ipairs(files) do if os.remove(p) then n = n + 1 end end
        notify(string.format("Debugging: %d timer%s restarted", n, n == 1 and "" or "s"))
        changed(true)
    end)
end

-- ---------------------------------------------------------------------------
-- Menu
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Debug switches inside patches and plugins
-- ---------------------------------------------------------------------------
-- Debug switch contract v1: a patch lists its own in package.loaded.debug_switches,
-- [id] = { label = "...", is_on = function, off = function, on = function (optional, 1.6.1:
-- then it's a real switch here) }. Known here too: OrbitShelf's Diagnostics and Translation
-- Diagnostics (plugin settings, live through its core module, only while it runs).
debugSwitches = function()
    local list, seen = {}, {}
    local reg = package.loaded.debug_switches
    if type(reg) == "table" then
        for id, sw in pairs(reg) do
            if type(sw) == "table" and type(sw.is_on) == "function" and type(sw.off) == "function" then
                list[#list + 1] = { id = id, label = tostring(sw.label or id), is_on = sw.is_on, off = sw.off,
                    on = type(sw.on) == "function" and sw.on or nil } -- 1.6.1: on() is optional
                seen[id] = true
            end
        end
    end
    -- 1.5.1 (TK): OrbitShelf's Translation Diagnostics goes off with the rest.
    -- 1.6.1 (TK, m79): OrbitShelf's two switches turn on here too (the same calls as its
    -- own menu), and show only while OrbitShelf is running (like a removed diagnostic
    -- patch, no OrbitShelf = no rows; its saved times stay)
    local O = package.loaded["orbitshelf_core"]
    if type(O) == "table" and type(O.cfg) == "table" then
        if not seen.orbitshelf_translation then
            list[#list + 1] = { id = "orbitshelf_translation", label = "OrbitShelf Translations",
                is_on = function() return O.cfg.lang_diag == true end,
                on = function()
                    O.cfg.lang_diag, O.cfg.lang_diag_since = true, os.time()
                    if type(O.saveConfig) == "function" then O.saveConfig() end
                    if type(O.i18n) == "table" and type(O.i18n.setDiag) == "function" then pcall(O.i18n.setDiag, true) end
                end,
                off = function()
                    O.cfg.lang_diag, O.cfg.lang_diag_since = false, false
                    if type(O.saveConfig) == "function" then O.saveConfig() end
                    if type(O.i18n) == "table" and type(O.i18n.setDiag) == "function" then pcall(O.i18n.setDiag, false) end
                end }
        end
        if not seen.orbitshelf_diagnostics then
            list[#list + 1] = { id = "orbitshelf_diagnostics", label = "OrbitShelf", stem = "orbitshelf",
                is_on = function() return O.cfg.diagnostics == true end,
                on = function()
                    O.cfg.diagnostics = true
                    if type(O.saveConfig) == "function" then O.saveConfig() end
                    -- a fresh window and a fresh Stop After, as OrbitShelf's own switch does
                    if type(O.startDiag) == "function" then pcall(O.startDiag, true) end
                end,
                off = function()
                    O.cfg.diagnostics = false
                    if type(O.saveConfig) == "function" then O.saveConfig() end
                end,
                state = type(O.dataSubDir) == "function" and (O.dataSubDir("logs") .. "/diagnostics.state") or nil }
        end
    end
    table.sort(list, function(a, b) return a.label < b.label end)
    return list
end

local function debugOnCount()
    local n = 0
    for _i, d in ipairs(scan()) do if d.on then n = n + 1 end end
    for _i, sw in ipairs(debugSwitches()) do
        local ok, on = pcall(sw.is_on)
        if ok and on then n = n + 1 end
    end
    return n
end

local function turnOffAllDebug(tm)
    local names, moved = {}, 0
    migrate()
    dtEnd() -- the ones running stop logging now, not only from the next start
    for _i, d in ipairs(scan()) do
        if d.on and setOn(d, false) then moved = moved + 1 end
    end
    for _i, sw in ipairs(debugSwitches()) do
        local ok, on = pcall(sw.is_on)
        if ok and on then
            local okO, err = pcall(sw.off)
            if okO then
                names[#names + 1] = sw.label
            else
                logger.warn("debugging menu: couldn't turn off", sw.label, err)
            end
        end
    end
    refresh(tm)
    if moved == 0 and #names == 0 then
        notify("Debugging: nothing was on")
        return
    end
    local parts = {}
    if moved > 0 then
        parts[#parts + 1] = string.format("%d diagnostic%s", moved, moved == 1 and "" or "s")
    end
    for _i, n in ipairs(names) do parts[#parts + 1] = n end
    logger.info("debugging menu: turned off " .. table.concat(parts, ", "))
    if moved > 0 then
        notify("Debug off: " .. table.concat(parts, ", "))
        changed(true)
    else
        notify("Debug off: " .. table.concat(parts, ", "))
    end
end

-- Test Mode (2-zz-test-mode.lua): a patch switched like a diagnostic, kept apart
-- from them. Switching it off while Test Mode itself is on turns that off first,
-- through its own toggle, so its Reset Test Books question still comes.
local TEST_BASE = "2-zz-test-mode"

local function testPatch()
    local on, path = locate(TEST_BASE)
    if not path then return nil end
    return { base = TEST_BASE, name = "Test Mode", on = on, path = path }
end

local function testModeActive()
    return G_reader_settings:isTrue("test_mode")
end

local function testModeOff()
    for _i, mod in ipairs({ "apps/filemanager/filemanager", "apps/reader/readerui" }) do
        local M = package.loaded[mod]
        if type(M) == "table" and type(M.onToggleTestMode) == "function" then
            local ok, err = pcall(M.onToggleTestMode)
            if not ok then logger.warn("debugging menu: couldn't turn Test Mode off", err) end
            return
        end
    end
end

-- off: Test Mode itself first (when on), then the patch. after(moved), when given, is
-- called once it's done. 1.5.1: with Test Mode 1.0.3+ (package.loaded.test_mode_off) the
-- patch goes off only after its Put Back picker has been answered (✕: it stays on)
local function setTestPatch(on, after)
    local d = testPatch()
    local function report(moved)
        if after then after(moved) end
        return moved
    end
    if not d or d.on == on then return report(false) end
    local tm_off = package.loaded.test_mode_off
    if not on and type(tm_off) == "function" then
        local okT = pcall(tm_off, function(ok)
            if ok then
                report(setOn(d, false))
            else
                logger.info("debugging menu: Test Mode patch left on (Put Back not answered)")
                report(false)
            end
        end)
        if okT then return nil end
    end
    if not on and testModeActive() then testModeOff() end
    return report(setOn(d, on))
end

-- ---------------------------------------------------------------------------
-- 1.6.0 (TK, mockup m52): the menu as groups, A to Z with Help last, shown in
-- OrbitShelf's settings window when OrbitShelf 2.2.17+ is there, else in KOReader's
-- menu with the same groups. Turn Off All Debug heads every group. A diagnostic's
-- own times and log are a page of its own (was: hold it).
-- ---------------------------------------------------------------------------

-- OrbitShelf's settings window, when it's there and takes another patch's groups
local function windowReady()
    local O = package.loaded["orbitshelf_core"]
    if type(O) ~= "table" then return nil end
    if type(O.Settings) ~= "table" then pcall(require, "orbitshelf_settings") end
    if type(O.Settings) == "table" and O.Settings.OPTS and type(O.Settings.show) == "function" then return O end
    return nil
end

-- the window shuts first for anything Test Mode shows (its questions and Put Back
-- picker), so they land on top of the screen, not under the window
local function closeWindow()
    local O = package.loaded["orbitshelf_core"]
    local S = type(O) == "table" and O.Settings or nil
    if type(S) == "table" and S.current and type(S.closeOnSleep) == "function" then pcall(S.closeOnSleep) end
end

-- OrbitShelf's logs folder (2.2.17+): how many files, how big
local function osLogs()
    local n, size = 0, 0
    pcall(function()
        local dir = SETTINGS_DIR .. "/orbitshelf/logs"
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for entry in lfs.dir(dir) do
            local p = dir .. "/" .. entry
            if lfs.attributes(p, "mode") == "file" then
                n = n + 1
                size = size + (lfs.attributes(p, "size") or 0)
            end
        end
    end)
    return n, size
end

-- Turn Off All Debug with the Test Mode patch on: asks whether that goes off too
local function turnOffWithTestMode(tm)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = "The Test Mode patch is on too. Switch it off as well?",
        ok_text = "Turn Off Test Mode Too",
        cancel_text = "Keep Test Mode",
        -- after the question has closed, so the restart question is on top
        ok_callback = function()
            UIManager:nextTick(function()
                setTestPatch(false, function(moved)
                    if moved then
                        logger.info("debugging menu: Test Mode patch switched off")
                        -- a restart question even when nothing else moved
                        local before = asked_restart
                        turnOffAllDebug(tm)
                        if asked_restart == before then changed(true) end
                    else
                        turnOffAllDebug(tm)
                    end
                end)
            end)
        end,
        cancel_callback = function()
            UIManager:nextTick(function() turnOffAllDebug(tm) end)
        end,
    })
end

-- Logging Time / Stop After as a page of choices, for all diagnostics (stem nil) or one
local function timingLabel(stem, key)
    local t = dtRead()
    local fmt = key == "window_min" and fmtMinutes or fmtDays
    local cur
    if stem then cur = t.per[stem] and t.per[stem][key] else cur = t.all[key] end
    if tonumber(cur) then return titlecase(fmt(cur)) end
    if not stem then return "Each Its Own" end
    local def = DT_DEFAULTS[stem] or {}
    local own = key == "window_min" and def.window or def.expire
    if cur == "own" then return "Its Own (" .. (own and titlecase(fmt(own)) or "?") .. ")" end
    local all_v = tonumber(t.all[key])
    return "Follow All (" .. (all_v and titlecase(fmt(all_v)) or (own and titlecase(fmt(own))) or "Its Own") .. ")"
end

local function timingPage(stem, key)
    local fmt = key == "window_min" and fmtMinutes or fmtDays
    local list = key == "window_min" and WINDOW_CHOICES or EXPIRE_CHOICES
    local function current()
        local t = dtRead()
        if stem then return t.per[stem] and t.per[stem][key] end
        return t.all[key]
    end
    local function set(v)
        local t2 = dtRead()
        if stem then
            t2.per[stem] = t2.per[stem] or {}
            t2.per[stem][key] = v
        else
            t2.all[key] = v
        end
        dtSave(t2)
        changed()
    end
    local rows = {}
    local function opt(text_func, is, v)
        rows[#rows + 1] = {
            text_func = text_func, radio = true, keep_menu_open = true,
            checked_func = is,
            callback = function(tm) set(v) refresh(tm) end,
        }
    end
    if stem then
        local def = DT_DEFAULTS[stem] or {}
        local own = key == "window_min" and def.window or def.expire
        opt(function()
            local all_v = tonumber(dtRead().all[key])
            return "Follow All (" .. (all_v and titlecase(fmt(all_v)) or (own and titlecase(fmt(own))) or "Its Own") .. ")"
        end, function() return current() == nil end, nil)
        opt(function() return "Its Own (" .. (own and titlecase(fmt(own)) or "?") .. ")" end,
            function() return current() == "own" end, "own")
    else
        opt(function() return "Each Its Own" end, function() return current() == nil end, nil)
    end
    for _i, v in ipairs(list) do
        opt(function() return titlecase(fmt(v)) end, function() return tonumber(current()) == v end, v)
    end
    return rows
end

-- a diagnostic's own page: its switch, its times, its log
local function diagPage(d0, cur)
    local rows = {}
    local d = cur()
    if not d then return rows end
    rows[#rows + 1] = {
        text_func = function()
            local x = cur()
            local pending = x and loaded[x.base] ~= nil and loaded[x.base] ~= x.on
            return d0.name .. " Diagnostics · " .. (pending and "after a restart" or (x and x.on and "on" or "off"))
        end,
        help_text = "Switches this diagnostic on or off. It takes effect after a restart (KOReader asks once).",
        checked_func = function() local x = cur() return x and x.on end,
        enabled_func = function() return cur() ~= nil end,
        keep_menu_open = true,
        callback = function(tm)
            local x = cur()
            if x and setOn(x, not x.on) then refresh(tm) changed() end
        end,
    }
    if readsTiming(d.base, d.path) then
        if (DT_DEFAULTS[d.stem] or {}).window then
            rows[#rows + 1] = {
                text_func = function() return "Logging Time · " .. timingLabel(d.stem, "window_min") end,
                help_text = "How long this diagnostic logs after each KOReader start (from the next start). Follow All uses Logging › Logging Time.",
                sub_item_table_func = function() return timingPage(d.stem, "window_min") end,
            }
        end
        rows[#rows + 1] = {
            text_func = function() return "Stop After · " .. timingLabel(d.stem, "expire_days") end,
            help_text = "How many days after its first run this diagnostic stops for good (until Restart Timers or Delete All Logs). Follow All uses Logging › Stop After.",
            sub_item_table_func = function() return timingPage(d.stem, "expire_days") end,
        }
        rows[#rows + 1] = {
            text_func = function() return "End Its Logging Now" .. (dtEnded(d.stem) and " · Ended" or "") end,
            help_text = "This diagnostic stops writing to its log now, until the next start.",
            enabled_func = function() return loaded[d.base] == true and not dtEnded(d.stem) end,
            keep_menu_open = true,
            callback = function(tm)
                dtEnd(d.stem)
                notify("Debugging: " .. d0.name .. " stopped logging (until the next start)")
                refresh(tm)
            end,
        }
    end
    rows[#rows + 1] = {
        text_func = function()
            local x = cur()
            if not x then return "Writes To · deleted" end
            if isShared(x) then return "Writes To · diagnostics.log (shared)" end
            local size = fmtSize(logSize(x))
            return "Writes To · " .. (x.logs[1] or "its own log") .. (size and (", " .. size) or "")
        end,
        enabled = false,
    }
    rows[#rows + 1] = {
        text = "Clear Its Log",
        help_text = "Removes this diagnostic's log lines (in diagnostics.log and diagnostics.log.old) and its own log and stamp files, which also restarts its time window. The diagnostic stays.",
        keep_menu_open = true,
        callback = function(tm)
            local x = cur()
            if not x then return end
            local n = deleteFiles(filesOf(x))
            local dropped = isShared(x) and deleteTagLines(x.stem) or 0
            if n == 0 and dropped == 0 then
                notify("Debugging: " .. d0.name .. " has no log") return
            end
            notify(string.format("Debugging: %s log cleared (%d file%s%s)", d0.name,
                n, n == 1 and "" or "s", dropped > 0 and (", " .. dropped .. " lines") or ""))
            refresh(tm)
        end,
    }
    rows[#rows + 1] = {
        text = "Uninstall This Diagnostic",
        help_text = "Deletes this diagnostic's patch file from the Kobo, and its log. To use it again you'd copy it back. Asks first.",
        keep_menu_open = true,
        callback = function(tm)
            local x = cur()
            if not x then return end
            local running = loaded[x.base] == true
            confirm(string.format("Uninstall the %s diagnostic?\n\nIts patch file (%s) and its log are deleted from the Kobo.", d0.name, x.base .. ".lua"), "Uninstall", function()
                local files = filesOf(x)
                for _i, p in ipairs(patchCopies(x.base)) do files[#files + 1] = p end
                local n = deleteFiles(files)
                if isShared(x) then deleteTagLines(x.stem) end
                notify(string.format("Debugging: %s diagnostic uninstalled (%d file%s)", d0.name, n, n == 1 and "" or "s"))
                refresh(tm)
                -- it keeps running (and may write a new log) until restart
                if running then changed() end
            end)
        end,
    }
    return rows
end

local function buildGroups(in_window)
    migrate()
    -- a Test Mode step: in the window, the window shuts first, then it runs
    local function outside(fn)
        return function(tm)
            if in_window then
                closeWindow()
                UIManager:nextTick(function() fn(nil) end)
            else
                fn(tm)
            end
        end
    end
    local function turnOffRow()
        return {
            text_func = function()
                local n = debugOnCount()
                local t = testPatch()
                return "Turn Off All Debug · " .. (n == 0 and "all off" or (n .. " on"))
                    .. ((t and t.on) and ", Test Mode on" or "")
            end,
            help_text = "Switches off every diagnostic (from the next restart) and the debug switches inside your patches and plugins: OrbitShelf Diagnostics and any other patch that lists one. Those go off straight away. With the Test Mode patch on, it asks whether to switch that off too.",
            keep_menu_open = true,
            callback = function(tm)
                local t = testPatch()
                if not (t and t.on) then
                    turnOffAllDebug(tm)
                    return
                end
                outside(turnOffWithTestMode)(tm)
            end,
        }
    end

    -- 1.6.0 (TK): after "Restart later", Restart Now: switch several, restart once.
    -- What waits: diagnostics (and the Test Mode patch) moved since this start, or any
    -- other change that asked for a restart
    local function waiting()
        local n = 0
        for _i, d in ipairs(scan()) do
            if loaded[d.base] ~= nil and loaded[d.base] ~= d.on then n = n + 1 end
        end
        local t = testPatch()
        if t and loaded[TEST_BASE] ~= nil and loaded[TEST_BASE] ~= t.on then n = n + 1 end
        return n
    end
    -- what's waiting, for the Restart Now question: "BookOrbit on, SimpleUI off"
    local function waitingText()
        local bits = {}
        for _i, d in ipairs(scan()) do
            if loaded[d.base] ~= nil and loaded[d.base] ~= d.on then
                bits[#bits + 1] = d.name .. (d.on and " on" or " off")
            end
        end
        local t = testPatch()
        if t and loaded[TEST_BASE] ~= nil and loaded[TEST_BASE] ~= t.on then
            bits[#bits + 1] = "Test Mode patch" .. (t.on and " on" or " off")
        end
        return bits
    end
    local function restartRow()
        return {
            text_func = function()
                local n = waiting()
                if n == 0 and not asked_restart then return "Restart Now · nothing waiting" end
                if n == 0 then return "Restart Now · changes waiting" end
                return string.format("Restart Now · %d change%s waiting", n, n == 1 and "" or "s")
            end,
            help_text = "Restarts KOReader now, so every diagnostic you switched (and any time you changed) takes effect at once.",
            enabled_func = function() return asked_restart or waiting() > 0 end,
            keep_menu_open = true,
            -- 1.6.1 (TK, m70a): asks first, naming what changes; the window closes on the
            -- tap so the tap shows straight away
            callback = function()
                if in_window then closeWindow() end
                local bits = waitingText()
                local text = "Restart KOReader now?"
                if #bits > 0 then
                    text = text .. "\n\n" .. string.format("%d change%s waiting: %s.", #bits,
                        #bits == 1 and " is" or "s are", table.concat(bits, ", "))
                end
                UIManager:nextTick(function()
                    local ConfirmBox = require("ui/widget/confirmbox")
                    UIManager:show(ConfirmBox:new{ text = text, ok_text = "Restart", cancel_text = "Not Now",
                        ok_callback = function()
                            UIManager:broadcastEvent(require("ui/event"):new("Restart"))
                        end })
                end)
            end,
        }
    end
    -- every group starts with these: Turn Off All Debug, and Restart Now (in the window
    -- only while something waits; in KOReader's menu always, greyed when nothing does)
    local function head()
        local rows = { turnOffRow() }
        if not in_window or asked_restart or waiting() > 0 then rows[#rows + 1] = restartRow() end
        return rows
    end

    -- Diagnostics
    local function allOn()
        local n = 0
        for _i, d in ipairs(scan()) do
            n = n + 1
            if not d.on then return false end
        end
        return n > 0
    end
    local diag = head()
    diag[#diag + 1] = {
        text = "All Diagnostics",
        help_text = "Every diagnostic on, or every one off (from the next restart). Test Mode isn't one of them.",
        checked_func = allOn,
        keep_menu_open = true,
        callback = function(tm)
            local on, any = not allOn(), false
            for _i, d in ipairs(scan()) do
                if d.on ~= on and setOn(d, on) then any = true end
            end
            refresh(tm)
            if any then changed() end
        end,
    }
    local list = scan()
    if #list == 0 then
        diag[#diag + 1] = { text = "No diagnostics found", enabled = false }
    end
    for _i, d0 in ipairs(list) do
        local base = d0.base
        -- current state straight from disk (cheap: one file check)
        local function cur()
            local on, path = locate(base)
            if not path then return nil end
            d0.on, d0.path = on, path
            return d0
        end
        diag[#diag + 1] = {
            text_func = function()
                local d = cur()
                if not d then return d0.name .. " · deleted" end
                local pending = loaded[base] ~= nil and loaded[base] ~= d.on
                local times
                if readsTiming(d.base, d.path) then
                    local def = DT_DEFAULTS[d.stem] or {}
                    local w = dtEffective(d.stem, "window_min")
                    local e = dtEffective(d.stem, "expire_days")
                    times = (w and fmtMinutes(w) or def.per or "own window") .. ", " .. fmtDays(e)
                    if loaded[base] and dtEnded(d.stem) then times = times .. ", ended" end
                else
                    times = "own times"
                end
                return d0.name .. " · " .. titlecase(times) .. (pending and " (after restart)" or "")
            end,
            help_text = "The switch: on or off, after a restart. Tap its name for its own times and its log.",
            checked_func = function() local d = cur() return d and d.on end,
            enabled_func = function() return cur() ~= nil end,
            keep_menu_open = true,
            checkmark_callback = function(tm)
                local d = cur()
                if d and setOn(d, not d.on) then refresh(tm) changed() end
            end,
            sub_item_table_func = function() return diagPage(d0, cur) end,
        }
    end
    local switches = debugSwitches()
    for _i, sw in ipairs(switches) do
        local function isOn() local ok, on = pcall(sw.is_on) return ok and on and true or false end
        local function flip(tm)
            local turn_on = not isOn()
            local okF, err = pcall(turn_on and sw.on or sw.off)
            if okF then
                notify("Debugging: " .. sw.label .. (turn_on and " on" or " off"))
            else
                logger.warn("debugging menu: couldn't switch", sw.label, err)
            end
            refresh(tm)
        end
        if sw.on and sw.stem then
            -- 1.6.1 (TK, m79a): a switch with its own times, like the diagnostics above
            local stem = sw.stem
            diag[#diag + 1] = {
                text_func = function()
                    local def = DT_DEFAULTS[stem] or {}
                    local w = dtEffective(stem, "window_min")
                    local e = dtEffective(stem, "expire_days")
                    local times = (w and fmtMinutes(w) or def.per or "own window") .. ", " .. fmtDays(e)
                    if dtEnded(stem) then times = times .. ", ended" end
                    return sw.label .. " · " .. titlecase(times)
                end,
                help_text = "On or off at once (no restart). Tap its name for its own times.",
                checked_func = isOn,
                keep_menu_open = true,
                checkmark_callback = flip,
                sub_item_table_func = function()
                    -- m79b: its switch, Logging Time, Stop After, End Its Logging Now, its timer
                    return {
                        { text_func = function() return sw.label .. " Diagnostics · " .. (isOn() and "on" or "off") end,
                          help_text = "On or off at once (no restart).",
                          checked_func = isOn, keep_menu_open = true, callback = flip },
                        { text_func = function() return "Logging Time · " .. timingLabel(stem, "window_min") end,
                          help_text = "How long it logs after each KOReader start, or after turning it on. Follow All uses Logging › Logging Time. Without the Debugging Menu it's its own (1 hour).",
                          sub_item_table_func = function() return timingPage(stem, "window_min") end },
                        { text_func = function() return "Stop After · " .. timingLabel(stem, "expire_days") end,
                          help_text = "How many days after it was turned on it turns itself off (until Restart Its Timer, Restart Timers or turning it on again). Follow All uses Logging › Stop After.",
                          sub_item_table_func = function() return timingPage(stem, "expire_days") end },
                        { text_func = function() return "End Its Logging Now" .. (dtEnded(stem) and " · Ended" or "") end,
                          help_text = "It stops writing now, until the next start.",
                          enabled_func = function() return isOn() and not dtEnded(stem) end,
                          keep_menu_open = true,
                          callback = function(tm)
                              dtEnd(stem)
                              notify("Debugging: " .. sw.label .. " stopped logging (until the next start)")
                              refresh(tm)
                          end },
                        { text = "Writes To · crash.log (tagged orbitshelf diag)", enabled = false },
                        { text = "Restart Its Timer",
                          help_text = "A fresh Stop After from now (and, while it's on, a fresh Logging Time). Its lines in crash.log stay.",
                          keep_menu_open = true,
                          callback = function(tm)
                              if sw.state then os.remove(sw.state) end
                              if isOn() then pcall(sw.on) end
                              notify("Debugging: " .. sw.label .. " timer restarted")
                              refresh(tm)
                          end },
                    }
                end,
            }
        elseif sw.on then
            -- 1.6.1 (m79a): a plain switch (on and off here)
            diag[#diag + 1] = {
                text = sw.label,
                help_text = "On or off at once (no restart).",
                checked_func = isOn,
                keep_menu_open = true,
                callback = flip,
            }
        else
        diag[#diag + 1] = {
            text_func = function()
                local ok, on = pcall(sw.is_on)
                return sw.label .. " · " .. ((ok and on) and "On, Tap To Turn Off" or "Off")
            end,
            help_text = "A debug switch inside a patch or plugin (it's switched on there). Tap to turn it off now.",
            enabled_func = function() local ok, on = pcall(sw.is_on) return ok and on and true or false end,
            keep_menu_open = true,
            callback = function(tm)
                local okO, err = pcall(sw.off)
                if okO then
                    notify("Debug off: " .. sw.label)
                else
                    logger.warn("debugging menu: couldn't turn off", sw.label, err)
                end
                refresh(tm)
            end,
        }
        end
    end

    -- Logging
    local logging = head()
    for _i, r in ipairs({
        {
            text_func = function() return "Logging Time · " .. timingLabel(nil, "window_min") end,
            help_text = "How long every diagnostic logs after each KOReader start (from the next start). Each Its Own keeps each one's own time. A diagnostic's own page can give it its own. Diagnostics that log per session or after each sleep keep doing that.",
            sub_item_table_func = function() return timingPage(nil, "window_min") end,
        },
        {
            text_func = function() return "Stop After · " .. timingLabel(nil, "expire_days") end,
            help_text = "How many days after its first run a diagnostic stops for good (until Restart Timers or Delete All Logs). Each Its Own keeps each one's own limit.",
            sub_item_table_func = function() return timingPage(nil, "expire_days") end,
        },
        {
            text_func = function() return "End Logging Now" .. (dtEnded("*") and " · Ended" or "") end,
            help_text = "Every diagnostic that's running stops writing to its log now, until the next start.",
            enabled_func = function() return not dtEnded("*") end,
            keep_menu_open = true,
            callback = function(tm)
                dtEnd()
                notify("Debugging: diagnostics stopped logging (until the next start)")
                refresh(tm)
            end,
        },
        {
            text = "Restart Timers",
            help_text = "Starts every diagnostic's time window again (and its days until it stops for good), from the next start. Logs are kept; Delete All Logs does this too.",
            keep_menu_open = true,
            callback = function(tm) restartTimers() refresh(tm) end,
        },
    }) do logging[#logging + 1] = r end

    -- Logs
    local logs = head()
    for _i, r in ipairs({
        {
            text_func = function() return "Diagnostics Log · " .. (fmtSize(fileSize(SHARED_LOG)) or "none") end,
            help_text = "koreader/diagnostics.log: every diagnostic writes here, each line tagged with its name.",
            enabled = false,
        },
        {
            text_func = function() return "Crash.log · " .. (fmtSize(fileSize(CRASH)) or "none") end,
            help_text = "koreader/crash.log: KOReader's own log.",
            enabled = false,
        },
        {
            text_func = function()
                local n, size = osLogs()
                if n == 0 then return "OrbitShelf Logs · none" end
                return string.format("OrbitShelf Logs · %d file%s, %s", n, n == 1 and "" or "s", fmtSize(size) or "0 B")
            end,
            help_text = "settings/orbitshelf/logs/: OrbitShelf's own logs (translations, diagnostics state).",
            enabled = false,
        },
        {
            text = "Combine Logs",
            help_text = "One file, koreader/debug-all.log: the shared diagnostics log plus the end of crash.log, to send.",
            keep_menu_open = true,
            callback = function() combine() end,
        },
        {
            text = "Clear Crash.log",
            help_text = "Empties crash.log (asks first). version.log is never touched.",
            keep_menu_open = true,
            callback = function(tm) clearCrash() refresh(tm) end,
        },
        {
            text = "Delete All Logs",
            help_text = "Empties crash.log and removes every diagnostic and OrbitShelf log and state file (this also restarts their time windows). version.log stays. Asks first.",
            keep_menu_open = true,
            callback = function(tm) deleteAll() refresh(tm) end,
        },
    }) do logs[#logs + 1] = r end

    local out = {
        { text = "Diagnostics", help_text = "Each diagnostic patch: on or off, its times and its log.", sub_item_table = diag },
        { text = "Logging", help_text = "The times every diagnostic follows.", sub_item_table = logging },
        { text = "Logs", help_text = "The logs' sizes, and tidying them up.", sub_item_table = logs },
    }

    -- Test Mode, when its patch is there. 1.6.1 (TK, m80): one switch (was the patch's
    -- switch, a restart, then Test Mode's own switch and its Turn On page). Patch loaded:
    -- Test Mode on / off at once. Not loaded: one question, the patch moves in, a start
    -- flag (Test Mode 1.0.5+ reads it) and one restart; Test Mode comes up on by itself.
    -- Off: Test Mode's Put Back picker, then the patch back to patches/debug/ and the
    -- restart question (as before). Under it, Test Mode's own rows while it runs.
    if testPatch() then
        local tmode = head()
        local function api() return package.loaded.test_mode_api end
        local function running() return loaded[TEST_BASE] == true and type(api()) == "table" end
        tmode[#tmode + 1] = {
            text_func = function()
                if not testPatch() then return "Test Mode · deleted" end
                if G_reader_settings:isTrue("test_mode_start") then return "Test Mode · starts after the restart" end
                if testModeActive() then
                    local since = tonumber(G_reader_settings:readSetting("test_mode_since"))
                    return "Test Mode · on" .. (since and (" since " .. os.date("%I:%M %p", since):gsub("^0", "")) or "")
                end
                return "Test Mode · off"
            end,
            help_text = "Nothing you do while it's on syncs or counts (BookOrbit, ShelfSync, Progress sync, Statistics, ReadMastery, the critter). Turning it off offers Put Back. If its patch isn't loaded, turning it on restarts KOReader once and Test Mode comes up on.",
            checked_func = function() return testModeActive() or G_reader_settings:isTrue("test_mode_start") end,
            enabled_func = function() return testPatch() ~= nil end,
            keep_menu_open = true,
            callback = function(tm)
                local t = testPatch()
                if not t then return end
                if G_reader_settings:isTrue("test_mode_start") then
                    -- asked, but no restart yet: tapping again cancels it (the patch stays in)
                    G_reader_settings:delSetting("test_mode_start")
                    refresh(tm)
                    return
                end
                if testModeActive() then
                    -- off: Put Back first, then the patch goes back to debug/ and the restart question
                    outside(function(tm2)
                        setTestPatch(false, function(moved)
                            if moved then refresh(tm2) changed() end
                        end)
                    end)(tm)
                    return
                end
                if running() and type(api().turnOn) == "function" then
                    outside(function()
                        local okT, err = pcall(api().turnOn)
                        if not okT then logger.warn("debugging menu: couldn't turn Test Mode on", err) end
                    end)(tm)
                    return
                end
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:show(ConfirmBox:new{
                    text = "Turn on Test Mode?\n\nNothing you do while it's on syncs or counts (BookOrbit, ShelfSync, Progress sync, Statistics, ReadMastery, the critter). When you turn it off, Put Back returns how things were.\n\nTest Mode loads with a restart: KOReader restarts now, copies how things are, then Test Mode is on.",
                    ok_text = "Restart And Turn On",
                    ok_callback = function()
                        if not t.on and not setOn(t, true) then
                            notify("Debugging: couldn't move the Test Mode patch")
                            return
                        end
                        G_reader_settings:saveSetting("test_mode_start", true)
                        pcall(G_reader_settings.flush, G_reader_settings)
                        UIManager:nextTick(function() UIManager:restartKOReader() end)
                    end,
                })
            end,
        }
        local tm_menu = package.loaded.test_mode_menu
        local tp = testPatch()
        if type(tm_menu) == "function" and tp and tp.on then
            local ok_m, m = pcall(tm_menu)
            local sub = ok_m and type(m) == "table"
                and (m.sub_item_table or (type(m.sub_item_table_func) == "function" and m.sub_item_table_func())) or nil
            if type(sub) == "table" then
                for _i, it in ipairs(sub) do
                    -- 1.6.1 (m80): its own on/off row is the switch above now
                    if type(it) == "table" and not (_i == 1 and type(it.checked_func) == "function") then
                        local row = {}
                        for k, v in pairs(it) do row[k] = v end
                        -- its separators don't matter here
                        row.separator = nil
                        if type(it.callback) == "function" then
                            row.callback = outside(it.callback)
                        end
                        tmode[#tmode + 1] = row
                    end
                end
            end
        end
        out[#out + 1] = { text = "Test Mode", help_text = "Test Mode: one switch (its patch loads with a restart when needed), and its own rows while it runs.", sub_item_table = tmode }
    end

    local function page(t, body)
        return { text = t, keep_menu_open = true,
            callback = function() UIManager:show(require("ui/widget/infomessage"):new{ text = body }) end }
    end
    out[#out + 1] = { text = "Help", sub_item_table = {
        page("Switching Diagnostics", "Diagnostics are patches whose name has \"diagnostic\" in it. On, a diagnostic sits in patches/; off, it waits in patches/debug/, where KOReader doesn't load it, so it costs nothing. A switch takes effect after a restart (asked once)."),
        page("Logs", "Every diagnostic writes to koreader/diagnostics.log, each line tagged with its name. Combine Logs puts it and the end of crash.log in debug-all.log to send. Delete All Logs empties crash.log too; version.log is never touched."),
        page("Times", "Logging Time: how long a diagnostic logs after each start. Stop After: days after its first run until it stops for good. Set them for all under Logging, or one by one on a diagnostic's own page."),
        { text = "Debugging Menu " .. VERSION, enabled = false },
    } }
    return out
end

local function menu()
    return {
        text = "Debugging",
        keep_menu_open = true,
        -- 1.6.0: decided on the tap (patches are set up before OrbitShelf loads)
        callback = function(touchmenu_instance)
            local O = windowReady()
            if not O then
                if touchmenu_instance and type(touchmenu_instance.onMenuSelect) == "function" then
                    touchmenu_instance:onMenuSelect({ text = "Debugging", sub_item_table = buildGroups(false) })
                end
                return
            end
            if touchmenu_instance and type(touchmenu_instance.closeMenu) == "function" then
                pcall(touchmenu_instance.closeMenu, touchmenu_instance)
            end
            UIManager:nextTick(function()
                local ok, shown = pcall(O.Settings.show, function() return buildGroups(true) end,
                    { title = "Debugging", version = VERSION })
                if not ok or shown == false then
                    logger.warn("debugging menu: settings window didn't open:", tostring(shown))
                    UIManager:show(require("ui/widget/infomessage"):new{
                        text = "The Debugging window didn't open. crash.log has why.", timeout = 3 })
                end
            end)
        end,
    }
end

-- Add-ons > Debugging, library only.
local TM = package.loaded.tweaks_mods or {}
package.loaded.tweaks_mods = TM
TM.entries = TM.entries or {}
TM.entries.debugging_menu = {
    text  = "Debugging",
    order = 900,
    where = "filemanager",
    build = menu,
    test_mode_home = true, -- Test Mode 1.0.2+ puts its menu here instead of Add-ons
}

-- Fallback: Tools > Debugging when the Add-ons patch isn't there (or hides us).
local function addToOrder()
    local ok, order = pcall(require, "ui/elements/filemanager_menu_order")
    if not ok or type(order) ~= "table" or type(order.tools) ~= "table" then return end
    for _i, v in ipairs(order.tools) do if v == "debugging_menu" then return end end
    local pos = #order.tools + 1
    for i, v in ipairs(order.tools) do
        if type(v) == "string" and v:find("^%-%-%-") then pos = i break end
    end
    table.insert(order.tools, pos, "debugging_menu")
end

local ok_fm, FileManagerMenu = pcall(require, "apps/filemanager/filemanagermenu")
if ok_fm and type(FileManagerMenu) == "table" and type(FileManagerMenu.setUpdateItemTable) == "function" then
    local orig = FileManagerMenu.setUpdateItemTable
    FileManagerMenu.setUpdateItemTable = function(self, ...)
        local in_addons = TM.active and (type(TM.shows) ~= "function" or TM.shows("debugging_menu"))
        if self.menu_items and not in_addons then
            addToOrder()
            local m = menu()
            m.sorting_hint = "tools"
            self.menu_items.debugging_menu = m
        end
        return orig(self, ...)
    end
end

-- First start: switch every diagnostic off (from the next restart), logs kept.
-- Done after start-up, once every patch has loaded, so nothing is renamed
-- while KOReader is still loading patches.
if not G_reader_settings:isTrue(FIRST_RUN_KEY) then
    UIManager:nextTick(function()
        migrate()
        local n = 0
        for _i, d in ipairs(scan()) do
            if d.on and setOn(d, false) then n = n + 1 end
        end
        G_reader_settings:saveSetting(FIRST_RUN_KEY, true)
        if n > 0 then
            notify(string.format("Debugging: %d diagnostic%s switched off on next restart",
                n, n == 1 and "" or "s"))
        end
    end)
end

logger.info("debugging menu " .. VERSION .. " loaded")
