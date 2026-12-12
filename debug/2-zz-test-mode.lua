--[[
    Test Mode
    Version: 1.0.5

    One switch for trying things out on the device without anything counting:
    open books, turn pages, finish them, look things up, and none of it syncs
    or lands in your stats. When you're done, it all goes back to how it was.

    While Test Mode is on (and for any book opened during it, until you put
    things back or keep them):
      - ShelfSync: no progress, status, notes or "finished" to StoryGraph,
        Goodreads, Hardcover or the others, and no auto-linking; nothing is
        queued to go out later either.
      - BookOrbit: no progress push or pull, book sync, highlight exchange,
        library sweep or close/sleep sync; nothing queued.
      - KOSync (Progress sync): no push or pull.
      - Statistics: the book is treated as if statistics were off, so no
        reading time, pages or book entry reach statistics.sqlite3. Reading
        Insights and Reading Log read from there, so they don't see it either.
      - ReadMastery (and ReadMastery Quests): no session, XP or quest progress.
      - SimpleUI: the critter doesn't react to the session and the daily
        challenge doesn't count it.
    Everything local still works as normal, so you can test it.

    Turning it on copies how things are right now: History, look-ups (the
    dictionary's and Wikipedia's lists, Vocabulary Builder), OrbitShelf's
    per-book data (history, look-ups, stats), its queue and saved state, the
    settings (KOReader's and OrbitShelf's), and the list of books on the
    device. Each book you open is copied too (its sidecar: page, status,
    highlights, notes, bookmarks, Track Reading Location's place).

    Turning it off shows Put Back: one tick for each kind of thing that
    changed (rows with nothing in them don't show), a count to tap for exactly
    what goes back, and Put Back / Keep Everything. Settings start unticked
    (changing one is usually on purpose); the ticks you choose are remembered.
    Books downloaded during the test are removed (they stay in BookOrbit).
    Keep Everything asks once: test reads then sync and count from now on.
    Turned off with a book open: the picker shows when you're back in the
    file browser. After 24 hours it turns itself off and puts back what's
    ticked (never settings), then says what it did.

    The copies stay in <koreader>/test-mode/ until Test Mode is next turned
    on, so nothing is lost if a put-back goes wrong. What was copied and put
    back is written to crash.log, one line each.

    Menu: with the Debugging Menu patch, at the top of Add-ons -> Debugging
    (1.4.4+); otherwise Tools -> Add-ons -> Test Mode (Maintenance), or Tools
    when the Add-ons patch isn't installed. Gesture: "Toggle Test Mode" (General).

    Named 2-zz- so it loads after every other patch and sits on top of their
    hooks (ReadMastery Quests, ShelfSync Tweaks, BookOrbit Tweaks). Anything it
    can't find to hold back (a plugin update renamed it) is written to crash.log
    at start-up, so a gap never goes unnoticed. No timers.

    Settings: test_mode, test_mode_since, test_mode_books, test_mode_ticks,
    test_mode_ask, test_mode_start (G_reader_settings). Copies: <koreader>/test-mode/.

    Changelog: changelog/2-zz-test-mode.md

    https://github.com/BrownTigerz/-KOReader.patches
]]

local VERSION = "1.0.5"
local ID = "test_mode"
local TAG = "test mode:"
local MAX_AGE = 24 * 3600

local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local userpatch = require("userpatch")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

-- 1.0.4: a real path. On a Kobo KOReader's folder is the relative ".", which 1.0.3 turned
-- into the system's read-only root, so nothing was ever copied.
local function absPath(p)
    if type(p) ~= "string" or p:sub(1, 1) == "/" then return p end
    local cwd = lfs.currentdir()
    if type(cwd) ~= "string" or cwd == "" then return p end
    p = p:gsub("^%./+", "")
    if p == "." or p == "" then return cwd end
    return cwd .. "/" .. p
end
local BACKUP_DIR = absPath(DataStorage:getDataDir()) .. "/test-mode"

local on = G_reader_settings:isTrue("test_mode")
local books = G_reader_settings:readSetting("test_mode_books") or {}
local held = {} -- what was held back this session: label -> count

local function saveBooks()
    if next(books) then
        G_reader_settings:saveSetting("test_mode_books", books)
    else
        G_reader_settings:delSetting("test_mode_books")
    end
end

local function bookCount()
    local n = 0
    local k = next(books)
    while k ~= nil do
        n = n + 1
        k = next(books, k)
    end
    return n
end

local function note(text)
    pcall(function()
        require("ui/widget/notification"):notify(text)
    end)
end

local function openFile(inst)
    local ui = type(inst) == "table" and inst.ui
    local doc = type(ui) == "table" and ui.document
    if type(doc) ~= "table" then
        local ReaderUI = package.loaded["apps/reader/readerui"]
        local r = type(ReaderUI) == "table" and ReaderUI.instance
        doc = type(r) == "table" and r.document
    end
    return type(doc) == "table" and doc.file or nil
end

-- Test Mode on, or the book in question was opened during it (until reset)
local function testing(inst)
    if on then return true end
    local f = openFile(inst)
    return f ~= nil and books[f] ~= nil
end

---------------------------------------------------------------------------
-- Holding things back
---------------------------------------------------------------------------

local missing = {}

-- KOReader turns a plugin's on* handlers into callable tables (its handler
-- sandbox), so "a function" isn't enough to tell a method is there
local function callable(v)
    if type(v) == "function" then return true end
    local mt = type(v) == "table" and getmetatable(v)
    return type(mt) == "table" and mt.__call ~= nil
end

local ours = setmetatable({}, { __mode = "k" }) -- the wrappers below
local warned = {}

-- Replace cls[name]: while testing, it doesn't run (blocked(self, ...) instead,
-- when given, for callers that wait for an answer). Checked again at every
-- instantiation, so a patch that redefines a method later still gets wrapped.
local function gate(cls, name, label, blocked, optional)
    local orig = cls[name]
    if ours[orig] then return end
    if not callable(orig) then
        if not optional then missing[#missing + 1] = label .. "." .. name end
        return
    end
    local wrapper
    wrapper = function(self, ...)
        if testing(self) then
            held[label] = (held[label] or 0) + 1
            if blocked then return blocked(self, ...) end
            return nil
        end
        return orig(self, ...)
    end
    ours[wrapper] = true
    cls[name] = wrapper
end

local function reportMissing(label)
    if #missing > 0 then
        local text = label .. ": couldn't find " .. table.concat(missing, ", ")
            .. " - not held back in Test Mode (plugin changed?)"
        if not warned[text] then
            warned[text] = true
            logger.warn(TAG, text)
        end
        missing = {}
    end
end

-- at every instantiation of the plugin (gate() skips what's already wrapped)
local function once(plugin, fn, label)
    if type(plugin) ~= "table" then return end
    local ok, err = pcall(fn, plugin)
    if not ok then logger.warn(TAG, label .. " hooks failed:", err) end
    reportMissing(label)
end

-- Statistics: the book opens as if statistics were off (no book row, no page
-- times); nothing is written while testing.
userpatch.registerPatchPluginFunc("statistics", function(plugin)
    once(plugin, function(cls)
        local orig_ready = cls.onReaderReady
        if ours[orig_ready] then
            -- already wrapped
        elseif not callable(orig_ready) then
            missing[#missing + 1] = "Statistics.onReaderReady"
        else
            local wrapper
            wrapper = function(self, ...)
                if testing(self) and type(self.settings) == "table" then
                    held.Statistics = (held.Statistics or 0) + 1
                    self._test_mode = true
                    local was = self.settings.is_enabled
                    self.settings.is_enabled = false
                    local ok, ret = pcall(orig_ready, self, ...)
                    self.settings.is_enabled = was
                    self.is_doc_not_frozen = false
                    if not ok then logger.warn(TAG, "statistics ready:", ret) end
                    return ret
                end
                return orig_ready(self, ...)
            end
            ours[wrapper] = true
            cls.onReaderReady = wrapper
        end
        local names = { "insertDB", "onPageUpdate", "onPosUpdate", "onAnnotationsModified", "onBookMetadataChanged" }
        for i = 1, #names do
            local name = names[i]
            local orig = cls[name]
            if ours[orig] then
                -- already wrapped
            elseif not callable(orig) then
                missing[#missing + 1] = "Statistics." .. name
            else
                local wrapper = function(self, ...)
                    if self._test_mode or testing(self) then return nil end
                    return orig(self, ...)
                end
                ours[wrapper] = true
                cls[name] = wrapper
            end
        end
    end, "Statistics")
end)

-- KOSync (Progress sync)
userpatch.registerPatchPluginFunc("kosync", function(plugin)
    once(plugin, function(cls)
        local names = { "onReaderReady", "updateProgress", "getProgress", "_onCloseDocument",
            "_onPageUpdate", "onKOSyncPushProgress", "onKOSyncPullProgress" }
        for i = 1, #names do gate(cls, names[i], "KOSync") end
    end, "KOSync")
end)

-- ShelfSync: every provider's engine (StoryGraph, Goodreads, Hardcover, ...)
local function shelfsyncAnswer(cb_index)
    return function(self, ...)
        local cb = select(cb_index, ...)
        if type(cb) == "function" then pcall(cb, nil, _("Test Mode")) end
        return nil
    end
end

userpatch.registerPatchPluginFunc("shelfsync", function(plugin)
    once(plugin, function()
        local ok, SyncEngine = pcall(require, "shelfsync/lib/common/sync_engine")
        if not ok or type(SyncEngine) ~= "table" then
            missing[#missing + 1] = "shelfsync/lib/common/sync_engine"
            return
        end
        -- (onSuspend is left alone: it only cancels what's waiting)
        local names = { "onReaderReady", "onPageUpdate", "onPosUpdate", "onUpdatePos",
            "onDocumentClose", "onEndOfBook", "onNote", "onPullPosition",
            "_queueClosingProgress", "startReadCache" }
        for i = 1, #names do gate(SyncEngine, names[i], "ShelfSync") end
        gate(SyncEngine, "onUpdateProgress", "ShelfSync", shelfsyncAnswer(1))   -- (cb, ...)
        gate(SyncEngine, "updatePageNow", "ShelfSync", shelfsyncAnswer(1))      -- (cb, value, type)
        gate(SyncEngine, "_saveBookStatus", "ShelfSync", shelfsyncAnswer(3))    -- (file, status, cb)
        gate(SyncEngine, "_handlePageUpdate", "ShelfSync", shelfsyncAnswer(4))  -- (file, value, now, cb)
        -- a status changed from the file browser (Bookshelf's book menu): that
        -- book's own test state decides, or Test Mode itself
        local orig = SyncEngine.onDocSettingsItemsChanged
        if ours[orig] then
            -- already wrapped
        elseif not callable(orig) then
            missing[#missing + 1] = "ShelfSync.onDocSettingsItemsChanged"
        else
            local wrapper = function(self, file, ...)
                if on or (file and books[file]) then
                    held.ShelfSync = (held.ShelfSync or 0) + 1
                    return nil
                end
                return orig(self, file, ...)
            end
            ours[wrapper] = true
            SyncEngine.onDocSettingsItemsChanged = wrapper
        end
        -- the manual actions (gestures, ShelfSync Tweaks' Link & Update / Sync All):
        -- a note instead, and no Wi-Fi switched on for nothing
        local function manual()
            note(_("Test Mode: ShelfSync held back"))
            return true
        end
        gate(plugin, "onShelfSyncUpdateAllProgress", "ShelfSync", manual)
        local extra = { "onShelfSyncAllUpdateProgress", "onShelfSyncHub", "onShelfSyncHubLink", "onShelfSyncHubStatus" }
        for i = 1, #extra do gate(plugin, extra[i], "ShelfSync", manual, true) end
    end, "ShelfSync")
end)

-- BookOrbit
userpatch.registerPatchPluginFunc("bookorbit", function(plugin)
    once(plugin, function(cls)
        local names = { "onReaderReady", "_onCloseDocument", "_onPageUpdate", "_onSuspend",
            "_onNetworkDisconnecting", "enqueueLifecycleSnapshot", "requestProgressPush",
            "requestProgressPull", "requestAnnotationExchange", "scheduleOpenAnnotationSync",
            "exchangeAnnotationsForOpenBook", "requestOpenBookMatch", "requestManualBookSync",
            "requestSweep", "updateProgress", "getProgress", "onBookOrbitSyncBook",
            "onBookOrbitPushProgress", "onBookOrbitPullProgress", "onBookOrbitSyncNow" }
        for i = 1, #names do gate(cls, names[i], "BookOrbit") end
        -- book sync started from anywhere else (OrbitShelf's Sync, the Side Panel)
        local okS, BookSync = pcall(require, "bookorbit_book_sync")
        if okS and type(BookSync) == "table" and ours[BookSync.run] then
            -- already wrapped
        elseif okS and type(BookSync) == "table" and callable(BookSync.run) then
            local orig = BookSync.run
            local wrapper
            wrapper = function(opts, ...)
                if testing(nil) then
                    held.BookOrbit = (held.BookOrbit or 0) + 1
                    if type(opts) == "table" and opts.interactive then note(_("Test Mode: BookOrbit sync held back")) end
                    return false
                end
                return orig(opts, ...)
            end
            ours[wrapper] = true
            BookSync.run = wrapper
        else
            missing[#missing + 1] = "bookorbit_book_sync.run"
        end
    end, "BookOrbit")
end)

-- ReadMastery (+ ReadMastery Quests, which wraps the same handlers)
local function readmastery(plugin)
    once(plugin, function(cls)
        local names = { "onReaderReady", "onPageUpdate", "onCloseDocument" }
        for i = 1, #names do gate(cls, names[i], "ReadMastery") end
        gate(cls, "onEndOfBook", "ReadMastery", nil, true)
    end, "ReadMastery")
end
userpatch.registerPatchPluginFunc("ReadMastery", readmastery)
userpatch.registerPatchPluginFunc("readmastery", readmastery)

-- SimpleUI: no critter reaction / daily challenge from a test session
userpatch.registerPatchPluginFunc("simpleui", function(plugin)
    once(plugin, function(cls)
        gate(cls, "_recordCritterReactions", "SimpleUI", function(self)
            self._critter_session = nil
            return nil
        end)
    end, "SimpleUI")
end)

---------------------------------------------------------------------------
-- Copies: how things were before the test
---------------------------------------------------------------------------

local SETTINGS_DIR = absPath(DataStorage:getSettingsDir())
local DATA_DIR = absPath(DataStorage:getDataDir())
local OS_DIR = SETTINGS_DIR .. "/orbitshelf"
local MANIFEST = BACKUP_DIR .. "/manifest.lua"
local SHELF = BACKUP_DIR .. "/books-on-device.txt"

-- copied whole when Test Mode turns on (a file that isn't there is noted, so a new one goes)
local FILES = {
    history = { DATA_DIR .. "/history.lua" },
    lookups = { SETTINGS_DIR .. "/lookup_history.lua", SETTINGS_DIR .. "/wikipedia_history.lua",
        SETTINGS_DIR .. "/vocabulary_builder.sqlite3" },
    state = { OS_DIR .. "/state.lua" },
    os_settings = { OS_DIR .. "/settings.lua" },
}
local FILE_KEYS = { "history", "lookups", "state", "os_settings" }
-- OrbitShelf's per-book folders, copied file by file
local OS_SUBDIRS = { "history", "lookups", "stats" }
-- KOReader settings that aren't yours to put back (or change on their own)
local SKIP = { test_mode = true, test_mode_since = true, test_mode_books = true, test_mode_ticks = true,
    test_mode_ask = true, test_mode_start = true, lastfile = true, lastdir = true,
    orbitshelf_tweaks = true } -- OrbitShelf 2.2.17's copy of its settings (shown under OrbitShelf)

local function readAll(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function writeAll(path, s)
    local f = io.open(path, "wb")
    if not f then return false end
    local okW = f:write(s)
    local okC = f:close()
    return okW ~= nil and okW ~= false and okC ~= nil and okC ~= false
end

local function isDir(path) return lfs.attributes(path, "mode") == "directory" end
local function isFile(path) return lfs.attributes(path, "mode") == "file" end

-- 1.0.4: a relative path stays relative (1.0.3 always started from "/"); true when it's there
local function mkdirs(path)
    local acc = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        if part ~= "." then
            acc = acc .. "/" .. part
            if not isDir(acc) then lfs.mkdir(acc) end
        end
    end
    return isDir(path)
end

local function removeTree(path)
    if not isDir(path) then
        os.remove(path)
        return
    end
    for name in lfs.dir(path) do
        if name ~= "." and name ~= ".." then removeTree(path .. "/" .. name) end
    end
    lfs.rmdir(path)
end

local function baseName(path) return (path:match("([^/]+)$") or path) end
local function bookName(path) return (baseName(path):gsub("%.[^.]+$", "")) end

-- a Lua file's table (sidecar, settings, History), or nil
local function loadTable(path)
    if not path or not isFile(path) then return nil end
    local ok, t = pcall(dofile, path)
    return ok and type(t) == "table" and t or nil
end

local function dumpOf(v)
    local ok, s = pcall(function() return require("dump")(v) end)
    return ok and s or tostring(v)
end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    return dumpOf(a) == dumpOf(b)
end

local manifest -- read on first use
-- 1.0.4: only a complete, checked copy counts (ok = true, written by 1.0.4+); fresh: from the
-- file again, not what's in memory
local function readManifest(fresh)
    if fresh or manifest == nil then manifest = loadTable(MANIFEST) or false end
    return (manifest and manifest.ok == true) and manifest or nil
end

-- true when it's on the card and reads back the same
local function writeManifest(m)
    local okW = writeAll(MANIFEST, "return " .. dumpOf(m) .. "\n")
    local back = okW and loadTable(MANIFEST) or nil
    manifest = back or false
    return back ~= nil and back.ok == m.ok and back.done == m.done
end

-- the copies are still waiting for Put Back or Keep
local function pending()
    local m = readManifest()
    return next(books) ~= nil or (m ~= nil and not m.done)
end

local function clock(t)
    local ok, s = pcall(function()
        return require("datetime").secondsToHour(t, G_reader_settings:isTrue("twelve_hour_clock"))
    end)
    if not ok or not s then s = os.date("%H:%M", t) end
    if os.date("%Y%m%d", t) ~= os.date("%Y%m%d") then s = os.date("%b %d, ", t) .. s end
    return s
end

-- every book file under the home folder (hidden folders and .sdr skipped)
local function booksOnDevice()
    local out = {}
    local okR, DocumentRegistry = pcall(require, "document/documentregistry")
    local home = G_reader_settings:readSetting("home_dir")
    if type(home) ~= "string" then
        local okD, Device = pcall(require, "device")
        home = okD and Device.home_dir or nil
    end
    if not okR or type(home) ~= "string" or not isDir(home) then return out, nil end
    local seen = 0
    local function walk(dir, depth)
        if depth > 12 or seen > 30000 then return end
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, state do
            seen = seen + 1
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local p = dir .. "/" .. name
                local mode = lfs.attributes(p, "mode")
                if mode == "directory" then
                    walk(p, depth + 1)
                elseif mode == "file" and DocumentRegistry:hasProvider(p) then
                    out[#out + 1] = p
                end
            end
        end
    end
    walk(home, 0)
    return out, home
end

-- 1.0.4: read back and checked
local function copyFile(src, dst)
    local data = readAll(src)
    if data == nil or not writeAll(dst, data) then return false end
    local back = readAll(dst)
    return back ~= nil and #back == #data and back == data
end

-- Test Mode turned on: copy how everything is now. 1.0.4: true, n_files when every copy
-- is there and checked; false, why otherwise (Test Mode then doesn't turn on)
local function snapshotAll()
    local old = readManifest(true)
    if old and not old.done then return true, 0 end -- the copies from before the last test are still the "before"
    -- the last test's copies go; the safety copies (from Put Back) stay
    if next(books) == nil and isDir(BACKUP_DIR) then
        for name in lfs.dir(BACKUP_DIR) do
            if name ~= "." and name ~= ".." and name ~= "safety" then removeTree(BACKUP_DIR .. "/" .. name) end
        end
    end
    if not mkdirs(BACKUP_DIR .. "/files") then
        return false, T(_("couldn't make the folder %1"), BACKUP_DIR)
    end
    local m = { since = os.time(), files = {}, dirs = {}, version = VERSION }
    local n_files, n = 0, 0
    for i = 1, #FILE_KEYS do
        local list = FILES[FILE_KEYS[i]]
        for j = 1, #list do
            local src = list[j]
            n = n + 1
            local dst = BACKUP_DIR .. "/files/" .. n .. "-" .. baseName(src)
            if isFile(src) then
                if not copyFile(src, dst) then return false, T(_("couldn't copy %1"), src) end
                m.files[src] = dst
                n_files = n_files + 1
            elseif lfs.attributes(src, "mode") == nil then
                m.files[src] = false -- really not there: one made during the test goes
            else
                return false, T(_("couldn't read %1"), src)
            end
        end
    end
    if isDir(OS_DIR) then
        for i = 1, #OS_SUBDIRS do
            local sub = OS_SUBDIRS[i]
            local dir = OS_DIR .. "/" .. sub
            local to = BACKUP_DIR .. "/orbitshelf/" .. sub
            if isDir(dir) then
                if not mkdirs(to) then return false, T(_("couldn't make the folder %1"), to) end
                local names = {}
                for name in lfs.dir(dir) do
                    if name:match("%.lua$") and isFile(dir .. "/" .. name) then
                        if not copyFile(dir .. "/" .. name, to .. "/" .. name) then
                            return false, T(_("couldn't copy %1"), dir .. "/" .. name)
                        end
                        names[name] = true
                        n_files = n_files + 1
                    end
                end
                m.dirs[sub] = names
            end
        end
    end
    -- KOReader's settings, as saved right now
    pcall(function() G_reader_settings:flush() end)
    local grs_file = absPath(G_reader_settings.file)
    if type(grs_file) ~= "string" or not copyFile(grs_file, BACKUP_DIR .. "/settings.reader.lua") then
        return false, _("couldn't copy KOReader's settings")
    end
    m.settings = BACKUP_DIR .. "/settings.reader.lua"
    local list = booksOnDevice()
    if not writeAll(SHELF, table.concat(list, "\n")) or (readAll(SHELF) or "") ~= table.concat(list, "\n") then
        return false, _("couldn't save the list of books on the device")
    end
    m.shelf, m.shelf_n = SHELF, #list
    m.ok = true
    if not writeManifest(m) then
        manifest = nil
        return false, _("couldn't save the list of copies")
    end
    logger.info(TAG, "copied: " .. n_files .. " files and KOReader's settings (all checked), " .. #list
        .. " books on the device, in " .. BACKUP_DIR)
    return true, n_files
end

-- a book opened while it's on: its sidecar as it was
local function snapshot(file)
    if books[file] then return end
    local rec = { at = os.time() }
    -- 1.0.4: no_sidecar only when there really was none; a copy that fails marks the book
    -- unsafe: Put Back then leaves it as it is (1.0.3 wiped it)
    local okS = pcall(function()
        local DocSettings = require("docsettings")
        local sidecar = DocSettings:findSidecarFile(file)
        if sidecar then
            sidecar = absPath(sidecar)
            local data = readAll(sidecar)
            local backup = BACKUP_DIR .. "/" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)) .. ".lua"
            if data and mkdirs(BACKUP_DIR) and writeAll(backup, data) and readAll(backup) == data then
                rec.sidecar, rec.backup = sidecar, backup
            else
                rec.unsafe = true
            end
        else
            rec.no_sidecar = true
        end
    end)
    if not okS then rec.unsafe = true end
    if rec.unsafe then
        logger.warn(TAG, "couldn't copy this book's settings; Put Back will leave it as it is:", file)
        note(_("Test Mode couldn't copy this book: it won't be put back"))
    end
    pcall(function()
        rec.history = require("readhistory"):getIndexByFile(file) ~= nil
    end)
    books[file] = rec
    saveBooks()
end

local function bookOpen()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    return type(ReaderUI) == "table" and ReaderUI.instance ~= nil
end

---------------------------------------------------------------------------
-- What changed: one row per kind of thing (empty ones left out)
---------------------------------------------------------------------------

local STATUS = { reading = _("Reading"), complete = _("Finished"), abandoned = _("On hold") }

local function sidecarFacts(t)
    if type(t) ~= "table" then return nil end
    local notes = 0
    if type(t.annotations) == "table" then
        notes = #t.annotations
    elseif type(t.highlight) == "table" then
        for k in pairs(t.highlight) do
            if type(t.highlight[k]) == "table" then notes = notes + #t.highlight[k] end
        end
    end
    local status = type(t.summary) == "table" and t.summary.status or nil
    local pct = tonumber(t.percent_finished)
    local title = type(t.doc_props) == "table" and t.doc_props.title or nil
    return { pct = pct, status = status, notes = notes, title = title }
end

-- now -> as it goes back
local function describeBook(before, now)
    local parts = {}
    local b, n = sidecarFacts(before), sidecarFacts(now)
    if not n then return _("opened"), nil end
    local function pct(f) return f and f.pct and (math.floor(f.pct * 100 + 0.5) .. "%") or _("new") end
    if not b or b.pct ~= n.pct then parts[#parts + 1] = pct(n) .. " → " .. pct(b) end
    local bs, ns = b and b.status, n.status
    if bs ~= ns then
        parts[#parts + 1] = (STATUS[ns] or _("New")) .. " → " .. (STATUS[bs] or _("New"))
    end
    local d = n.notes - (b and b.notes or 0)
    if d > 0 then
        parts[#parts + 1] = d == 1 and _("1 highlight goes") or T(_("%1 highlights go"), d)
    elseif d < 0 then
        parts[#parts + 1] = -d == 1 and _("1 highlight back") or T(_("%1 highlights back"), -d)
    end
    if #parts == 0 then parts[1] = _("opened") end
    return table.concat(parts, " · "), n.title
end

local function changedFile(path)
    local m = readManifest()
    if not m or m.files[path] == nil then return false end
    local was = m.files[path]
    if was == false then return isFile(path) end
    return readAll(path) ~= readAll(was)
end

local function rowBooks(skip)
    local items = {}
    for file, rec in pairs(books) do
        if not skip[file] then
            local before = rec.backup and loadTable(rec.backup) or nil
            local now_at
            pcall(function() now_at = require("docsettings"):findSidecarFile(file) end)
            local text, title = describeBook(before, loadTable(now_at))
            items[#items + 1] = { left = title or bookName(file), right = text }
        end
    end
    if #items == 0 then return nil end
    table.sort(items, function(a, b) return a.left < b.left end)
    return { id = "books", title = _("Books you opened"), sub = _("page, status, highlights, notes, bookmarks"),
        n = #items, items = items }
end

local function rowHistory()
    local path = FILES.history[1]
    if not changedFile(path) then return nil end
    local m = readManifest()
    local before, now = {}, {}
    local bt, nt = loadTable(m.files[path] or nil) or {}, loadTable(path) or {}
    for i = 1, #bt do if type(bt[i]) == "table" and bt[i].file then before[bt[i].file] = true end end
    for i = 1, #nt do if type(nt[i]) == "table" and nt[i].file then now[nt[i].file] = true end end
    local items = {}
    for f in pairs(now) do if not before[f] then items[#items + 1] = { left = bookName(f), right = _("leaves History") } end end
    for f in pairs(before) do if not now[f] then items[#items + 1] = { left = bookName(f), right = _("back in History") } end end
    table.sort(items, function(a, b) return a.left < b.left end)
    if #items == 0 then items[1] = { left = _("Order and times"), right = _("as before") } end
    return { id = "history", title = _("History"), sub = _("the order and times from before"), items = items }
end

local function rowOrbitShelf()
    local m = readManifest()
    if not m or not next(m.dirs) then return nil end
    local items = {}
    local LABEL = { history = _("history"), lookups = _("look-ups"), stats = _("stats") }
    for i = 1, #OS_SUBDIRS do
        local sub = OS_SUBDIRS[i]
        local before = m.dirs[sub] or {}
        local dir = OS_DIR .. "/" .. sub
        local now = {}
        if isDir(dir) then
            for name in lfs.dir(dir) do if name:match("%.lua$") then now[name] = true end end
        end
        local function add(name, what)
            items[#items + 1] = { left = (name:gsub("%.lua$", ""):gsub("[-_]", " ")), right = LABEL[sub] .. " · " .. what }
        end
        for name in pairs(now) do
            if not before[name] then
                add(name, _("goes"))
            elseif readAll(dir .. "/" .. name) ~= readAll(BACKUP_DIR .. "/orbitshelf/" .. sub .. "/" .. name) then
                add(name, _("as before"))
            end
        end
        for name in pairs(before) do if not now[name] then add(name, _("comes back")) end end
    end
    if #items == 0 then return nil end
    table.sort(items, function(a, b) return a.left < b.left end)
    return { id = "orbitshelf", title = _("OrbitShelf's book data"), sub = _("finishes, rereads, look-ups, stats"),
        n = #items, items = items }
end

-- look-ups since `since` in a LuaData list (dictionary, Wikipedia)
local function lookupsSince(path, since)
    local text = isFile(path) and readAll(path) or ""
    local n = 0
    for t in text:gmatch("%[\"time\"%]%s*=%s*(%d+)") do
        if tonumber(t) >= since then n = n + 1 end
    end
    return n
end

local function wordsSince(since)
    local n
    pcall(function()
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = SQ3.open(FILES.lookups[3])
        n = tonumber(conn:rowexec("SELECT count(*) FROM vocabulary WHERE create_time >= " .. math.floor(since)))
        conn:close()
    end)
    return n
end

local function rowLookups()
    local m = readManifest()
    if not m then return nil end
    local list = FILES.lookups
    local any = false
    for i = 1, #list do if changedFile(list[i]) then any = true end end
    if not any then return nil end
    local items, total = {}, 0
    local names = { _("Dictionary"), _("Wikipedia"), _("Vocabulary Builder") }
    for i = 1, #list do
        if changedFile(list[i]) then
            local k = i < 3 and lookupsSince(list[i], m.since) or wordsSince(m.since)
            if k and k > 0 then
                total = total + k
                items[#items + 1] = { left = names[i], right = k == 1 and _("1 goes") or T(_("%1 go"), k) }
            else
                items[#items + 1] = { left = names[i], right = _("as before") }
            end
        end
    end
    return { id = "lookups", title = _("Look-ups and saved words"), sub = _("dictionary, Wikipedia, Vocabulary Builder"),
        n = total > 0 and total or nil, items = items }
end

local function rowState()
    local path = FILES.state[1]
    if not changedFile(path) then return nil end
    local m = readManifest()
    local b = loadTable(m.files[path] or nil) or {}
    local n = loadTable(path) or {}
    local items = {}
    local keys = {}
    for k in pairs(b) do keys[k] = true end
    for k in pairs(n) do keys[k] = true end
    for k in pairs(keys) do
        if not same(b[k], n[k]) then
            local name = tostring(k):gsub("^orbitshelf_", ""):gsub("_", " ")
            if k == "orbitshelf_queue" then name = _("Queue") end
            items[#items + 1] = { left = name, right = _("as before") }
        end
    end
    if #items == 0 then return nil end
    table.sort(items, function(x, y) return x.left < y.left end)
    return { id = "state", title = _("Queue and saved state"), sub = _("OrbitShelf's download queue, statuses waiting"),
        n = #items, items = items }
end

local function rowDownloads()
    local m = readManifest()
    if not m or not m.shelf or not isFile(m.shelf) then return nil end
    local had, n_had = {}, 0
    for line in (readAll(m.shelf) or ""):gmatch("[^\n]+") do had[line] = true n_had = n_had + 1 end
    -- 1.0.4: only from a complete list of the books from before (else nothing is removed)
    if tonumber(m.shelf_n) == nil or n_had ~= tonumber(m.shelf_n) then
        logger.warn(TAG, "the list of books from before isn't complete: no book will be removed")
        return nil
    end
    local now = booksOnDevice()
    local items, bytes = {}, 0
    for i = 1, #now do
        local f = now[i]
        if not had[f] then
            local size = lfs.attributes(f, "size") or 0
            bytes = bytes + size
            items[#items + 1] = { left = bookName(f), right = T(_("%1 MB"), string.format("%.1f", size / 1048576)), file = f }
        end
    end
    if #items == 0 then return nil end
    table.sort(items, function(a, b) return a.left < b.left end)
    return { id = "downloads", title = _("Downloaded during the test"),
        sub = T(_("removed from this device · %1 MB"), string.format("%.0f", bytes / 1048576)),
        n = #items, items = items }
end

local function showValue(v)
    if v == nil then return _("not set") end
    if v == true then return _("on") end
    if v == false then return _("off") end
    if type(v) == "number" then return tostring(v) end
    if type(v) == "string" then return #v > 24 and (v:sub(1, 22) .. "…") or v end
    return nil
end

local function settingItem(src, key, now_v, was_v)
    local a, b = showValue(now_v), showValue(was_v)
    local right = (a and b) and (a .. " → " .. b) or _("as before")
    return { left = src .. " · " .. tostring(key), right = right, src = src, key = key, was = was_v, keep = false }
end

-- big tables in KOReader's settings are caches, not settings
local function small(v) return type(v) ~= "table" or #dumpOf(v) <= 400 end

local function rowSettings()
    local m = readManifest()
    if not m then return nil end
    local items = {}
    local before = m.settings and loadTable(m.settings)
    if before then
        local now = G_reader_settings.data or {}
        local keys = {}
        for k in pairs(before) do keys[k] = true end
        for k in pairs(now) do keys[k] = true end
        for k in pairs(keys) do
            if type(k) == "string" and not SKIP[k] and small(before[k]) and small(now[k]) and not same(before[k], now[k]) then
                items[#items + 1] = settingItem("KOReader", k, now[k], before[k])
            end
        end
    end
    local path = FILES.os_settings[1]
    local was = m.files[path]
    if was and changedFile(path) then
        local b, n = loadTable(was) or {}, loadTable(path) or {}
        local keys = {}
        for k in pairs(b) do keys[k] = true end
        for k in pairs(n) do keys[k] = true end
        for k in pairs(keys) do
            if not same(b[k], n[k]) then items[#items + 1] = settingItem("OrbitShelf", k, n[k], b[k]) end
        end
    end
    if #items == 0 then return nil end
    table.sort(items, function(x, y) return x.left < y.left end)
    return { id = "settings", title = _("Settings you changed"), sub = _("KOReader's and OrbitShelf's, as before the test"),
        n = #items, items = items, each = true }
end

local DEFAULT_TICK = { books = true, history = true, orbitshelf = true, lookups = true, state = true,
    downloads = true, settings = false }

local function survey()
    local rows = {}
    local dl = rowDownloads()
    local skip = {}
    if dl then for i = 1, #dl.items do skip[dl.items[i].file] = true end end
    local list = { rowBooks(skip), rowHistory(), rowOrbitShelf(), rowLookups(), rowState(), dl, rowSettings() }
    for i = 1, 7 do if list[i] then rows[#rows + 1] = list[i] end end
    return rows
end

local function ticksFor(rows, auto)
    local saved = G_reader_settings:readSetting("test_mode_ticks") or {}
    local ticks = {}
    for i = 1, #rows do
        local id = rows[i].id
        if saved[id] ~= nil then ticks[id] = saved[id] else ticks[id] = DEFAULT_TICK[id] end
        if auto and id == "settings" then ticks[id] = false end
    end
    return ticks
end

---------------------------------------------------------------------------
-- Putting it back
---------------------------------------------------------------------------

local function restoreFile(path)
    local m = readManifest()
    local was = m and m.files[path]
    if was == nil then return true end
    if was == false then
        os.remove(path)
        return true
    end
    local data = readAll(was)
    return data ~= nil and writeAll(path, data)
end

local function deleteBook(file)
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    if type(FileManager) == "table" and type(FileManager.deleteFile) == "function" then
        if FileManager.deleteFile(FileManager.instance or FileManager, file, true) then return true end
    end
    if not os.remove(file) then return false end
    pcall(function() require("docsettings").updateLocation(file) end)
    pcall(function() require("readhistory"):fileDeleted(file) end)
    pcall(function() require("readcollection"):removeItem(file) end)
    return true
end

local function putBackBooks(skip)
    local DocSettings = require("docsettings")
    local n, failed = 0, {}
    for file, rec in pairs(books) do
        if not skip[file] then
            local ok, err = pcall(function()
                if rec.sidecar and rec.backup then
                    local data = readAll(rec.backup)
                    if not data then error("no copy of " .. rec.sidecar .. ": left as it is") end
                    if not writeAll(rec.sidecar, data) then error("couldn't restore " .. rec.sidecar) end
                    -- a sidecar written somewhere else meanwhile (another location) goes
                    local now_at = DocSettings:findSidecarFile(file)
                    if now_at and absPath(now_at) ~= rec.sidecar then os.remove(now_at) end
                elseif rec.no_sidecar then
                    -- 1.0.4: only a book that had no settings before goes back to none
                    DocSettings:open(file):purge(nil, { doc_settings = true })
                else
                    error("no copy from before: left as it is")
                end
            end)
            if ok then n = n + 1 else failed[#failed + 1] = bookName(file) .. ": " .. tostring(err) end
        end
    end
    return n, failed
end

-- 1.0.4: before Put Back changes anything, what's there now is copied to
-- test-mode/safety/<time>/ (checked); the last 3 kept. nil, why when a copy fails.
local SAFETY_KEEP = 3
local function safetyCopy()
    local root = BACKUP_DIR .. "/safety"
    local dir = root .. "/" .. os.date("%Y%m%d-%H%M%S")
    if not mkdirs(dir) then return nil, T(_("couldn't make the folder %1"), dir) end
    local n = 0
    local function one(src, name)
        if not isFile(src) then return true end
        n = n + 1
        if copyFile(src, dir .. "/" .. n .. "-" .. name) then return true end
        return false
    end
    local list = {}
    for i = 1, #FILE_KEYS do
        local keys = FILES[FILE_KEYS[i]]
        for j = 1, #keys do list[#list + 1] = keys[j] end
    end
    for i = 1, #list do
        if not one(list[i], baseName(list[i])) then return nil, T(_("couldn't copy %1"), list[i]) end
    end
    for i = 1, #OS_SUBDIRS do
        local sub = OS_SUBDIRS[i]
        local d = OS_DIR .. "/" .. sub
        if isDir(d) then
            for name in lfs.dir(d) do
                if (name:match("%.lua$") or name:match("%.lua%.old$")) and not one(d .. "/" .. name, sub .. "-" .. name) then
                    return nil, T(_("couldn't copy %1"), d .. "/" .. name)
                end
            end
        end
    end
    for file in pairs(books) do
        local at
        pcall(function() at = require("docsettings"):findSidecarFile(file) end)
        if at and not one(absPath(at), "book-" .. bookName(file) .. ".lua") then
            return nil, T(_("couldn't copy %1"), at)
        end
    end
    local grs = absPath(G_reader_settings.file)
    if type(grs) == "string" and not one(grs, "settings.reader.lua") then
        return nil, _("couldn't copy KOReader's settings")
    end
    -- the oldest go, the last SAFETY_KEEP stay
    local all = {}
    for name in lfs.dir(root) do
        if name ~= "." and name ~= ".." and isDir(root .. "/" .. name) then all[#all + 1] = name end
    end
    table.sort(all)
    for i = 1, #all - SAFETY_KEEP do removeTree(root .. "/" .. all[i]) end
    logger.info(TAG, "safety copy before Put Back:", n, "files in", dir)
    return dir
end

-- rows (from survey) and ticks: puts back what's ticked; returns the done lines
local function putBack(rows, ticks)
    local byId = {}
    for i = 1, #rows do byId[rows[i].id] = rows[i] end
    local by_line, log = {}, {}
    local function done(id, right, kept)
        by_line[id] = { left = byId[id].title, right = right, kept = kept }
    end
    -- 1.0.4: only from a complete, checked copy, and only after a safety copy of how things
    -- are now; otherwise nothing is changed
    local m = readManifest(true)
    local safe, why = safetyCopy()
    if not safe then
        logger.warn(TAG, "Put Back didn't run, nothing was changed:", why)
        for i = 1, #rows do by_line[rows[i].id] = { left = rows[i].title, right = _("not changed"), kept = true } end
        local lines = {}
        for i = 1, #rows do lines[#lines + 1] = by_line[rows[i].id] end
        lines[#lines + 1] = { left = _("Put Back didn't run"), right = why, kept = true }
        return lines, false
    end
    m = m or { files = {}, dirs = {} }
    local deleting = {}
    if byId.downloads and ticks.downloads then
        for i = 1, #byId.downloads.items do deleting[byId.downloads.items[i].file] = true end
    end
    -- 1. books' sidecars
    if byId.books then
        if ticks.books then
            local n, failed = putBackBooks(deleting)
            done("books", #failed == 0 and (n == 1 and _("1 book as before") or T(_("%1 books as before"), n))
                or T(_("%1 as before, %2 couldn't"), n, #failed), #failed > 0)
            log[#log + 1] = "books " .. n .. (#failed > 0 and (" (failed: " .. table.concat(failed, "; ") .. ")") or "")
        else
            done("books", _("kept"), true)
        end
    end
    -- 2. History
    if byId.history then
        if ticks.history and restoreFile(FILES.history[1]) then
            pcall(function() require("readhistory"):reload(true) end)
            done("history", _("as before"))
            log[#log + 1] = "history"
        else
            done("history", _("kept"), true)
        end
    elseif ticks.books then
        -- History not changed as a whole: books that weren't in it leave it again
        for file, rec in pairs(books) do
            if rec.history == false and not deleting[file] then
                pcall(function() require("readhistory"):removeItemByPath(file) end)
            end
        end
    end
    -- 3. OrbitShelf: book data, state, settings (then it reads them again)
    local reload = false
    if byId.orbitshelf then
        if ticks.orbitshelf then
            for i = 1, #OS_SUBDIRS do
                local sub = OS_SUBDIRS[i]
                local dir = OS_DIR .. "/" .. sub
                local before = m.dirs[sub] or {}
                if isDir(dir) then
                    for name in lfs.dir(dir) do
                        if name:match("%.lua$") and not before[name] then os.remove(dir .. "/" .. name) end
                        if name:match("%.lua%.old$") then os.remove(dir .. "/" .. name) end
                    end
                end
                for name in pairs(before) do
                    if not isDir(dir) then mkdirs(dir) end
                    copyFile(BACKUP_DIR .. "/orbitshelf/" .. sub .. "/" .. name, dir .. "/" .. name)
                end
            end
            reload = true
            done("orbitshelf", byId.orbitshelf.n == 1 and _("1 file as before") or T(_("%1 files as before"), byId.orbitshelf.n))
            log[#log + 1] = "orbitshelf data " .. byId.orbitshelf.n
        else
            done("orbitshelf", _("kept"), true)
        end
    end
    if byId.state then
        if ticks.state and restoreFile(FILES.state[1]) then
            reload = true
            done("state", _("as before"))
            log[#log + 1] = "state"
        else
            done("state", _("kept"), true)
        end
    end
    -- 4. look-ups and saved words
    if byId.lookups then
        if ticks.lookups then
            for i = 1, #FILES.lookups do
                if changedFile(FILES.lookups[i]) then restoreFile(FILES.lookups[i]) end
            end
            done("lookups", byId.lookups.n and T(_("%1 removed"), byId.lookups.n) or _("as before"))
            log[#log + 1] = "lookups " .. (byId.lookups.n or 0)
        else
            done("lookups", _("kept"), true)
        end
    end
    -- 5. settings: the ones still ticked in the list
    local restart = false
    if byId.settings then
        local n, os_items = 0, {}
        if ticks.settings then
            for i = 1, #byId.settings.items do
                local it = byId.settings.items[i]
                if not it.keep then
                    n = n + 1
                    if it.src == "KOReader" then
                        if it.was == nil then G_reader_settings:delSetting(it.key) else G_reader_settings:saveSetting(it.key, it.was) end
                    else
                        os_items[#os_items + 1] = it
                    end
                end
            end
        end
        if #os_items > 0 then
            pcall(function()
                local f = require("luasettings"):open(FILES.os_settings[1])
                for i = 1, #os_items do
                    local it = os_items[i]
                    if it.was == nil then f:delSetting(it.key) else f:saveSetting(it.key, it.was) end
                end
                f:flush()
            end)
            reload = true
        end
        if n > 0 then
            restart = true
            local kept = #byId.settings.items - n
            done("settings", kept > 0 and T(_("%1 as before, %2 kept"), n, kept) or T(_("%1 as before"), n))
            log[#log + 1] = "settings " .. n
        else
            done("settings", T(_("kept (%1)"), #byId.settings.items), true)
        end
    end
    if reload then
        local O = package.loaded.orbitshelf_core
        if type(O) == "table" and type(O.reloadData) == "function" then
            pcall(O.reloadData)
        else
            restart = true
        end
    end
    if byId.lookups and ticks.lookups then restart = true end
    -- 6. last: books downloaded during the test
    if byId.downloads then
        if ticks.downloads then
            local n, bytes = 0, 0
            for file in pairs(deleting) do
                local size = lfs.attributes(file, "size") or 0
                if deleteBook(file) then
                    n = n + 1
                    bytes = bytes + size
                end
            end
            done("downloads", T(_("%1 removed · %2 MB freed"), n, string.format("%.0f", bytes / 1048576)))
            log[#log + 1] = "downloads " .. n
        else
            done("downloads", _("kept"), true)
        end
    end
    -- the copies stay until the next test
    books = {}
    saveBooks()
    m.done = true
    writeManifest(m)
    pcall(function() G_reader_settings:flush() end)
    pcall(function()
        local FileManager = require("apps/filemanager/filemanager")
        if FileManager.instance then FileManager.instance:onRefresh() end
    end)
    logger.info(TAG, "put back: " .. (#log > 0 and table.concat(log, ", ") or "nothing"))
    -- in the picker's order
    local lines = {}
    for i = 1, #rows do
        if by_line[rows[i].id] then lines[#lines + 1] = by_line[rows[i].id] end
    end
    return lines, restart
end

local function keepAll()
    books = {}
    saveBooks()
    local m = readManifest()
    if m then
        m.done = true
        writeManifest(m)
    end
    logger.info(TAG, "kept everything")
end

---------------------------------------------------------------------------
-- The sheet: OrbitShelf's look (a rounded sheet from the bottom, boxed sections,
-- pill buttons), drawn here so it works with or without OrbitShelf
---------------------------------------------------------------------------

local Sheet = {}
do
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Screen = Device.screen
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local function W(name) return require("ui/widget/" .. name) end
    local function K(name) return require("ui/widget/container/" .. name) end
    local INK, PAPER = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
    local RULE = Blitbuffer.COLOR_LIGHT_GRAY
    local SOFT = Blitbuffer.Color8 and Blitbuffer.Color8(0xEE) or Blitbuffer.COLOR_WHITE
    local DIM = Blitbuffer.COLOR_DARK_GRAY
    local function px(v) return Screen:scaleBySize(v) end
    local function hue(r, g, b)
        local ok, colour = pcall(function() return Screen:isColorEnabled() end)
        if ok and colour and Blitbuffer.ColorRGB32 then return Blitbuffer.ColorRGB32(r, g, b, 0xFF) end
        return INK
    end
    local HUES = { blue = { 59, 130, 246 }, green = { 61, 186, 111 }, gold = { 240, 164, 41 },
        red = { 226, 85, 85 }, purple = { 163, 97, 242 } }

    local function text(s, size, bold, color, max_w)
        return W("textwidget"):new{ text = s, face = Font:getFace("cfont", size), bold = bold, fgcolor = color or INK, max_width = max_w }
    end
    local function para(s, size, w, color)
        return W("textboxwidget"):new{ text = s, face = Font:getFace("cfont", size), width = w, fgcolor = color or INK }
    end
    local function vspan(h) return W("verticalspan"):new{ width = h } end
    local function hspan(w) return W("horizontalspan"):new{ width = w } end
    local function rule(w, h, color)
        return W("linewidget"):new{ dimen = Geom:new{ w = w, h = h or px(1) }, background = color or RULE }
    end

    -- a tap on whatever it holds
    local Tap = K("inputcontainer"):extend{ callback = nil }
    function Tap:init()
        self.ges_events = { TapIt = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
    end
    function Tap:onTapIt()
        if self.callback then self.callback() end
        return true
    end
    local function tap(widget, cb) return Tap:new{ callback = cb, widget } end

    local function pill(p)
        local t = text(p.text, 19, true, p.fill and PAPER or INK)
        return tap(K("framecontainer"):new{
            radius = px(22), bordersize = px(3), color = INK, background = p.fill and INK or PAPER,
            padding = 0, padding_left = px(24), padding_right = px(24), padding_top = px(9), padding_bottom = px(9), t,
        }, p.callback)
    end

    local function tickBox(ticked)
        local inner = ticked and text("✓", 20, true, PAPER) or hspan(0)
        return K("framecontainer"):new{
            width = px(32), height = px(32), radius = px(8), bordersize = px(3), color = INK,
            background = ticked and INK or PAPER, padding = 0,
            K("centercontainer"):new{ dimen = Geom:new{ w = px(26), h = px(26) }, inner },
        }
    end

    -- { tick, title, sub, count, on_tick, on_count }
    local function tickRow(r, w)
        local box = tickBox(r.tick)
        local count = r.count and tap(K("framecontainer"):new{ bordersize = 0, padding = px(6),
            text(r.count .. " ›", 17, false, INK) }, r.on_count) or nil
        local cw = count and count:getSize().w or 0
        local tw = w - px(32) - px(14) - cw - px(6)
        local words = W("verticalgroup"):new{ align = "left",
            text(r.title, 18, true, INK, tw),
            r.sub and para(r.sub, 14, tw, DIM) or vspan(0) }
        local row = W("horizontalgroup"):new{ align = "top", box, hspan(px(14)), words }
        local h = math.max(row:getSize().h, cw > 0 and count:getSize().h or 0)
        local over = W("overlapgroup"):new{ dimen = Geom:new{ w = w, h = h },
            tap(row, r.on_tick) }
        if count then
            count.overlap_align = "right"
            over[#over + 1] = count
        end
        return K("framecontainer"):new{ bordersize = 0, padding = 0, padding_top = px(10), padding_bottom = px(10), over }
    end

    -- { left, right, strong, on_tap }
    local function lineRow(r, w)
        local right = text(r.right or "", 15, r.strong, INK, math.floor(w * 0.55))
        local left = text(r.left or "", 15, false, INK, w - right:getSize().w - px(16))
        local h = math.max(left:getSize().h, right:getSize().h)
        right.overlap_align = "right"
        local over = W("overlapgroup"):new{ dimen = Geom:new{ w = w, h = h }, left, right }
        local row = K("framecontainer"):new{ bordersize = 0, padding = 0, padding_top = px(6), padding_bottom = px(6), over }
        return r.on_tap and tap(row, r.on_tap) or row
    end

    local function section(sec, w)
        local iw = w - 2 * (px(2) + px(14))
        local c = HUES[sec.colour or "blue"] or HUES.blue
        -- 1.0.4 (TK): the dot sized by what's in it (an empty span made it 0 wide, so it
        -- sat under the heading's first letter)
        local dot = K("framecontainer"):new{ radius = px(7), bordersize = 0, padding = 0, margin = 0,
            background = hue(c[1], c[2], c[3]), W("widget"):new{ dimen = Geom:new{ w = px(14), h = px(14) } } }
        local g = W("verticalgroup"):new{ align = "left",
            W("horizontalgroup"):new{ align = "center", dot, hspan(px(10)), text(sec.head, 15, true, INK, iw - px(24)) },
            vspan(px(6)) }
        for i = 1, #(sec.rows or {}) do
            local r = sec.rows[i]
            if i > 1 and r.kind == "tick" then g[#g + 1] = rule(iw) end
            if r.kind == "tick" then
                g[#g + 1] = tickRow(r, iw)
            elseif r.kind == "line" then
                g[#g + 1] = lineRow(r, iw)
            else
                g[#g + 1] = para(r.text or "", 15, iw)
            end
        end
        return K("framecontainer"):new{ width = w, radius = px(16), bordersize = px(2), color = RULE, background = PAPER,
            padding = px(14), g }
    end

    local SheetW = K("inputcontainer"):extend{ spec = nil }
    function SheetW:init()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
        self.ges_events = { Outside = { GestureRange:new{ ges = "tap", range = self.dimen } } }
        if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
        self:build()
    end
    function SheetW:build()
        local spec = self.spec
        local sw, sh = self.dimen.w, self.dimen.h
        local pad = px(20)
        local w = sw - 2 * (pad + px(3))
        local close = tap(text("✕", 26, true, INK), function() self:onClose() end)
        close.overlap_align = "right"
        local title = text(spec.title, 26, true, INK, w - px(50))
        local g = W("verticalgroup"):new{ align = "left",
            W("overlapgroup"):new{ dimen = Geom:new{ w = w, h = title:getSize().h }, title, close } }
        if spec.sub then g[#g + 1] = para(spec.sub, 17, w, DIM) end
        g[#g + 1] = vspan(px(10))
        g[#g + 1] = rule(w, px(2))
        g[#g + 1] = vspan(px(14))
        for i = 1, #(spec.sections or {}) do
            g[#g + 1] = section(spec.sections[i], w)
            g[#g + 1] = vspan(px(12))
        end
        if spec.note then
            g[#g + 1] = K("framecontainer"):new{ width = w, radius = px(14), bordersize = 0, background = SOFT, padding = px(12),
                para(spec.note, 15, w - px(24)) }
            g[#g + 1] = vspan(px(14))
        end
        if spec.pills and #spec.pills > 0 then
            local row = W("horizontalgroup"):new{ align = "center" }
            for i = 1, #spec.pills do
                if i > 1 then row[#row + 1] = hspan(px(14)) end
                row[#row + 1] = pill(spec.pills[i])
            end
            g[#g + 1] = row
        end
        self.frame = K("framecontainer"):new{ width = sw, radius = px(24), bordersize = px(3), color = INK, background = PAPER,
            padding = pad, padding_bottom = pad + px(10), g }
        local fh = math.min(self.frame:getSize().h, sh)
        self.box = Geom:new{ x = 0, y = sh - fh, w = sw, h = fh }
        self[1] = K("bottomcontainer"):new{ dimen = Geom:new{ w = sw, h = sh }, self.frame }
    end
    function SheetW:rebuild(spec)
        self.spec = spec
        self:build()
        UIManager:setDirty("all", "ui")
    end
    function SheetW:onOutside(_arg, ges)
        if ges and ges.pos and not ges.pos:intersectWith(self.box) then self:onClose() end
        return true
    end
    function SheetW:onClose()
        UIManager:close(self, "ui")
        if self.spec.on_close then self.spec.on_close() end
        return true
    end

    -- spec: { title, sub, sections = { { head, colour, rows = {...} } }, note, pills = { { text, fill, callback } }, on_close }
    function Sheet.show(spec)
        local w = SheetW:new{ spec = spec }
        UIManager:show(w, "ui")
        return w
    end

    Sheet.PER = 10 -- list lines per page
end

---------------------------------------------------------------------------
-- The picker
---------------------------------------------------------------------------

local showPicker

-- 1.0.3: who's waiting for the picker's answer (the Debugging Menu switching the patch
-- off): called once with true (Put Back or Keep Everything, or nothing to put back) or
-- false (closed with ✕, or a book is open)
local after_pick
local function finishPick(ok)
    local fn = after_pick
    after_pick = nil
    if fn then UIManager:nextTick(function() pcall(fn, ok and true or false) end) end
end

local function showDone(lines, restart, head)
    local rows = {}
    for i = 1, #lines do
        rows[#rows + 1] = { kind = "line", left = lines[i].left, right = lines[i].right, strong = lines[i].kept }
    end
    local w
    local pills = {}
    -- the Debugging Menu asks for its own restart after this
    if after_pick then restart = false end
    if restart then
        pills[#pills + 1] = { text = _("Later"), callback = function() UIManager:close(w, "ui") end }
        pills[#pills + 1] = { text = _("Restart Now"), fill = true, callback = function()
            UIManager:close(w, "ui")
            UIManager:nextTick(function() UIManager:restartKOReader() end)
        end }
    else
        pills[#pills + 1] = { text = _("Close"), fill = true, callback = function() UIManager:close(w, "ui") end }
    end
    w = Sheet.show{
        title = _("Test Mode Off"), sub = head or _("Done"),
        sections = { { head = _("TEST MODE IS OFF"), colour = "green", rows = rows } },
        note = (restart and _("A restart finishes it: look-ups and settings are read again.") .. " " or "")
            .. _("Everything syncs and counts again from now. The list is in crash.log too."),
        pills = pills,
    }
    finishPick(true)
end

-- one row's list, in pages; settings can be kept one by one
local function showDetails(row, back)
    local w
    local page = 1
    local function spec()
        local pages = math.max(1, math.ceil(#row.items / Sheet.PER))
        local rows = {}
        for i = (page - 1) * Sheet.PER + 1, math.min(#row.items, page * Sheet.PER) do
            local it = row.items[i]
            if row.each then
                rows[#rows + 1] = { kind = "tick", tick = not it.keep, title = it.left,
                    sub = it.keep and _("kept as it is now") or it.right,
                    on_tick = function()
                        it.keep = not it.keep
                        w:rebuild(spec())
                    end }
            else
                rows[#rows + 1] = { kind = "line", left = it.left, right = it.right }
            end
        end
        local pills = { { text = _("‹ Back"), callback = function()
            UIManager:close(w, "ui")
            back()
        end } }
        if page > 1 then pills[#pills + 1] = { text = _("‹ Page"), callback = function()
            page = page - 1
            w:rebuild(spec())
        end } end
        if page < pages then pills[#pills + 1] = { text = _("More ›"), fill = true, callback = function()
            page = page + 1
            w:rebuild(spec())
        end } end
        return {
            title = _("Test Mode Off"), sub = _("What this row puts back") .. (pages > 1 and (" · " .. page .. " / " .. pages) or ""),
            sections = { { head = row.title:upper() .. (row.n and (" · " .. row.n) or ""), colour = row.id == "downloads" and "red"
                or row.id == "settings" and "purple" or "blue", rows = rows } },
            note = row.id == "downloads" and _("Books you already had aren't touched. Removed books stay in BookOrbit.")
                or row.each and _("Ticked: goes back. Tap one to keep it as it is now.") or nil,
            pills = pills,
            on_close = back,
        }
    end
    w = Sheet.show(spec())
end

local function confirmKeep(back)
    local w
    w = Sheet.show{
        title = _("Keep Everything?"),
        sections = { { head = _("FROM NOW ON"), colour = "gold", rows = { { kind = "text",
            text = _("Your test reads sync to BookOrbit, ShelfSync and Progress sync, and count in Statistics and ReadMastery. Books downloaded during the test stay.") } } } },
        pills = {
            { text = _("‹ Back"), callback = function() UIManager:close(w, "ui") back() end },
            { text = _("Keep Everything"), fill = true, callback = function()
                UIManager:close(w, "ui")
                keepAll()
                note(_("Test Mode: kept everything"))
                finishPick(true)
            end },
        },
        on_close = back, -- ✕: back to the picker
    }
end

showPicker = function(opts)
    opts = opts or {}
    if bookOpen() then
        G_reader_settings:saveSetting("test_mode_ask", true)
        note(_("Close the book to put things back"))
        finishPick(false)
        return
    end
    G_reader_settings:delSetting("test_mode_ask")
    local rows = survey()
    if #rows == 0 then
        keepAll()
        if not opts.quiet then note(_("Test Mode off: nothing to put back")) end
        finishPick(true)
        return
    end
    local ticks = ticksFor(rows, opts.auto)
    local m = readManifest()
    local since = (m and m.since) or tonumber(G_reader_settings:readSetting("test_mode_since"))
    if opts.auto then
        local lines, restart = putBack(rows, ticks)
        showDone(lines, restart, _("Turned itself off after 24 hours"))
        return
    end
    local w
    local function spec()
        local list = {}
        for i = 1, #rows do
            local r = rows[i]
            list[#list + 1] = { kind = "tick", tick = ticks[r.id], title = r.title, sub = r.sub,
                count = r.n or (r.items and #r.items > 0 and "" or nil),
                on_tick = function()
                    ticks[r.id] = not ticks[r.id]
                    w:rebuild(spec())
                end,
                on_count = function()
                    UIManager:close(w, "ui")
                    showDetails(r, function() w = Sheet.show(spec()) end)
                end }
        end
        return {
            title = _("Test Mode Off"), sub = since and T(_("Put things back to %1?"), clock(since)) or _("Put things back?"),
            sections = { { head = since and T(_("PUT BACK HOW IT WAS · ON SINCE %1"), clock(since)) or _("PUT BACK HOW IT WAS"),
                colour = "blue", rows = list } },
            note = _("Tap a count to see what's in it. Settings start unticked: changing one is usually on purpose. Keep Everything leaves it all as it is now, and it syncs normally from here."),
            pills = {
                { text = _("Keep Everything"), callback = function()
                    UIManager:close(w, "ui")
                    confirmKeep(function() w = Sheet.show(spec()) end)
                end },
                { text = _("Put Back"), fill = true, callback = function()
                    UIManager:close(w, "ui")
                    G_reader_settings:saveSetting("test_mode_ticks", ticks)
                    local lines, restart = putBack(rows, ticks)
                    showDone(lines, restart)
                end },
            },
            on_close = function()
                note(_("Put Back… is in the Test Mode menu"))
                finishPick(false)
            end,
        }
    end
    w = Sheet.show(spec())
end

---------------------------------------------------------------------------
-- On / off
---------------------------------------------------------------------------

local function setOn(value)
    if value then
        local msg = require("ui/widget/infomessage"):new{ text = _("Test Mode: saving how things are now…") }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local okP, okS, info = pcall(snapshotAll)
        UIManager:close(msg)
        -- 1.0.4: no complete, checked copy: Test Mode doesn't turn on (1.0.3 turned on anyway)
        if not (okP and okS) then
            local why = okP and tostring(info) or tostring(okS)
            logger.warn(TAG, "didn't turn on, the copy failed:", why)
            UIManager:show(require("ui/widget/infomessage"):new{
                text = T(_("Test Mode didn't turn on.\n\nIt couldn't save a copy of how things are now (%1), so it couldn't put them back after. Nothing was changed."), why) })
            on = false
            return false
        end
        on = true
        G_reader_settings:saveSetting("test_mode", true)
        G_reader_settings:saveSetting("test_mode_since", os.time())
        -- the book open now becomes a test book too
        local f = openFile(nil)
        if f then snapshot(f) end
        note(_("Test Mode on: nothing syncs or counts"))
    else
        on = false
        G_reader_settings:delSetting("test_mode")
        G_reader_settings:delSetting("test_mode_since")
        if bookOpen() then
            G_reader_settings:saveSetting("test_mode_ask", true)
            note(_("Test Mode off · close the book to put things back"))
        else
            showPicker()
        end
    end
end

-- turning it on: what's held back, what's copied (m44a)
local function showTurnOn()
    local w
    local function line(left, right) return { kind = "line", left = left, right = right } end
    w = Sheet.show{
        title = _("Test Mode"), sub = _("Nothing you do while it's on syncs or counts"),
        sections = {
            { head = _("WHILE IT'S ON"), colour = "gold", rows = { { kind = "text",
                text = _("Open books, turn pages, finish them, look things up: none of it syncs or counts. BookOrbit, ShelfSync, Progress sync, Statistics, ReadMastery and the critter wait.") } } },
            { head = _("COPIED BEFORE IT TURNS ON (CHECKED)"), colour = "green", rows = {
                line(_("History (order and times)"), _("copied first")),
                line(_("Look-ups and saved words"), _("copied first")),
                line(_("OrbitShelf's book data, queue and state"), _("copied first")),
                line(_("Settings (KOReader + OrbitShelf)"), _("copied first")),
                line(_("Each book's page, status, highlights"), _("when you open it")),
                line(_("Books you download"), _("remembered")),
            } },
            { head = _("SO YOU DON'T FORGET"), colour = "purple", rows = { { kind = "text",
                text = _("A note at start-up and when a book opens. Turns itself off after 24 hours and puts back what's ticked (never settings).") } } },
        },
        pills = {
            { text = _("Cancel"), callback = function() UIManager:close(w, "ui") end },
            { text = _("Turn On"), fill = true, callback = function()
                UIManager:close(w, "ui")
                UIManager:nextTick(function() setOn(true) end)
            end },
        },
    }
end

-- 1.0.3: for the Debugging Menu: Test Mode off and the picker answered before the patch is
-- switched off (switched off first, the picker was lost in the restart and the copies with
-- it). on_done(true): Put Back / Keep Everything / nothing to put back; false: ✕ (the patch
-- should stay on)
local function offThen(on_done)
    after_pick = on_done
    if on then
        on = false
        G_reader_settings:delSetting("test_mode")
        G_reader_settings:delSetting("test_mode_since")
        showPicker()
    elseif pending() then
        showPicker()
    else
        finishPick(true)
    end
end
package.loaded.test_mode_off = offThen

local function toggle()
    if on then setOn(false) else showTurnOn() end
end

-- start-up: turned itself off after 24 h; otherwise say it's still on
local auto_due = false
do
    local since = G_reader_settings:readSetting("test_mode_since")
    if on and type(since) == "number" and os.time() - since > MAX_AGE then
        on = false
        G_reader_settings:delSetting("test_mode")
        G_reader_settings:delSetting("test_mode_since")
        logger.info(TAG, "turned off after 24 h")
        auto_due = true
    elseif on then
        UIManager:nextTick(function() note(_("Test Mode is on: nothing syncs or counts")) end)
    end
end

-- 1.0.5 (TK, m80): the Debugging Menu's one Test Mode switch: with this patch not
-- loaded yet it moves it in, saves test_mode_start and restarts. Here, once KOReader is up,
-- Test Mode turns itself on: the same copy and checks as turning it on by hand (a failed
-- copy leaves it off and says why). The flag goes first, so it never starts twice.
if G_reader_settings:isTrue("test_mode_start") then
    G_reader_settings:delSetting("test_mode_start")
    if not on then
        UIManager:scheduleIn(1, function()
            local okS, err = pcall(setOn, true)
            if not okS then logger.warn(TAG, "couldn't start after the restart:", err) end
        end)
    end
end

-- back in the file browser: the put-back that was waiting (turned off in a book, or after 24 h)
local function askIfDue()
    if bookOpen() or on then return end
    if auto_due then
        auto_due = false
        if pending() then showPicker({ auto = true }) else note(_("Test Mode turned itself off after 24 hours")) end
    elseif G_reader_settings:isTrue("test_mode_ask") then
        if pending() then showPicker() else G_reader_settings:delSetting("test_mode_ask") end
    end
end

do
    local FileManager = require("apps/filemanager/filemanager")
    local orig_init = FileManager.init
    FileManager.init = function(self, ...)
        local ret = orig_init(self, ...)
        UIManager:nextTick(function() pcall(askIfDue) end)
        return ret
    end
    -- already showing (the patch loaded late): ask now
    if FileManager.instance then
        UIManager:nextTick(function() pcall(askIfDue) end)
    elseif auto_due then
        UIManager:nextTick(function()
            if bookOpen() then note(_("Test Mode turned itself off after 24 hours · close the book to put things back")) end
        end)
    end
end

-- every book opened while it's on: remember how it was; a note in the corner
do
    local ReaderUI = require("apps/reader/readerui")
    local orig_init = ReaderUI.init
    ReaderUI.init = function(self, ...)
        local file = type(self.document) == "table" and self.document.file
        if on and file then pcall(snapshot, file) end
        local ret = orig_init(self, ...)
        if file and (on or books[file]) then
            UIManager:nextTick(function() note(_("Test Mode: nothing syncs or counts")) end)
        end
        return ret
    end
end

---------------------------------------------------------------------------
-- Gesture and menu
---------------------------------------------------------------------------

pcall(function()
    local Dispatcher = require("dispatcher")
    Dispatcher:registerAction("test_mode_toggle", {
        category = "none", event = "ToggleTestMode", title = _("Toggle Test Mode"), general = true,
    })
end)
do
    local paths = { "apps/filemanager/filemanager", "apps/reader/readerui" }
    for i = 1, #paths do
        local ok, M = pcall(require, paths[i])
        if ok and type(M) == "table" then
            M.onToggleTestMode = function()
                toggle()
                return true
            end
        end
    end
end

local function heldText()
    local parts = {}
    for label, n in pairs(held) do parts[#parts + 1] = label .. " " .. n end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or _("nothing yet")
end

local function item()
    return {
        text = _("Test Mode"),
        sub_item_table_func = function()
            return {
                {
                    text = _("Test Mode"),
                    help_text = _("While on: ShelfSync, BookOrbit and Progress sync send nothing, and Statistics, ReadMastery and the SimpleUI critter don't count anything, for every book you open. Everything on the device still works so you can test it. Turning it off offers to put it all back. Turns itself off after 24 hours."),
                    checked_func = function() return on end,
                    callback = function(touchmenu_instance)
                        if touchmenu_instance and touchmenu_instance.closeMenu then touchmenu_instance:closeMenu() end
                        toggle()
                    end,
                },
                {
                    text_func = function()
                        local n = bookCount()
                        return n == 0 and _("Put Back…") or T(_("Put Back… (%1 books)"), n)
                    end,
                    enabled_func = function() return not on and pending() and not bookOpen() end,
                    help_text = _("Puts back how things were before the test: the books you opened, History, look-ups and saved words, OrbitShelf's book data and queue, and (if you tick it) settings; books downloaded during the test are removed. Each kind of thing has its own tick."),
                    callback = function(touchmenu_instance)
                        if touchmenu_instance and touchmenu_instance.closeMenu then touchmenu_instance:closeMenu() end
                        showPicker()
                    end,
                },
                {
                    text_func = function() return T(_("Held back this session: %1"), heldText()) end,
                    enabled_func = function() return false end,
                },
                {
                    text = T(_("Version %1"), VERSION),
                    enabled_func = function() return false end,
                    separator = true,
                },
            }
        end,
    }
end

-- for tests
package.loaded.test_mode_api = { survey = survey, snapshotAll = snapshotAll, putBack = putBack, snapshot = snapshot,
    pending = pending, ticksFor = ticksFor, describeBook = describeBook, keepAll = keepAll,
    setOn = function(v) on = v end, turnOn = function() return setOn(true) end }

-- With the Debugging Menu patch (1.4.4+), the menu lives there, at the top; it
-- loads before this one (2-debugging-menu.lua). Otherwise: Add-ons entry
-- (2-tweaks-menu.lua), or the Tools menu.
package.loaded.test_mode_menu = item
local TM = package.loaded.tweaks_mods or {}
package.loaded.tweaks_mods = TM
TM.entries = TM.entries or {}
local in_debugging = type(TM.entries.debugging_menu) == "table"
    and TM.entries.debugging_menu.test_mode_home == true
if not in_debugging then
    TM.entries[ID] = { text = _("Test Mode"), order = 960, group = "Maintenance", build = item }
end

-- Fallback: Tools menu when the Add-ons patch isn't there (or hides it)
local function addToOrder(order_mod)
    local ok, order = pcall(require, order_mod)
    if not ok or type(order) ~= "table" or type(order.tools) ~= "table" then return end
    for i = 1, #order.tools do if order.tools[i] == ID then return end end
    local pos = #order.tools + 1
    for i = 1, #order.tools do
        local v = order.tools[i]
        if type(v) == "string" and v:find("^%-%-%-") then
            pos = i
            break
        end
    end
    table.insert(order.tools, pos, ID)
end

local MENUS = {
    { "apps/filemanager/filemanagermenu", "ui/elements/filemanager_menu_order" },
    { "apps/reader/modules/readermenu", "ui/elements/reader_menu_order" },
}
for i = 1, #MENUS do
    local pair = MENUS[i]
    local ok, M = pcall(require, pair[1])
    if not in_debugging and ok and type(M) == "table" and type(M.setUpdateItemTable) == "function" then
        local orig = M.setUpdateItemTable
        M.setUpdateItemTable = function(self, ...)
            local in_addons = TM.active and (type(TM.shows) ~= "function" or TM.shows(ID))
            if self.menu_items and not in_addons then
                addToOrder(pair[2])
                local m = item()
                m.sorting_hint = "tools"
                self.menu_items[ID] = m
            end
            return orig(self, ...)
        end
    end
end

logger.info(TAG, VERSION .. " loaded" .. (on and " (ON)" or "") .. ", test books: " .. bookCount())
