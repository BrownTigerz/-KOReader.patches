-- ShelfSync tweaks (one patch, put in koreader/patches/ and restart)
--
-- Version 1.16.2
-- Changelog: changelog/2-shelfsync-tweaks.md
--
-- Checked against: ShelfSync 1.8.5, goodreadskosync 1.15.0 (bundled login code)
-- https://github.com/BrownTigerz/-KOReader.patches
--
-- 1) Goodreads email + password "Log in" (code bundled from goodreadskosync,
--    MIT, at the bottom -- that plugin is NOT needed).
-- 2) Saved logins for Goodreads and StoryGraph (encrypted, on-device).
--    Tap "Log in as..." to use, long-press to edit, or "Forget saved login".
-- 3) Goodreads search / CSRF routed around the AWS WAF bot check.
-- 4) Settings › Tweaks: Auto re-login, Retry autolink when Wi-Fi connects
--    (both on), the quieter-book-open toggles (on), Hide providers submenu
--    (all off). Hidden providers do nothing.
-- 5) "Link & Update" menu: every enabled provider's Link book / Update
--    status in one place, plus 3 gesture actions. Provider menus untouched.
-- 6) "ShelfSync All: Update progress" action: Wi-Fi on if needed, sync every
--    enabled linked provider (one retry), then BookOrbit syncs the same book
--    if it's installed, Wi-Fi back off, list unlinked ones.
-- 7) Unlinked providers retry autolink when Wi-Fi connects.
-- 8) ShelfSync's own "Update progress for all linked books" connects first too,
--    and chains BookOrbit the same way.
-- 9) Auto re-login once per provider per 30 min when a session expires,
--    then re-push progress. Captcha / verification code still prompts.
-- 10) Link All Books: link every unlinked book to Goodreads, Hardcover or
--    StoryGraph at once, matches checked first, nothing changed on the site.
--    Link This Book / Link All Books cards in Bookshelf's book menu.
-- 11) Quieter book open: links remembered by file (survive remove and
--    download again), Ignore on the status question remembered, one
--    "Linked to" note per book open.
--
-- Notifications match Network Tweaks if it's installed, ReadMastery Notify
-- if that's installed, otherwise plain KOReader popups. Hide changes show after reopening
-- the book / file browser.

local userpatch = require("userpatch")

local PATCH_VERSION = "1.16.2"
require("logger").info("ShelfSync tweaks v" .. PATCH_VERSION .. " loaded")

-- In-memory caches, shared across ShelfSync re-inits (the hook below runs
-- every time a book / the file browser opens). Avoids hitting the Kobo's
-- storage on every page turn and menu redraw.
local CACHE = {
    creds = {},    -- [file] = { email, pw } or false (= none saved)
    tweaks = nil,  -- table of toggle values, loaded once
    csrf = nil,    -- Goodreads CSRF token
    csrf_at = 0,
    uid = nil,     -- Goodreads user id
    relink = {},   -- [provider label] = { file, at } last autolink retry on connect
    reauth = {},   -- [provider label] = { at, running } last auto re-login
    net_users = 0, -- update actions currently using Wi-Fi
    net_ours = false, -- Wi-Fi is on because this patch turned it on
    ss_restore = nil, -- ShelfSync's pending Wi-Fi restore check (see AutoWifi hook)
    sleep_gen = 0, -- bumped on every sleep
    retry = nil, -- the pending "Retrying" pass: { fn, done }, cancelled on sleep
    after_wake = {}, -- updates to finish on wake (their retry was cancelled)
    relink_timers = {}, -- [fn] = true: autolink retries after a connect
    net_waits = {}, -- [token] = stop fn: syncs waiting for Wi-Fi, stopped on sleep
    guards = {}, -- [fn] = true: safety timeouts, run early (and stopped) on sleep (1.11.19)
    suspending = false, -- true while sleep wraps up running syncs
    linkall = nil, -- the Link All Books pass running, if any (1.13.0)
    memory = nil, -- shelfsync_tweaks_memory.lua: links by fingerprint, Ignored questions (1.14.0)
    fps = nil, -- [path\0size] = partial MD5 (or false)
    restoring = false, -- a remembered link being put back
    linked_note = nil, -- the merged "Linked to" note waiting to show
}

-- Safety timeouts (Wi-Fi safety net, BookOrbit step): on sleep they're
-- stopped and their work (wrapping up the sync) runs right away.
local function guardIn(delay, fn)
    CACHE.guards[fn] = true
    require("ui/uimanager"):scheduleIn(delay, fn)
end
local function guardOff(fn)
    CACHE.guards[fn] = nil
    require("ui/uimanager"):unschedule(fn)
end
-- Login: single attempt (no hidden 2s/4s sleep-and-retry that freezes the
-- screen), 10s socket timeout instead of 15. Saved login = one tap to retry.
local LOGIN_OPTS = { attempts = 1, timeout = 10 }
-- Longest ShelfSync All may keep Wi-Fi on if a provider never reports back
local WIFI_SAFETY_TIMEOUT = 120 -- seconds (covers the retry pass too)
local BOOKORBIT_TIMEOUT = 60 -- seconds: a single-book sync is quick; never hold Wi-Fi on it
local RELINK_DELAY = 5       -- seconds after connecting before retrying autolink
local RELINK_COOLDOWN = 120  -- don't retry the same book on the same provider more often
local RELOGIN_RUNNING_MAX = 120 -- seconds before a stuck "re-login in progress" is ignored
local RELOGIN_COOLDOWN = 1800 -- seconds: max one auto re-login per provider per 30 min
local WIFI_SETTLE = 3           -- seconds to let a fresh Wi-Fi connection settle
local WIFI_ONLINE_WAIT = 10     -- then wait up to this long for DNS to work
local WIFI_CONNECT_TIMEOUT = 30 -- give up if Wi-Fi hasn't connected by then
local WIFI_JOIN_WAIT = 12       -- radio already on: wait this long for that connect first
local RETRY_DELAY = 5 -- seconds before retrying providers that failed
local CSRF_TTL = 120 -- seconds; Goodreads rotates tokens, same TTL goodreadskosync uses

-- Link All Books (1.13.0) ----------------------------------------------------
-- Links every unlinked book to Goodreads, StoryGraph or Hardcover in one pass,
-- with nothing changed on the site: no shelf, no status, no edition. The link
-- is written to the book's own settings only (what Bookshelf's Hardcover
-- auto-link does). ShelfSync's own "link book" step isn't used: it adds a book
-- with no status to Currently Reading. Matching is ShelfSync's own autolink
-- (embedded id, then ISBN, then title + author, as set in its Auto-link
-- settings), run with the link step swapped for "remember the match". The
-- matches are shown for checking first; only the ones kept are saved.
-- File browser only; a book opening or the device sleeping stops the pass
-- (what it found so far can still be reviewed).
local LinkAll = {
    RATE = { goodreads = 10, storygraph = 12, hardcover = 3 }, -- seconds between books
    MAX_FAILED_RUN = 3, -- errors in a row before the pass gives up
    EXT = { epub = true, kepub = true, pdf = true, mobi = true, azw = true, azw3 = true,
            fb2 = true, djvu = true, docx = true, cbz = true, cbr = true, txt = false },
    METHOD = { identifier = "ID", isbn = "ISBN", title_author = "Title" },
    D = {}, -- set by the plugin hook: notify, note, withNetwork
    last = nil, -- { key, label, found = {...}, report } from the last pass, until saved
}

-- Every book file under the home folder, plus books in History (kepubs from the
-- Kobo library live there).
function LinkAll.bookFiles()
    local lfs = require("libs/libkoreader-lfs")
    local seen, list = {}, {}
    local function add(path)
        local ext = path:lower():match("%.([^%./]+)$")
        if ext and LinkAll.EXT[ext] and not seen[path] then
            seen[path] = true
            list[#list + 1] = path
        end
    end
    local function walk(dir, depth)
        if depth > 8 then return end
        local ok, iter, obj = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, obj do
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local path = dir .. "/" .. name
                local mode = lfs.attributes(path, "mode")
                if mode == "directory" then
                    walk(path, depth + 1)
                elseif mode == "file" then
                    add(path)
                end
            end
        end
    end
    local home = G_reader_settings:readSetting("home_dir")
    if type(home) == "string" and lfs.attributes(home, "mode") == "directory" then walk(home, 0) end
    local ok_rh, ReadHistory = pcall(require, "readhistory")
    if ok_rh and type(ReadHistory) == "table" and type(ReadHistory.hist) == "table" then
        for _i, item in ipairs(ReadHistory.hist) do
            if type(item.file) == "string" and not item.dim then add(item.file) end
        end
    end
    table.sort(list)
    return list
end

-- Title, authors and identifiers (ISBN, Goodreads id...) of a book: from its
-- settings if it was opened, else read from the file in a background task (a
-- broken file can't take KOReader down). Edits from Book information apply.
function LinkAll.props(file)
    local raw
    local DocSettings = require("docsettings")
    if DocSettings:hasSidecarFile(file) then
        local ok, ds = pcall(DocSettings.open, DocSettings, file)
        raw = ok and ds and ds:readSetting("doc_props") or nil
    end
    if not raw then
        local done, got = require("ui/trapper"):dismissableRunInSubprocess(function()
            local DR = require("document/documentregistry")
            local doc = DR:hasProvider(file) and DR:openDocument(file)
            if not doc then return nil end
            local p
            if not doc.loadDocument or doc:loadDocument(false) then
                local all = doc:getProps() or {}
                p = { title = all.title, authors = all.authors, identifiers = all.identifiers,
                      language = all.language }
            end
            doc:close()
            return p
        end, {}) -- {}: a trap never shown, so a tap doesn't cancel it
        if done and type(got) == "table" then raw = got end
    end
    if type(raw) ~= "table" then return nil end
    local props = raw
    local ok_bi, BookInfo = pcall(require, "apps/filemanager/filemanagerbookinfo")
    if ok_bi and type(BookInfo) == "table" and type(BookInfo.extendProps) == "function" then
        local ok_x, ext = pcall(BookInfo.extendProps, raw, file)
        if ok_x and type(ext) == "table" then
            ext.identifiers = raw.identifiers
            props = ext
        end
    end
    if type(props.title) ~= "string" or props.title:match("^%s*$") then props.title = nil end
    return props
end

local function linkAllAuthor(b)
    local function first(v)
        if type(v) == "string" then return v end
        if type(v) == "table" then
            local x = v[1]
            if type(x) == "string" then return x end
            if type(x) == "table" then
                return (type(x.author) == "table" and x.author.name) or x.name
            end
        end
    end
    return first(b.author) or first(b.authors) or first(b.author_contributions) or first(b.contributions)
end

local function linkAllName(file, props)
    if props and props.title then return props.title end
    return ((file:match("([^/]+)$") or file):gsub("%.[^%.]+$", ""))
end

-- Writes one kept match: the same fields ShelfSync's own link writes for that
-- site, and nothing sent anywhere.
function LinkAll.save(engine, key, item)
    if engine.settings:readBookSetting(item.file, "book_id") ~= nil then return false end -- linked meanwhile
    local Book = require("shelfsync/lib/common/book")
    local b = item.book
    local cfg = { book_id = b.book_id, pages = b.pages, title = b.title, link_method = item.method }
    if key == "hardcover" then
        cfg.edition_id = b.edition_id
        cfg.edition_format = Book:editionFormatName(b.edition_format, b.reading_format_id)
    elseif key == "storygraph" then
        cfg.edition_format = item.edition_format or Book:editionFormatName(b.edition_format, b.reading_format_id)
    end
    local del = {}
    for _i, k in ipairs({ "book_id", "edition_id", "edition_format", "pages", "title" }) do
        if cfg[k] == nil then del[#del + 1] = k end
    end
    cfg._delete = del
    engine.settings:updateBookSetting(item.file, cfg)
    return true
end

function LinkAll.review(app, last)
    local UIManager = require("ui/uimanager")
    local T = require("ffi/util").template
    local _ = require("gettext")
    local engine = app.engines and app.engines[last.key]
    if not engine then return end
    local Menu = require("ui/widget/menu")
    local menu
    local function kept()
        local n = 0
        for _i, it in ipairs(last.found) do if it.keep then n = n + 1 end end
        return n
    end
    local build
    local function doSave()
        local n = 0
        for _i, it in ipairs(last.found) do
            if it.keep then
                local ok, saved = pcall(LinkAll.save, engine, last.key, it)
                if ok and saved then n = n + 1 end
                if not ok then require("logger").warn("ShelfSync tweaks: Link All save failed: " .. tostring(saved)) end
            end
        end
        LinkAll.last = nil
        UIManager:close(menu)
        LinkAll.D.notify(T(_("Books linked to %2: %1.\n\nNothing was changed on %2. A book you open later that has no status there is added to Currently Reading by ShelfSync, as before."), n, last.label))
    end
    build = function()
        local items = {
            { text = T(_("Save %1 Links"), kept()), bold = true, callback = doSave, separator = true },
        }
        for i, it in ipairs(last.found) do
            local who = linkAllAuthor(it.book)
            items[#items + 1] = {
                text = it.name .. "  →  " .. tostring(it.book.title or "?") .. (who and (" · " .. who) or ""),
                mandatory = it.keep and (LinkAll.METHOD[it.method] or it.method) or _("Skip"),
                dim = not it.keep,
                callback = function()
                    it.keep = not it.keep
                    menu:switchItemTable(nil, build(), i + 1)
                end,
            }
        end
        return items
    end
    menu = Menu:new{
        title = T(_("%1: %2 Matches · Tap One To Skip It"), last.label, #last.found),
        item_table = build(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
    }
    menu.close_callback = function() UIManager:close(menu) end
    UIManager:show(menu)
    if last.report then LinkAll.D.notify(last.report) end
end

function LinkAll.run(app, key, CACHE)
    local UIManager = require("ui/uimanager")
    local T = require("ffi/util").template
    local _ = require("gettext")
    local engine = app.engines and app.engines[key]
    if not (engine and engine.provider and engine.settings and engine.api) then return end
    local label = engine.label or key
    local todo = {}
    for _i, f in ipairs(LinkAll.bookFiles()) do
        local ok_l, id = pcall(engine.settings.readBookSetting, engine.settings, f, "book_id")
        local skip = type(engine.settings.autolinkSkipsFile) == "function"
            and engine.settings:autolinkSkipsFile(f)
        if ok_l and id == nil and not skip then todo[#todo + 1] = f end
    end
    if #todo == 0 then
        LinkAll.D.notify(T(_("Every book here is already linked to %1."), label))
        return
    end
    local rate = LinkAll.RATE[key] or 10
    local minutes = math.max(1, math.ceil(#todo * (rate + 2) / 60))
    UIManager:show(require("ui/widget/confirmbox"):new{
        text = T(_("Link %1 unlinked books to %2?\n\nIt searches %2 for each book, slowly so %2 doesn't block it (about %3 min, Wi-Fi stays on). Then it shows you the matches to check, and saves only the ones you keep.\n\nNothing changes on %2: no shelves, no statuses. Tap the progress box to stop."), #todo, label, minutes),
        ok_text = _("Link"),
        ok_callback = function()
            LinkAll.D.withNetwork(function() LinkAll.pass(app, key, engine, todo, rate, CACHE) end, false, app)
        end,
    })
end

-- matcher(engine, key) -> m: m.match(file) -> outcome ("found" | "nomatch" |
-- "audio" | "error" | "unreadable"), item (for "found"); m.restore() puts the
-- site's search functions back (they're watched for errors while it's in use).
-- ShelfSync's own autolink runs with its link step swapped for "remember it".
function LinkAll.matcher(engine, key)
    local Book = require("shelfsync/lib/common/book")
    local api = engine.api
    local last_err
    local wrapped = {}
    local function packN(...) return { n = select("#", ...), ... } end
    for _i, name in ipairs({ "findBooks", "findBookByIdentifiers" }) do
        local orig = api[name]
        if type(orig) == "function" then
            wrapped[name] = orig
            api[name] = function(...)
                local r = packN(orig(...))
                if r[2] ~= nil then last_err = r[2] end
                return unpack(r, 1, r.n)
            end
        end
    end
    local captured
    local proxy = setmetatable({}, { __index = engine.provider })
    proxy.linkBookWithMethod = function(_self, book, method)
        captured = { book = book, method = method }
        return false -- nothing linked, no "Linked to" note
    end
    local m = {}
    function m.restore()
        for name, orig in pairs(wrapped) do api[name] = orig end
        wrapped = {}
    end
    function m.match(file)
        local props = LinkAll.props(file)
        if not props then return "unreadable" end
        if Book:isWikipediaDocument(props) then return "nomatch" end
        captured, last_err = nil, nil
        proxy.ui = { document = { file = file, getProps = function() return props end } }
        local ok_a, err_a = pcall(proxy._runAutolink, proxy, Book:parseIdentifiers(props.identifiers))
        if captured and captured.book and captured.book.book_id then
            local edition_format
            if key == "storygraph" and type(api.findUserBook) == "function" then
                -- StoryGraph won't link an audio edition, and links the edition
                -- you already have: a lookup, nothing changed
                local ok_s, status = pcall(api.findUserBook, api, captured.book.book_id)
                status = ok_s and type(status) == "table" and status or {}
                if status.is_audio then return "audio" end
                if status.id and status.id ~= captured.book.book_id then
                    captured.book.book_id = status.id
                    captured.book.pages = status.book_num_of_pages or captured.book.pages
                end
                edition_format = status.edition_format
            end
            return "found", { file = file, name = linkAllName(file, props), book = captured.book,
                method = captured.method, edition_format = edition_format, keep = true }
        end
        if not ok_a or last_err ~= nil then
            require("logger").warn("ShelfSync tweaks: Link All " .. tostring(engine.label) .. " search failed: "
                .. tostring(ok_a and last_err or err_a))
            return "error"
        end
        return "nomatch"
    end
    return m
end

function LinkAll.pass(app, key, engine, todo, rate, CACHE)
    local UIManager = require("ui/uimanager")
    local Trapper = require("ui/trapper")
    local T = require("ffi/util").template
    local _ = require("gettext")
    local label = engine.label or key
    if CACHE.linkall then return end -- one at a time
    local pass = { found = {}, nomatch = 0, errors = 0, audio = 0, unreadable = 0, done = 0 }
    CACHE.linkall = pass
    local matcher = LinkAll.matcher(engine, key)
    pass.finish = function(reason)
        if pass.finished then return end
        pass.finished = true
        if pass.timer then UIManager:unschedule(pass.timer); pass.timer = nil end
        matcher.restore()
        pcall(Trapper.clear, Trapper)
        CACHE.linkall = nil
        local report = T(_("%1 · checked %2 of %3 books: %4 found, %5 no match"),
            label, pass.done, #todo, #pass.found, pass.nomatch)
        if pass.errors > 0 then report = report .. T(_(", %1 errors"), pass.errors) end
        if pass.audio > 0 then report = report .. T(_(", %1 audio only"), pass.audio) end
        if pass.unreadable > 0 then report = report .. T(_(", %1 couldn't be read"), pass.unreadable) end
        if reason == "gave_up" then report = report .. "\n\n" .. T(_("Stopped after %1 errors in a row (Wi-Fi, sign-in, or %2 blocking the searches). Try again later."), LinkAll.MAX_FAILED_RUN, label)
        elseif reason == "sleep" then report = report .. "\n\n" .. _("Stopped for sleep.")
        elseif reason == "book" then report = report .. "\n\n" .. _("Stopped because a book opened.")
        elseif reason == "stopped" then report = report .. "\n\n" .. _("Stopped.") end
        if #pass.found == 0 then
            LinkAll.last = nil
            if reason ~= "sleep" and reason ~= "book" then LinkAll.D.notify(report) end
            return
        end
        LinkAll.last = { key = key, label = label, found = pass.found, report = report }
        if reason == "sleep" or reason == "book" then
            -- Not over the sleep screen or the book: reviewed from the menu
            -- (Link & Update › Link All Books › Review Matches)
            return
        end
        LinkAll.review(app, LinkAll.last)
    end
    local function reading()
        local RUI = package.loaded["apps/reader/readerui"]
        return RUI and RUI.instance
    end
    local function breathe(sec)
        local co = coroutine.running()
        pass.timer = function()
            pass.timer = nil
            coroutine.resume(co)
        end
        UIManager:scheduleIn(sec, pass.timer)
        coroutine.yield()
    end
    Trapper:wrap(function()
        local ok_run, err_run = xpcall(function()
            local failed_run = 0
            for i, file in ipairs(todo) do
                if pass.finished then return end
                if reading() then return pass.finish("book") end
                if not Trapper:info(T(_("Linking to %1: book %2 of %3 · %4 found\n\nTap to stop."),
                        label, i, #todo, #pass.found)) then
                    return pass.finish("stopped")
                end
                local outcome, item = matcher.match(file)
                if pass.finished then return end
                pass.done = i
                if outcome == "found" then
                    pass.found[#pass.found + 1] = item
                elseif outcome == "audio" then
                    pass.audio = pass.audio + 1
                elseif outcome == "error" then
                    pass.errors = pass.errors + 1
                elseif outcome == "unreadable" then
                    pass.unreadable = pass.unreadable + 1
                else
                    pass.nomatch = pass.nomatch + 1
                end
                if outcome ~= "unreadable" then
                    failed_run = outcome == "error" and failed_run + 1 or 0
                    if failed_run >= LinkAll.MAX_FAILED_RUN then return pass.finish("gave_up") end
                    if i < #todo then breathe(rate) end
                    if pass.finished then return end
                end
            end
            pass.finish("done")
        end, debug.traceback)
        if not ok_run then
            require("logger").warn("ShelfSync tweaks: Link All failed: " .. tostring(err_run))
            pass.errors = pass.errors + 1
            pass.finish("stopped")
        end
    end)
end

-- Link This Book (1.13.1): the held book only, to the site picked. Same match,
-- shown to confirm before it's saved; nothing changed on the site.
function LinkAll.linkOne(app, key, file, CACHE)
    local UIManager = require("ui/uimanager")
    local Trapper = require("ui/trapper")
    local T = require("ffi/util").template
    local _ = require("gettext")
    local engine = app.engines and app.engines[key]
    if not (engine and engine.provider and engine.settings and engine.api) then return end
    local label = engine.label or key
    if CACHE.linkall then
        LinkAll.D.notify(_("Link All Books is running. Try again when it has finished."))
        return
    end
    LinkAll.D.withNetwork(function()
        Trapper:wrap(function()
            local matcher = LinkAll.matcher(engine, key)
            -- holds off a Link All meanwhile; sleep (SyncEngine.onSuspend) lets go
            CACHE.linkall = { finish = function() matcher.restore(); CACHE.linkall = nil end }
            Trapper:info(T(_("Looking for this book on %1…"), label))
            local ok, outcome, item = pcall(matcher.match, file)
            matcher.restore()
            pcall(Trapper.clear, Trapper)
            CACHE.linkall = nil
            if not ok then outcome = "error" end
            if outcome == "found" then
                local who = linkAllAuthor(item.book)
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text = T(_("Link this book to %1?\n\n%2\n→ %3%4\n(found by %5)\n\nNothing changes on %1."),
                        label, item.name, tostring(item.book.title or "?"), who and (" · " .. who) or "",
                        LinkAll.METHOD[item.method] or tostring(item.method)),
                    ok_text = _("Link"),
                    ok_callback = function()
                        local ok_s, saved = pcall(LinkAll.save, engine, key, item)
                        if ok_s and saved then
                            LinkAll.D.notify(T(_("Linked to %1: %2"), label, tostring(item.book.title or "?")))
                        else
                            LinkAll.D.notify(T(_("Couldn't save the link to %1."), label), true)
                        end
                    end,
                })
            elseif outcome == "audio" then
                LinkAll.D.notify(T(_("%1 only has an audio edition of this book, which ShelfSync can't link."), label), true)
            elseif outcome == "unreadable" then
                LinkAll.D.notify(_("Couldn't read this book's title and author."), true)
            elseif outcome == "error" then
                LinkAll.D.notify(T(_("Couldn't search %1 (Wi-Fi, sign-in, or %1 blocking the search). Try again later."), label), true)
            else
                LinkAll.D.notify(T(_("No match on %1. Open the book and use %1 › Link book to search by hand."), label))
            end
        end)
    end, false, app)
end

-- The two cards in Bookshelf's book menu (and the file browser's long-press menu)
function LinkAll.registerCards(CACHE, isActive)
    local ok_fm, FileManager = pcall(require, "apps/filemanager/filemanager")
    if not (ok_fm and type(FileManager) == "table" and type(FileManager.addFileDialogButtons) == "function") then return end
    if FileManager.__ss_linkall_cards then return end
    FileManager.__ss_linkall_cards = true
    local _ = require("gettext")
    local T = require("ffi/util").template
    local UIManager = require("ui/uimanager")
    local function liveApp()
        local fm = FileManager.instance
        local app = type(fm) == "table" and fm.shelfsync
        if type(app) == "table" and type(app.engines) == "table" then return app end
    end
    -- close the menu the card was tapped in: Bookshelf's book menu (the top
    -- window with a rebuildTab), or the file browser's own
    local function closeMenu()
        pcall(function()
            local stack = UIManager._window_stack or {}
            for i = #stack, 1, -1 do
                local w = stack[i].widget
                if type(w) == "table" and type(w.rebuildTab) == "function" then
                    UIManager:close(w)
                    break
                end
            end
        end)
        pcall(function()
            local fm = FileManager.instance
            if type(fm) == "table" and fm.file_dialog then
                UIManager:close(fm.file_dialog)
                fm.file_dialog = nil
            end
        end)
    end
    local SITES = { "goodreads", "hardcover", "storygraph" }
    FileManager.addFileDialogButtons(FileManager, "shelfsync_tweaks_link_one", function(file, is_file)
        if not is_file or not liveApp() then return nil end
        return {{
            text = _("ShelfSync: Link This Book"),
            callback = function()
                closeMenu()
                local app = liveApp()
                if not app then return end
                local ButtonDialog = require("ui/widget/buttondialog")
                local dlg
                local rows = {}
                for _i, key in ipairs(SITES) do
                    local e = app.engines[key]
                    if e and isActive(e) then
                        local ok_l, linked_id = pcall(e.settings.readBookSetting, e.settings, file, "book_id")
                        local linked = ok_l and linked_id ~= nil
                        local title = linked and e.settings:readBookSetting(file, "title") or nil
                        rows[#rows + 1] = {{
                            text = linked and T(_("%1 · linked: %2"), e.label or key, tostring(title or linked_id))
                                or (e.label or key),
                            enabled = not linked,
                            callback = function()
                                UIManager:close(dlg)
                                LinkAll.linkOne(app, key, file, CACHE)
                            end,
                        }}
                    end
                end
                if #rows == 0 then
                    LinkAll.D.notify(_("No enabled providers"))
                    return
                end
                rows[#rows + 1] = {{ text = _("Cancel"), callback = function() UIManager:close(dlg) end }}
                dlg = ButtonDialog:new{ title = _("Link this book to"), buttons = rows }
                UIManager:show(dlg)
            end,
        }}
    end)
    FileManager.addFileDialogButtons(FileManager, "shelfsync_tweaks_link_all", function(file, is_file)
        if not is_file or not liveApp() then return nil end
        return {{
            text = _("ShelfSync: Link All Books"),
            callback = function()
                closeMenu()
                local app = liveApp()
                if not app then return end
                UIManager:nextTick(function()
                    LinkAll.D.showHub(LinkAll.menuItems(app, CACHE, isActive))
                end)
            end,
        }}
    end)
end

-- Link & Update › Link All Books
function LinkAll.menuItems(app, CACHE, isActive)
    local _ = require("gettext")
    local T = require("ffi/util").template
    local function off(text) return { { text = text, enabled_func = function() return false end } } end
    if app.ui and app.ui.document then return off(_("Close The Book First (File Browser Only)")) end
    local out = {}
    local last = LinkAll.last
    if last then
        out[#out + 1] = {
            text = T(_("Review Matches (%1, %2)"), last.label, #last.found),
            callback = function() LinkAll.review(app, last) end,
            separator = true,
        }
    end
    for _i, key in ipairs({ "goodreads", "hardcover", "storygraph" }) do
        local e = app.engines and app.engines[key]
        if e and isActive(e) then
            out[#out + 1] = {
                text = e.label or key,
                enabled_func = function() return CACHE.linkall == nil end,
                callback = function() LinkAll.run(app, key, CACHE) end,
                hold_callback = function()
                    LinkAll.D.notify(T(_("Links every unlinked book to %1: searches each one (embedded id, ISBN, then title and author, as in ShelfSync's Auto-link settings), shows you the matches to check, and saves the ones you keep. Nothing changes on %1."), e.label or key))
                end,
            }
        end
    end
    if #out == 0 then return off(_("No Enabled Providers")) end
    return out
end

userpatch.registerPatchPluginFunc("shelfsync", function(plugin)
    local _ = require("gettext")
    local UIManager = require("ui/uimanager")
    local Trapper = require("ui/trapper")
    local InfoMessage = require("ui/widget/infomessage")
    local GoodreadsMenu = require("shelfsync/lib/goodreads/menu")
    local SETTING = require("shelfsync/lib/common/constants/settings")

    local function notify(text, warn)
        UIManager:show(InfoMessage:new{
            text = text,
            icon = warn and "notice-warning" or nil,
        })
    end

    -- Notes that follow Network Tweaks' notification style (Normal /
    -- Minimal / Banner), so sync messages look like the Wi-Fi ones.
    -- Without Network Tweaks installed: Normal (KOReader popups).
    local function noteStyle()
        local NetworkMgr = require("ui/network/manager")
        if not NetworkMgr.__network_tweaks then return "normal" end
        local t = G_reader_settings:readSetting("network_tweaks") or {}
        local style = t.connect_style
        if style == "normal" or style == "silent" or style == "banner" then return style end
        if t.quiet_connect == false then return "normal" end
        if t.quiet_toast == false then return "silent" end
        return "banner"
    end

    -- Shared notification contract v1, priority (2): ReadMastery's notify
    -- style via _G.__readmastery_note(text, timeout). Returns true when it
    -- handled the note. Checked at call time: no load-order issues.
    local function readMasteryNote(text, timeout)
        local rm = _G.__readmastery_note
        if type(rm) ~= "function" then return false end
        local ok, handled = pcall(rm, text, timeout)
        return ok and handled
    end

    -- banner_text: Banner style (and Normal popup), minimal_text: Minimal
    -- corner note. opts.warn = failure (warning icon in Normal, shown longer).
    local function styledNote(banner_text, minimal_text, opts)
        opts = opts or {}
        local Device = require("device")
        if Device.screen_saver_mode then return end -- never over the sleep screen
        local NetworkMgr = require("ui/network/manager")
        local timeout = opts.timeout or (opts.warn and 4 or 2)
        -- Contract v1 (2): Network Tweaks absent -> try ReadMastery first.
        if not NetworkMgr.__network_tweaks and readMasteryNote(banner_text, timeout) then return end
        local style = noteStyle()
        if style == "normal" then
            UIManager:show(InfoMessage:new{
                text = banner_text,
                icon = opts.warn and "notice-warning" or nil,
                timeout = (not opts.warn) and timeout or nil,
            })
            return
        end
        local shared = NetworkMgr.__network_tweaks_note
        if type(shared) == "function" then
            -- Network Tweaks 1.5.1+: same widgets, same corner stacking
            local ok = pcall(shared, banner_text, minimal_text or banner_text, timeout)
            if ok then return end
        end
        -- Contract v1 (2): Network Tweaks' shared note didn't handle it.
        if readMasteryNote(banner_text, timeout) then return end
        UIManager:show(require("ui/widget/notification"):new{
            text = style == "silent" and (minimal_text or banner_text) or banner_text,
            timeout = timeout,
        })
    end

    -- ShelfSync's "Wi-Fi on demand" turns Wi-Fi on, then waits for KOReader's
    -- connectivity check. Anything that unschedules that check (cancelling a
    -- connect, Network Tweaks starting its own) orphans the restore: 46 s
    -- later it times out, fails whatever ShelfSync queued on it and turns
    -- Wi-Fi OFF -- even if Wi-Fi has been connected since. Keep its check
    -- callback so it can be completed once Wi-Fi is actually up.
    local ok_aw, AutoWifi = pcall(require, "shelfsync/lib/common/auto_wifi")
    if ok_aw and type(AutoWifi) == "table" and type(AutoWifi.withWifi) == "function"
            and not AutoWifi.__ss_orphan_patched then
        AutoWifi.__ss_orphan_patched = true
        local orig_withWifi = AutoWifi.withWifi
        AutoWifi.withWifi = function(self, ...)
            local NetworkMgr = require("ui/network/manager")
            local orig_sched = NetworkMgr.scheduleConnectivityCheck
            if type(orig_sched) ~= "function" then return orig_withWifi(self, ...) end
            -- Only the first check scheduled during this call is ShelfSync's
            local temp
            temp = function(nm, cb, ...)
                NetworkMgr.scheduleConnectivityCheck = orig_sched
                if type(cb) ~= "function" then return orig_sched(nm, cb, ...) end
                local wrapped
                wrapped = function(...)
                    if CACHE.ss_restore == wrapped then CACHE.ss_restore = nil end
                    return cb(...)
                end
                CACHE.ss_restore = wrapped
                return orig_sched(nm, wrapped, ...)
            end
            NetworkMgr.scheduleConnectivityCheck = temp
            local ok, err = pcall(orig_withWifi, self, ...)
            -- Nothing scheduled (Wi-Fi already on, queued, ...): put it back
            if NetworkMgr.scheduleConnectivityCheck == temp then
                NetworkMgr.scheduleConnectivityCheck = orig_sched
            end
            if not ok then error(err, 0) end
        end
    end

    -- Complete an orphaned ShelfSync restore (no-op if there isn't one, or if
    -- its own check already ran). Call only when Wi-Fi is connected.
    local function completeShelfSyncRestore()
        local cb = CACHE.ss_restore
        if not cb then return end
        CACHE.ss_restore = nil
        local ok, err = pcall(cb)
        if not ok then
            require("logger").warn("ShelfSync tweaks: completing ShelfSync's Wi-Fi restore failed: " .. tostring(err))
        end
    end

    -- Saved login ---------------------------------------------------------
    local LuaSettings = require("luasettings")
    local DataStorage = require("datastorage")
    local CRED_FILE = DataStorage:getSettingsDir() .. "/shelfsync_goodreads_login.lua"

    local SG_CRED_FILE = DataStorage:getSettingsDir() .. "/shelfsync_storygraph_login.lua"

    local function credStore(file) return LuaSettings:open(file or CRED_FILE) end

    local function loadCreds(file)
        file = file or CRED_FILE
        local c = CACHE.creds[file]
        if c ~= nil then
            if c == false then return nil end
            return c[1], c[2]
        end
        CACHE.creds[file] = false
        local s = credStore(file)
        local email, pw = s:readSetting("email"), s:readSetting("password")
        if not email or not pw or email == "" or pw == "" then return nil end
        if s:readSetting("encrypted") then
            local ok, Crypto = pcall(require, "shelfsync_grlogin.crypto_util")
            if not ok then return nil end
            pw = Crypto.unprotect(pw, true)
            if not pw or pw == "" then return nil end
        end
        CACHE.creds[file] = { email, pw }
        return email, pw
    end

    local function saveCreds(email, pw, file)
        local blob, encrypted = pw, false
        local ok, Crypto = pcall(require, "shelfsync_grlogin.crypto_util")
        if ok then blob, encrypted = Crypto.protect(pw) end
        local s = credStore(file)
        s:saveSetting("email", email)
        s:saveSetting("password", blob)
        s:saveSetting("encrypted", encrypted and true or false)
        s:flush()
        CACHE.creds[file or CRED_FILE] = { email, pw }
        return encrypted
    end

    local function clearCreds(file)
        os.remove(file or CRED_FILE)
        CACHE.creds[file or CRED_FILE] = false
    end

    local function failureText(result)
        local err = result and result.error
        if err == "SIGNIN_BLOCKED" then
            return _("Goodreads login blocked by a sign-in check. Try again later or on another network, or paste a browser cookie instead.")
        elseif err == "INVALID_CREDENTIALS" then
            return _("Goodreads login failed: check your email and password.")
        elseif err == "NETWORK_ERROR" then
            return _("Goodreads login failed: no network connection.")
        end
        return _("Goodreads login failed (") .. tostring(result and result.stage or "?")
            .. ": " .. tostring(err or "?") .. ")"
    end

    -- Runs a blocking login step with a "working" message, then routes the result.
    local function runStep(self, message, step, creds)
        Trapper:wrap(function()
            local info = InfoMessage:new{ text = message }
            UIManager:show(info)
            UIManager:forceRePaint()
            local ok, result = pcall(step)
            UIManager:close(info)
            if not ok then
                notify(_("Goodreads login error: ") .. tostring(result), true)
                return
            end
            self:_grkHandleResult(result, creds)
        end)
    end

    local function prompt(title, on_submit)
        local InputDialog = require("ui/widget/inputdialog")
        local dialog
        dialog = InputDialog:new{
            title = title,
            input = "",
            buttons = { {
                { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
                {
                    text = _("Submit"),
                    callback = function()
                        local value = dialog:getInputText()
                        UIManager:close(dialog)
                        on_submit(value)
                    end,
                },
            } },
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end


    -- Fixed-size, scrollable cookie editor. ShelfSync's own dialog grows with
    -- the text, and a long Goodreads cookie pushes Save/Cancel off-screen.
    local function cookieDialog(title, settings, key, on_saved)
        local InputDialog = require("ui/widget/inputdialog")
        local Screen = require("device").screen
        local dialog
        dialog = InputDialog:new{
            title = title,
            input = settings:readSetting(key) or "",
            allow_newline = true,  -- wrapped, multi-line box...
            scroll = true,         -- ...that scrolls instead of growing
            text_height = math.floor(Screen:getHeight() * 0.25),
            buttons = { {
                { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                {
                    text = _("Save"),
                    is_enter_default = true,
                    callback = function()
                        -- cookies are one line; drop any wrapping/newlines
                        local value = (dialog:getInputText() or ""):gsub("[\r\n]", ""):match("^%s*(.-)%s*$")
                        settings:updateSetting(key, value)
                        UIManager:close(dialog)
                        if on_saved then on_saved() end
                    end,
                },
            } },
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end

    -- Swap the callback of the menu item whose text matches `label`
    local function useCookieDialog(items, label, settings, key)
        for _i, item in ipairs(items) do
            if item.text == label then
                item.callback = function() cookieDialog(label, settings, key) end
                return
            end
        end
        require("logger").warn("ShelfSync tweaks: menu item '" .. tostring(label)
            .. "' not found -- ShelfSync wording changed? Fixed-size cookie dialog not applied.")
    end

    function GoodreadsMenu:_grkHandleResult(result, creds)
        local Login = require("shelfsync_grlogin.auth.login")

        if result and result.ok and result.session and result.session.cookies
                and result.session.cookies ~= "" then
            self.settings:updateSetting(SETTING.GOODREADS.SESSION_COOKIE, result.session.cookies)
            CACHE.csrf, CACHE.csrf_at, CACHE.uid = nil, 0, nil
            local saved_email, saved_pw = loadCreds()
            if creds and not (saved_email == creds.email and saved_pw == creds.password) then
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:show(ConfirmBox:new{
                    text = _("Logged in to Goodreads.\n\nSave your email and password so you don't have to type them again?\n\n• Stored only on this device, never uploaded anywhere. It's only sent to Goodreads's own sign-in page, the same as typing it in.\n• The password is encrypted, but the key lives on this same device: it stops someone casually browsing your files, not someone with full access to the e-reader.\n• Remove it anytime with Account > Forget saved login."),
                    ok_text = _("Save"),
                    cancel_text = _("Not Now"),
                    ok_callback = function()
                        local encrypted = saveCreds(creds.email, creds.password)
                        notify(encrypted and _("Login saved on this device (encrypted).")
                            or _("Login saved on this device in plain text -- encryption isn't available here. Use Forget saved login if you'd rather not keep it."), not encrypted)
                    end,
                })
            else
                notify(_("Logged in to Goodreads"))
            end
            return
        end

        if result and result.needs_otp then
            local ctx = result.ctx
            prompt(_("Enter The Verification Code"), function(otp)
                runStep(self, _("Verifying code..."), function()
                    return Login.submit_otp(ctx, otp, LOGIN_OPTS)
                end, creds)
            end)
            return
        end

        if result and result.needs_challenge then
            self:_grkShowChallenge(result, creds)
            return
        end

        notify(failureText(result), true)
    end

    function GoodreadsMenu:_grkShowChallenge(result, creds)
        local Login = require("shelfsync_grlogin.auth.login")
        local Http = require("shelfsync_grlogin.goodreads.http")
        local ctx, challenge = result.ctx, result.challenge
        if not ctx or not ctx.http or not challenge or not challenge.image_url then
            notify(failureText({ error = "SIGNIN_BLOCKED" }), true)
            return
        end

        local url = Http.absolute(ctx.challenge_url or ctx.http.base_url, challenge.image_url)
        local resp = ctx.http:get(url, { follow = true, detect_auth = false })
        if resp.error or not resp.body or resp.body == "" then
            notify(_("Could not load the Goodreads verification image."), true)
            return
        end

        local DataStorage = require("datastorage")
        local path = DataStorage:getDataDir() .. "/cache/shelfsync-gr-challenge."
            .. (url:match("%.png") and "png" or "jpg")
        local f = io.open(path, "wb")
        if not f then
            notify(_("Could not save the Goodreads verification image."), true)
            return
        end
        f:write(resp.body)
        f:close()

        local ImageViewer = require("ui/widget/imageviewer")
        local viewer = ImageViewer:new{
            image = path,
            caption = _("Type these characters, then close this window to continue"),
        }
        local orig_onClose = viewer.onClose
        local chained = false
        viewer.onClose = function(this)
            if orig_onClose then orig_onClose(this) end
            if chained then return end
            chained = true
            prompt(_("Enter The Characters Shown"), function(answer)
                runStep(self, _("Submitting..."), function()
                    return Login.submit_challenge(ctx, answer, LOGIN_OPTS)
                end, creds)
            end)
        end
        UIManager:show(viewer)
    end

    function GoodreadsMenu:_grkDoLogin(email, password)
        local NetworkMgr = require("ui/network/manager")
        NetworkMgr:runWhenOnline(function()
            runStep(self, _("Logging in to Goodreads..."), function()
                return require("shelfsync_grlogin.auth.login").perform(email, password, LOGIN_OPTS)
            end, { email = email, password = password })
        end)
    end

    function GoodreadsMenu:_grkLoginDialog(force_dialog)
        local saved_email, saved_pw = loadCreds()
        if saved_email and not force_dialog then
            self:_grkDoLogin(saved_email, saved_pw)
            return
        end
        local MultiInputDialog = require("ui/widget/multiinputdialog")
        local dialog
        dialog = MultiInputDialog:new{
            title = _("Goodreads Login"),
            fields = {
                { text = saved_email or "", hint = _("Email") },
                { text = saved_pw or "", hint = _("Password"), text_type = "password" },
            },
            buttons = { {
                { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
                {
                    text = _("Log In"),
                    callback = function()
                        local fields = dialog:getFields()
                        local email, password = fields[1], fields[2]
                        UIManager:close(dialog)
                        self:_grkDoLogin(email, password)
                    end,
                },
            } },
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end

    -- The plugin is re-initialised every time a book or the file browser
    -- opens, and this hook runs each time -- only wrap once.
    if not GoodreadsMenu.__ss_login_patched then
    GoodreadsMenu.__ss_login_patched = true
    local orig_getAuthSubMenuItems = GoodreadsMenu.getAuthSubMenuItems
    GoodreadsMenu.getAuthSubMenuItems = function(self)
        local items = orig_getAuthSubMenuItems(self)
        useCookieDialog(items, _("Goodreads Cookie"), self.settings, SETTING.GOODREADS.SESSION_COOKIE)
        table.insert(items, 1, {
            text_func = function()
                local email = loadCreds()
                return email and (_("Log In As ") .. email) or _("Log In")
            end,
            keep_menu_open = true,
            callback = function() self:_grkLoginDialog(false) end,
            hold_callback = function() self:_grkLoginDialog(true) end,
        })
        table.insert(items, 2, {
            text = _("Forget Saved Login"),
            keep_menu_open = true,
            enabled_func = function()
                return loadCreds() ~= nil
            end,
            callback = function()
                clearCreds()
                notify(_("Saved Goodreads login removed."))
            end,
        })
        return items
    end
    end -- __ss_login_patched

    -- Hardcover: the API token fallback is a long JWT, so its dialog grows
    -- off-screen like the Goodreads cookie one. Same fixed-size editor.
    local ok_hc, HardcoverMenu = pcall(require, "shelfsync/lib/hardcover/menu")
    if ok_hc and HardcoverMenu and HardcoverMenu.getAuthSubMenuItems
            and not HardcoverMenu.__ss_token_patched then
        HardcoverMenu.__ss_token_patched = true
        local orig_hc_auth = HardcoverMenu.getAuthSubMenuItems
        HardcoverMenu.getAuthSubMenuItems = function(self)
            local items = orig_hc_auth(self)
            local title = _("Hardcover API Token Fallback")
            local found = false
            for _i, item in ipairs(items) do
                local t = item.text
                if not t and item.text_func then
                    local ok_t, v = pcall(item.text_func)
                    t = ok_t and v or nil
                end
                if type(t) == "string" and t:find(title, 1, true) == 1 then
                    item.callback = function(menu_instance)
                        cookieDialog(title, self.settings, SETTING.HARDCOVER.API_TOKEN, function()
                            if menu_instance and menu_instance.updateItems then menu_instance:updateItems() end
                        end)
                    end
                    found = true
                    break
                end
            end
            if not found then
                require("logger").warn("ShelfSync tweaks: menu item '" .. title
                    .. "' not found -- ShelfSync wording changed? Fixed-size token dialog not applied.")
            end
            return items
        end
    end

    -- StoryGraph: same saved-login behaviour on ShelfSync's own login ------
    local ok_sg, StoryGraphMenu = pcall(require, "shelfsync/lib/storygraph/menu")
    if ok_sg and StoryGraphMenu and StoryGraphMenu.getAuthSubMenuItems
            and not StoryGraphMenu.__ss_login_patched then
        StoryGraphMenu.__ss_login_patched = true

        function StoryGraphMenu:_sgDoLogin(email, password)
            local NetworkMgr = require("ui/network/manager")
            NetworkMgr:runWhenOnline(function()
                Trapper:wrap(function()
                    local info = InfoMessage:new{ text = _("Logging in to StoryGraph...") }
                    UIManager:show(info)
                    UIManager:forceRePaint()
                    local ok, res, err = pcall(function() return self.api:login(email, password) end)
                    UIManager:close(info)
                    if not ok then
                        notify(_("StoryGraph login error: ") .. tostring(res), true)
                        return
                    end
                    if not res then
                        notify(_("StoryGraph login failed: ") .. tostring(err or "unknown error"), true)
                        return
                    end
                    local se, sp = loadCreds(SG_CRED_FILE)
                    if se == email and sp == password then
                        notify(_("Logged in to StoryGraph"))
                        return
                    end
                    local ConfirmBox = require("ui/widget/confirmbox")
                    UIManager:show(ConfirmBox:new{
                        text = _("Logged in to StoryGraph.\n\nSave your email and password so you don't have to type them again?\n\n• Stored only on this device, never uploaded anywhere. It's only sent to StoryGraph's own sign-in page, the same as typing it in.\n• The password is encrypted, but the key lives on this same device: it stops someone casually browsing your files, not someone with full access to the e-reader.\n• Remove it anytime with Account > Forget saved login."),
                        ok_text = _("Save"),
                        cancel_text = _("Not Now"),
                        ok_callback = function()
                            local encrypted = saveCreds(email, password, SG_CRED_FILE)
                            notify(encrypted and _("Login saved on this device (encrypted).")
                                or _("Login saved on this device in plain text -- encryption isn't available here. Use Forget saved login if you'd rather not keep it."), not encrypted)
                        end,
                    })
                end)
            end)
        end

        function StoryGraphMenu:_sgLoginDialog(force_dialog)
            local saved_email, saved_pw = loadCreds(SG_CRED_FILE)
            if saved_email and not force_dialog then
                self:_sgDoLogin(saved_email, saved_pw)
                return
            end
            local MultiInputDialog = require("ui/widget/multiinputdialog")
            local dialog
            dialog = MultiInputDialog:new{
                title = _("StoryGraph Login"),
                fields = {
                    { text = saved_email or "", hint = _("Email") },
                    { text = saved_pw or "", hint = _("Password"), text_type = "password" },
                },
                buttons = { {
                    { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
                    {
                        text = _("Log In"),
                        callback = function()
                            local fields = dialog:getFields()
                            UIManager:close(dialog)
                            self:_sgDoLogin(fields[1], fields[2])
                        end,
                    },
                } },
            }
            UIManager:show(dialog)
            dialog:onShowKeyboard()
        end

        local orig_sg_auth = StoryGraphMenu.getAuthSubMenuItems
        StoryGraphMenu.getAuthSubMenuItems = function(self)
            local items = orig_sg_auth(self)
            useCookieDialog(items, _("StoryGraph Session Cookie"), self.settings, SETTING.STORYGRAPH.SESSION_COOKIE)
            useCookieDialog(items, _("StoryGraph Remember Token"), self.settings, SETTING.STORYGRAPH.REMEMBER_TOKEN)
            -- Swap ShelfSync's own "Log in" item for ours (same login, plus saving)
            local idx
            for i, item in ipairs(items) do
                local t = type(item.text) == "string" and item.text or ""
                if t == _("Log in") or t == "Log in" or t:lower():match("^%s*log%s*in%s*$") then
                    idx = i; break
                end
            end
            local login_item = {
                text_func = function()
                    local email = loadCreds(SG_CRED_FILE)
                    return email and (_("Log In As ") .. email) or _("Log In")
                end,
                keep_menu_open = true,
                callback = function() self:_sgLoginDialog(false) end,
                hold_callback = function() self:_sgLoginDialog(true) end,
            }
            local forget_item = {
                text = _("Forget Saved Login"),
                keep_menu_open = true,
                enabled_func = function() return loadCreds(SG_CRED_FILE) ~= nil end,
                callback = function()
                    clearCreds(SG_CRED_FILE)
                    notify(_("Saved StoryGraph login removed."))
                end,
            }
            if idx then
                items[idx] = login_item
                table.insert(items, idx + 1, forget_item)
            else
                table.insert(items, 1, login_item)
                table.insert(items, 2, forget_item)
            end
            return items
        end
    end

    -- The ShelfSync diagnostic (1.2.0+) sets package.loaded.shelfsync_tweaks_trace
    -- while it's logging; without it these routine lines go nowhere.
    local function trace(...)
        local t = package.loaded.shelfsync_tweaks_trace
        if type(t) == "function" then pcall(t, ...) end
    end

    -- Goodreads: dodge the WAF-challenged endpoints -----------------------
    local ok_api, GoodreadsApi = pcall(require, "shelfsync/lib/goodreads/api")
    if ok_api and GoodreadsApi and not GoodreadsApi.__ss_waf_patched then
        GoodreadsApi.__ss_waf_patched = true

        local function decodeJson(body)
            if type(body) ~= "string" or body == "" then return nil end
            local ok, rj = pcall(require, "rapidjson")
            if ok and rj and rj.decode then
                local ok2, v = pcall(rj.decode, body)
                if ok2 then return v end
            end
            local ok3, json = pcall(require, "json")
            if ok3 and json and json.decode then
                local ok4, v = pcall(json.decode, body)
                if ok4 then return v end
            end
        end

        local function urlencode(str)
            return (tostring(str):gsub("\n", " "):gsub("([^%w%-%.%_%~ ])", function(c)
                return string.format("%%%02X", string.byte(c))
            end):gsub(" ", "+"))
        end

        local orig_findBooks = GoodreadsApi.findBooks
        GoodreadsApi.findBooks = function(self, title, author, userId)
            local query = tostring(title or "")
            if author and author ~= "" then query = query .. " " .. author end
            local url = "https://www.goodreads.com/book/auto_complete?format=json&q=" .. urlencode(query)
            local code, body = self:request(url, "GET")
            local items = (code == 200) and decodeJson(body) or nil
            if type(items) == "table" and #items > 0 then
                local results = {}
                for _i, item in ipairs(items) do
                    local id = item.bookId and tostring(item.bookId)
                    if id then
                        local author_name = type(item.author) == "table" and item.author.name or "Unknown Author"
                        results[#results + 1] = {
                            book_id = id,
                            title = item.bookTitleBare or item.title or "",
                            contributions = { { author = { name = author_name } } },
                            cached_image = { url = item.imageUrl },
                            book_series = {},
                            description = "",
                        }
                    end
                end
                trace("Goodreads: auto_complete found " .. #results .. " result(s)")
                if #results > 0 then return results end
            else
                trace("Goodreads: auto_complete gave nothing (code=" .. tostring(code) .. "), falling back to /search")
            end
            return orig_findBooks(self, title, author, userId)
        end

        local orig_refreshSession = GoodreadsApi.refreshSession
        GoodreadsApi.refreshSession = function(self)
            -- Reuse a fresh token instead of fetching a page before every write
            if CACHE.csrf and (os.time() - CACHE.csrf_at) < CSRF_TTL then
                self.last_csrf = CACHE.csrf
                self.last_user_id = self.last_user_id or CACHE.uid
                return self.last_csrf, self.last_user_id
            end
            local function fetch(url)
                local code, html, headers = self:request(url, "GET")
                if not (code == 200 and html) then return nil, code end
                -- extract_csrf() returns the PREVIOUS token when the page has
                -- none, which would get cached as fresh. Clear it first so a
                -- missing token is actually detected.
                local prev = self.last_csrf
                self.last_csrf = nil
                local csrf = self:extract_csrf(html)
                if not csrf then self.last_csrf = prev end
                local final_url = headers and headers["x-final-url"] or ""
                local uid = final_url:match("/review/list/(%d+)") or html:match("/user/show/(%d+)")
                if uid then
                    self.last_user_id = uid
                    if CACHE.uid ~= uid then
                        CACHE.uid = uid
                        -- Remembered across restarts: the first token fetch of
                        -- a session can then skip the redirect too
                        pcall(function()
                            local ls = require("luasettings"):open(
                                require("datastorage"):getSettingsDir() .. "/shelfsync_tweaks.lua")
                            ls:saveSetting("goodreads_uid", uid)
                            ls:flush()
                        end)
                    end
                end
                return csrf, code
            end
            -- With the user id known: straight to the user's own list (skips
            -- the redirect) and only one book on it (the full page is ~270 KB
            -- just to read one token).
            if not CACHE.uid then
                pcall(function()
                    local v = require("luasettings"):open(
                        require("datastorage"):getSettingsDir() .. "/shelfsync_tweaks.lua"):readSetting("goodreads_uid")
                    if type(v) == "string" and v:match("^%d+$") then CACHE.uid = v end
                end)
            end
            local uid = CACHE.uid or self.last_user_id
            local first_url = uid and ("https://www.goodreads.com/review/list/" .. uid .. "?per_page=1")
                or "https://www.goodreads.com/review/list"
            local csrf, code = fetch(first_url)
            if not csrf then
                -- One more try on the plain page: a tap can cancel the request
                -- (it runs in a dismissable background task), and the light
                -- page could in theory lack the token.
                trace("Goodreads: token fetch got no token (code=" .. tostring(code) .. "), retrying once")
                csrf, code = fetch("https://www.goodreads.com/review/list")
            end
            if csrf then
                CACHE.csrf, CACHE.csrf_at = csrf, os.time()
                return csrf, self.last_user_id
            end
            trace("Goodreads: /review/list token fetch failed (code=" .. tostring(code) .. "), falling back to /")
            local c, u = orig_refreshSession(self)
            if not c then self.__ss_no_csrf = true end
            return c, u
        end
    end

    -- Requests taps can't cancel + one retry (1.12.0) -------------------------
    -- ShelfSync runs every request through Trapper:dismissableRunInSubprocess
    -- with an invisible trap: any tap kills it. Turning pages right after a
    -- book opens did, so the token fetch for the progress update came back
    -- empty. For Goodreads / StoryGraph requests the trap is a widget that is
    -- never shown: still a background task, the UI and taps work as before,
    -- but a tap no longer cancels it. Only the one call each request makes
    -- (consumed at once, so nothing else in KOReader is affected).
    local keep_next = false
    local ok_tr, Trapper = pcall(require, "ui/trapper")
    if ok_tr and type(Trapper) == "table" and type(Trapper.dismissableRunInSubprocess) == "function"
            and not Trapper.__ss_keep_patched then
        Trapper.__ss_keep_patched = true
        local orig_drs = Trapper.dismissableRunInSubprocess
        Trapper.dismissableRunInSubprocess = function(self, task, trap, ...)
            if keep_next and (trap == true or trap == nil) then
                keep_next = false
                trap = {} -- never shown, so no tap reaches it
            end
            return orig_drs(self, task, trap, ...)
        end
    end
    local function pack(...) return { n = select("#", ...), ... } end
    local function keepRequests(Api)
        if type(Api) ~= "table" or type(Api.request) ~= "function" or Api.__ss_keep_patched then return end
        Api.__ss_keep_patched = true
        local orig_req = Api.request
        Api.request = function(self, ...)
            keep_next = true
            local r = pack(pcall(orig_req, self, ...))
            keep_next = false -- however the request ended
            if not r[1] then error(r[2], 0) end
            return unpack(r, 2, r.n)
        end
    end

    local function missedNote(service)
        if require("device").screen_saver_mode then return end
        UIManager:show(InfoMessage:new{
            text = service .. ": this progress update didn't go through. It goes with the next sync.",
            icon = "notice-warning",
            timeout = 5,
        })
    end

    if ok_api and type(GoodreadsApi) == "table" then
        keepRequests(GoodreadsApi)
        local orig_gr_update = GoodreadsApi.updateProgress
        if type(orig_gr_update) == "function" and not GoodreadsApi.__ss_retry_patched then
            GoodreadsApi.__ss_retry_patched = true
            GoodreadsApi.updateProgress = function(self, ...)
                self.__ss_no_csrf = nil
                local r = pack(orig_gr_update(self, ...))
                -- no token = nothing was posted, so trying again can't double it
                if r[1] == nil and self.__ss_no_csrf then
                    trace("Goodreads: progress update had no token, retrying once with a fresh one")
                    CACHE.csrf, CACHE.csrf_at = nil, 0
                    self.__ss_no_csrf = nil
                    r = pack(orig_gr_update(self, ...))
                    if r[1] == nil and self.__ss_no_csrf then missedNote("Goodreads") end
                end
                self.__ss_no_csrf = nil
                return unpack(r, 1, r.n)
            end
        end
    end

    local ok_sg, StoryGraphApi = pcall(require, "shelfsync/lib/storygraph/api")
    if ok_sg and type(StoryGraphApi) == "table" then
        keepRequests(StoryGraphApi)
        local orig_extract = StoryGraphApi.extract_csrf
        local orig_sg_update = StoryGraphApi.updatePage
        if type(orig_extract) == "function" and type(orig_sg_update) == "function"
                and not StoryGraphApi.__ss_retry_patched then
            StoryGraphApi.__ss_retry_patched = true
            StoryGraphApi.extract_csrf = function(self, html, ...)
                local c = orig_extract(self, html, ...)
                if self.__ss_in_update and (html == nil or c == nil) then self.__ss_no_csrf = true end
                return c
            end
            local function once(self, ...)
                self.__ss_no_csrf, self.__ss_in_update = nil, true
                local r = pack(pcall(orig_sg_update, self, ...))
                self.__ss_in_update = nil
                if not r[1] then
                    -- a cancelled page fetch leaves ShelfSync nothing to read
                    -- and it stops with an error; that's a missing token too
                    if self.__ss_no_csrf then return pack(nil) end
                    error(r[2], 0)
                end
                return pack(select(2, unpack(r, 1, r.n)))
            end
            StoryGraphApi.updatePage = function(self, ...)
                local r = once(self, ...)
                -- without a token StoryGraph only answers with its sign-in
                -- page and saves nothing, so trying again can't double it
                if r[1] == nil and self.__ss_no_csrf then
                    trace("StoryGraph: progress update had no token, retrying once with a fresh one")
                    self.last_csrf = nil
                    r = once(self, ...)
                    if r[1] == nil and self.__ss_no_csrf then missedNote("StoryGraph") end
                end
                self.__ss_no_csrf = nil
                return unpack(r, 1, r.n)
            end
        end
    end

    -- Tweaks settings + menu toggles ------------------------------------------
    local TWEAKS_FILE = DataStorage:getSettingsDir() .. "/shelfsync_tweaks.lua"
    local DEFAULTS = { relink_on_connect = true, auto_relogin = true } -- + the 1.14.0 quiet-open three below; everything else defaults OFF
    local function tweak(key)
        if not CACHE.tweaks then
            CACHE.tweaks = LuaSettings:open(TWEAKS_FILE).data or {}
        end
        local v = CACHE.tweaks[key]
        if v == nil then return DEFAULTS[key] == true end
        return v == true
    end
    local function setTweak(key, value)
        local t = LuaSettings:open(TWEAKS_FILE)
        t:saveSetting(key, value)
        t:flush()
        CACHE.tweaks = CACHE.tweaks or {}
        CACHE.tweaks[key] = value
    end

    local HIDDEN = {
        StoryGraph = "hide_storygraph",
        Goodreads = "hide_goodreads",
        Hardcover = "hide_hardcover",
        Fable = "hide_fable",
        Pagebound = "hide_pagebound",
        LibraryThing = "hide_librarything",
    }

    -- Quieter book open (1.14.0) -------------------------------------------
    -- 1) Ignore sticks: tapping Ignore on "This book is marked Read on X ...
    --    Mark it as Currently Reading?" isn't asked again for that book on that
    --    site while its status there stays the same.
    -- 2) Links survive removal: every link is also kept by the book's file
    --    fingerprint (partial MD5), so a book removed and downloaded again gets
    --    its links back at once (no search, no "Linked to" notes). Unlinking
    --    by hand forgets it.
    -- 3) One "Linked to" note: the autolinks of one book open become one note.
    -- Kept in shelfsync_tweaks_memory.lua (not the book's folder, which goes
    -- when a book is removed). On by default; each has its own toggle.
    local MEMORY_FILE = DataStorage:getSettingsDir() .. "/shelfsync_tweaks_memory.lua"
    local lfs = require("libs/libkoreader-lfs")
    local MEMORY_MAX = 500 -- remembered books, oldest dropped first
    local LINK_KEYS = { "book_id", "edition_id", "edition_format", "pages", "title", "link_method", "sync" }
    DEFAULTS.remember_ignore = true
    DEFAULTS.remember_links = true
    DEFAULTS.merge_linked = true

    local function memory()
        if not CACHE.memory then
            local d = LuaSettings:open(MEMORY_FILE).data or {}
            d.links = type(d.links) == "table" and d.links or {}
            d.ignored = type(d.ignored) == "table" and d.ignored or {}
            CACHE.memory = d
        end
        return CACHE.memory
    end
    local function saveMemory()
        local d = memory()
        local n, oldest, oldest_at = 0, nil, math.huge
        for fp, e in pairs(d.links) do
            n = n + 1
            local at = tonumber(e.at) or 0
            if at < oldest_at then oldest, oldest_at = fp, at end
        end
        if n > MEMORY_MAX and oldest then d.links[oldest] = nil end
        local s = LuaSettings:open(MEMORY_FILE)
        s:saveSetting("links", d.links)
        s:saveSetting("ignored", d.ignored)
        s:flush()
    end

    -- a book file's fingerprint: KOReader's partial MD5 (same as BookOrbit /
    -- KOSync use), cached per path + size for the session
    local function fingerprint(file)
        if type(file) ~= "string" then return nil end
        local size = lfs.attributes(file, "size")
        if not size then return nil end
        CACHE.fps = CACHE.fps or {}
        local k = file .. "\0" .. size
        if CACHE.fps[k] == nil then
            local ok, md5 = pcall(function() return require("util").partialMD5(file) end)
            CACHE.fps[k] = (ok and type(md5) == "string" and md5 ~= "") and md5 or false
        end
        return CACHE.fps[k] or nil
    end

    -- keep the open book's link for this site, if it isn't kept already
    -- (a book linked before 1.14.0, or another way)
    local function keepOpenLink(settings, ui)
        local file = ui and ui.document and ui.document.file
        local key = settings and settings.sidecar_key
        if not file or not key then return end
        local now = settings:readBookSettings(file) or {}
        if now.book_id == nil then return end
        local fp = fingerprint(file)
        if not fp then return end
        local d = memory()
        local e = d.links[fp]
        if e and e[key] and tostring(e[key].book_id) == tostring(now.book_id) then return end
        local keep = {}
        for _i, k in ipairs(LINK_KEYS) do keep[k] = now[k] end
        e = e or {}
        e[key] = keep
        e.at = os.time()
        d.links[fp] = e
        saveMemory()
    end

    local ok_bset, BaseSettings = pcall(require, "shelfsync/lib/common/base_settings")
    if ok_bset and type(BaseSettings) == "table" and type(BaseSettings.updateBookSetting) == "function"
            and not BaseSettings.__ss_memory_patched then
        BaseSettings.__ss_memory_patched = true
        local orig_update = BaseSettings.updateBookSetting
        BaseSettings.updateBookSetting = function(self, filename, config, ...)
            local ret = orig_update(self, filename, config, ...)
            if CACHE.restoring or not tweak("remember_links") then return ret end
            -- only a link or an unlink changes what's kept, not page counts
            if type(config) ~= "table" or (config.book_id == nil and type(config._delete) ~= "table") then
                return ret
            end
            local ok, err = pcall(function()
                local fp = fingerprint(filename)
                local key = self.sidecar_key
                if not fp or not key then return end
                local now = self:readBookSettings(filename) or {}
                local d = memory()
                local e = d.links[fp]
                if now.book_id ~= nil then
                    local keep = {}
                    for _i, k in ipairs(LINK_KEYS) do keep[k] = now[k] end
                    e = e or {}
                    e[key] = keep
                    e.at = os.time()
                    d.links[fp] = e
                elseif e and e[key] then
                    e[key] = nil -- unlinked by hand: forget it
                    if next(e) == "at" and next(e, "at") == nil then d.links[fp] = nil end
                else
                    return
                end
                saveMemory()
            end)
            if not ok then require("logger").warn("ShelfSync tweaks: remembering a link failed: " .. tostring(err)) end
            return ret
        end
    end

    local ok_bp, BaseProvider = pcall(require, "shelfsync/lib/common/base_provider")
    if ok_bp and type(BaseProvider) == "table" and not BaseProvider.__ss_quiet_patched then
        BaseProvider.__ss_quiet_patched = true
        -- 2) a book that was linked before (same file): its link comes back
        local orig_try = BaseProvider.tryAutolink
        if type(orig_try) == "function" then
            BaseProvider.tryAutolink = function(self, done, ...)
                if tweak("remember_links") and self.settings and not self.settings:bookLinked() then
                    local ok, restored = pcall(function()
                        local file = self.ui and self.ui.document and self.ui.document.file
                        local fp = fingerprint(file)
                        local e = fp and memory().links[fp]
                        local keep = e and self.settings.sidecar_key and e[self.settings.sidecar_key]
                        if type(keep) ~= "table" or keep.book_id == nil then return false end
                        local cfg = {}
                        for k, v in pairs(keep) do cfg[k] = v end
                        CACHE.restoring = true
                        self.settings:updateBookSetting(file, cfg)
                        CACHE.restoring = false
                        return self.settings:bookLinked()
                    end)
                    CACHE.restoring = false
                    if ok and restored then
                        trace(tostring(self.label) .. ": link restored for this book (removed and downloaded again)")
                        if done then done() end
                        return
                    elseif not ok then
                        require("logger").warn("ShelfSync tweaks: restoring a link failed: " .. tostring(restored))
                    end
                end
                return orig_try(self, done, ...)
            end
        end
        -- 3) one note for all the sites a book open linked to
        local orig_autolink = BaseProvider.autolinkBook
        if type(orig_autolink) == "function" then
            BaseProvider.autolinkBook = function(self, book, method, ...)
                if not tweak("merge_linked") or not book then return orig_autolink(self, book, method, ...) end
                local linked = self:linkBookWithMethod(book, method)
                if not linked then return end
                local p = CACHE.linked_note
                local title = tostring(book.title or "")
                if not p or p.title ~= title then
                    if p then UIManager:unschedule(p.fn) end
                    p = { title = title, sites = {} }
                    p.fn = function()
                        if CACHE.linked_note == p then CACHE.linked_note = nil end
                        local text = require("ffi/util").template(_("Linked to %1: %2"),
                            table.concat(p.sites, " · "), p.title)
                        styledNote(text, text)
                    end
                    CACHE.linked_note = p
                end
                p.sites[#p.sites + 1] = tostring(self.label)
                -- the other sites usually finish within a second or two
                UIManager:unschedule(p.fn)
                UIManager:scheduleIn(2, p.fn)
            end
        end
    end

    -- 1) Ignore sticks for that book and site, while its status there stays
    local function ignoreKey(engine, book_id)
        if book_id == nil then return nil end
        return tostring(engine.label) .. "|" .. tostring(book_id)
    end
    local function statusOf(engine)
        local st = engine.state and engine.state.book_status or {}
        return tostring(st.status_id or (st.shelf and ("shelf:" .. tostring(st.shelf))) or "none")
    end
    local ok_se2, SyncEngine2 = pcall(require, "shelfsync/lib/common/sync_engine")
    if ok_se2 and type(SyncEngine2) == "table" and type(SyncEngine2.warnStatusMismatch) == "function"
            and not SyncEngine2.__ss_ignore_patched then
        SyncEngine2.__ss_ignore_patched = true
        -- every book open: an already-linked book's links are kept too
        local orig_start = SyncEngine2.startReadCache
        if type(orig_start) == "function" then
            SyncEngine2.startReadCache = function(self, ...)
                if tweak("remember_links") and self.settings and self.ui then
                    local ok, err = pcall(keepOpenLink, self.settings, self.ui)
                    if not ok then require("logger").warn("ShelfSync tweaks: remembering a link failed: " .. tostring(err)) end
                end
                return orig_start(self, ...)
            end
        end
        local orig_warn = SyncEngine2.warnStatusMismatch
        SyncEngine2.warnStatusMismatch = function(self, filename, ...)
            if not tweak("remember_ignore") then return orig_warn(self, filename, ...) end
            local ok_id, book_id = pcall(self.settings.readBookSetting, self.settings, filename, "book_id")
            local key = ok_id and ignoreKey(self, book_id) or nil
            local status = statusOf(self)
            if key and memory().ignored[key] == status then
                if self.state then self.state.status_mismatch_warned = true end
                trace(tostring(self.label) .. ": status question skipped (Ignored before for this book)")
                return false
            end
            -- learn the Ignore tap of this one question
            local dm = self.dialog_manager
            local own = dm and rawget(dm, "confirm")
            local base = dm and dm.confirm
            if key and type(base) == "function" then
                dm.confirm = function(d, options, ...)
                    dm.confirm = own
                    if type(options) == "table" then
                        local orig_cancel = options.cancel_callback
                        options.cancel_callback = function(...)
                            local mem = memory()
                            mem.ignored[key] = status
                            pcall(saveMemory)
                            if orig_cancel then return orig_cancel(...) end
                        end
                        local orig_ok = options.ok_callback
                        options.ok_callback = function(...)
                            local mem = memory()
                            if mem.ignored[key] then mem.ignored[key] = nil; pcall(saveMemory) end
                            if orig_ok then return orig_ok(...) end
                        end
                    end
                    return base(d, options, ...)
                end
            end
            local ok, ret = pcall(orig_warn, self, filename, ...)
            if dm and rawget(dm, "confirm") ~= own then dm.confirm = own end -- not asked after all
            if not ok then error(ret, 0) end
            return ret
        end
    end

    -- ShelfSync's retry scheduler clears its retries on sleep (and when a
    -- book closes), but never records the retry it schedules, so the clear
    -- does nothing and a retry stays queued through sleep. Record each one
    -- here and cancel it for real when it clears.
    -- Only for ShelfSync before 1.8.3: 1.8.3 cancels each lookup itself and
    -- has no Scheduler.clear, so this block switches itself off there.
    local ok_sch, Scheduler = pcall(require, "shelfsync/lib/common/scheduler")
    if ok_sch and type(Scheduler) == "table" and type(Scheduler.withRetries) == "function"
            and type(Scheduler.clear) == "function" and not Scheduler.__ss_clear_patched then
        Scheduler.__ss_clear_patched = true
        local live = {}
        local orig_withRetries = Scheduler.withRetries
        Scheduler.withRetries = function(sched, limit, time_exponent, callback, success_callback, fail_callback)
            local token = {}
            local function forget() live[token] = nil end
            local cancel = orig_withRetries(sched, limit, time_exponent, callback,
                function(...)
                    forget()
                    if success_callback then return success_callback(...) end
                end,
                function(...)
                    forget()
                    if fail_callback then return fail_callback(...) end
                end)
            if type(cancel) ~= "function" then return cancel end
            live[token] = cancel
            return function(...)
                forget()
                return cancel(...)
            end
        end
        local orig_clear = Scheduler.clear
        Scheduler.clear = function(sched, ...)
            for token, cancel in pairs(live) do
                live[token] = nil
                pcall(cancel)
            end
            return orig_clear(sched, ...)
        end
    end

    -- Hidden providers: never active, and left out of the Providers menu
    local ok_se, SyncEngine = pcall(require, "shelfsync/lib/common/sync_engine")
    if ok_se and SyncEngine and not SyncEngine.__ss_hide_patched then
        SyncEngine.__ss_hide_patched = true
        -- Count sleeps, so an update that was running when the device went to
        -- sleep is abandoned after waking instead of carrying on with Wi-Fi off.
        local orig_onSuspend = SyncEngine.onSuspend
        if type(orig_onSuspend) == "function" then
            SyncEngine.onSuspend = function(self, ...)
                CACHE.sleep_gen = CACHE.sleep_gen + 1
                -- Quiet Sleep And Wake (1.16.0): which engines heard this sleep
                local qs = CACHE.quiet
                if qs and qs.holding then qs.engines[#qs.engines + 1] = self end
                if qs then qs.wait_turn = false end
                -- ShelfSync's wake look-up (2 s after waking) or a read-cache
                -- retry still waiting: never left to run through sleep, where
                -- it could turn Wi-Fi back on (seen Dec 7: "had to kill Wi-Fi").
                -- ShelfSync starts it again on the next wake.
                if type(self.startReadCache) == "function" then
                    UIManager:unschedule(self.startReadCache)
                end
                -- A merged "Linked to" note waiting: dropped (no timer through sleep)
                local ln = CACHE.linked_note
                if ln then
                    CACHE.linked_note = nil
                    UIManager:unschedule(ln.fn)
                end
                -- Link All Books: stops here (what it found stays to review)
                local la = CACHE.linkall
                if la and la.finish then pcall(la.finish, "sleep") end
                -- A "Retrying" pass waiting to run: don't leave it in the
                -- queue through sleep; finish that update on wake instead
                -- (it would have stopped there anyway, see shouldStop).
                local r = CACHE.retry
                if r then
                    CACHE.retry = nil
                    UIManager:unschedule(r.fn)
                    CACHE.after_wake[#CACHE.after_wake + 1] = r.done
                end
                -- Autolink retries after a connect: they'd find the device
                -- asleep anyway; the next connect schedules them again.
                for fn in pairs(CACHE.relink_timers) do
                    UIManager:unschedule(fn)
                    CACHE.relink_timers[fn] = nil
                end
                -- A sync still running ends here: stop its safety timeouts
                -- and wrap it up now (lease released, Wi-Fi bookkeeping
                -- cleared). Wi-Fi isn't switched off from here: sleep does
                -- that itself. Once, however many engines get the event.
                local fns = {}
                for fn in pairs(CACHE.guards) do fns[#fns + 1] = fn end
                CACHE.suspending = true
                for _i, fn in ipairs(fns) do
                    guardOff(fn)
                    local ok_g, err_g = pcall(fn)
                    if not ok_g then
                        require("logger").warn("ShelfSync tweaks: ending a sync for sleep failed: " .. tostring(err_g))
                    end
                end
                CACHE.suspending = false
                -- Syncs still waiting for Wi-Fi: stop waiting, give up now
                local waits = CACHE.net_waits
                CACHE.net_waits = {}
                for _t, stop in pairs(waits) do
                    local ok_w, err_w = pcall(stop)
                    if not ok_w then
                        require("logger").warn("ShelfSync tweaks: stopping a Wi-Fi wait for sleep failed: " .. tostring(err_w))
                    end
                end
                -- 1.16.1: Quiet Sleep And Wake's 5-page minimum applies to this
                -- call only (sleep), not to a book closing
                if qs then qs.in_suspend = true end
                local function after(...)
                    if qs then qs.in_suspend = false end
                    return ...
                end
                return after(orig_onSuspend(self, ...))
            end
        end
        local orig_onResume = SyncEngine.onResume
        if type(orig_onResume) == "function" then
            SyncEngine.onResume = function(self, ...)
                -- 1.16.2: a new wake (once for all engines): queued progress waits for a page turn
                local qs = CACHE.quiet
                if qs and not qs.wait_turn then
                    qs.wake_gen = (qs.wake_gen or 0) + 1
                    qs.wait_turn = true
                end
                local list = CACHE.after_wake
                if #list > 0 then
                    CACHE.after_wake = {}
                    for _i, d in ipairs(list) do
                        local ok_d, err_d = pcall(d)
                        if not ok_d then
                            require("logger").warn("ShelfSync tweaks: finishing an update after wake failed: " .. tostring(err_d))
                        end
                    end
                end
                return orig_onResume(self, ...)
            end
        end

        local orig_isActive = SyncEngine.isActive
        SyncEngine.isActive = function(self)
            -- Back-reference so an api can find ITS engine (per book/instance;
            -- no global map that could point at a closed book's engine)
            if self.api and self.api.__ss_engine ~= self then self.api.__ss_engine = self end
            local key = HIDDEN[self.label]
            if key and tweak(key) then return false end
            return orig_isActive(self)
        end
        -- onUpdateProgress doesn't check isActive, so ShelfSync's own
        -- "update all" would still push to a hidden provider with an old link
        local orig_onUpdateProgress = SyncEngine.onUpdateProgress
        SyncEngine.onUpdateProgress = function(self, completion_callback, ...)
            local key = HIDDEN[self.label]
            if key and tweak(key) then
                if completion_callback then completion_callback(nil, "hidden") end
                return
            end
            return orig_onUpdateProgress(self, completion_callback, ...)
        end

        -- Retry autolink when the network comes up. ShelfSync only restarts
        -- its startup work on connect if it never ran; an offline autolink
        -- counts as "ran", so without this the book stays unlinked until reopened.
        local orig_onNetworkConnected = SyncEngine.onNetworkConnected
        SyncEngine.onNetworkConnected = function(self, ...)
            if CACHE.ss_restore then UIManager:nextTick(completeShelfSyncRestore) end
            if not tweak("relink_on_connect") then
                return orig_onNetworkConnected(self, ...)
            end
            local already_started = self.state and self.state.read_cache_started
            local ret = orig_onNetworkConnected(self, ...)
            -- If ShelfSync just (re)started its own startup work, it autolinks itself
            if not already_started then return ret end

            local engine = self
            local doc = engine.ui and engine.ui.document
            if not doc then return ret end
            local file = doc.file
            local last = CACHE.relink[engine.label]
            if last and last.file == file and (os.time() - last.at) < RELINK_COOLDOWN then
                return ret
            end

            -- Mark the cooldown now, not when the timer fires: Wi-Fi flapping
            -- on and off would otherwise queue a retry per connect.
            CACHE.relink[engine.label] = { file = file, at = os.time() }

            local function stillOpen()
                return engine.ui and engine.ui.document and engine.ui.document.file == file
            end
            local function setting(name)
                local ok_s, v = pcall(engine.settings[name], engine.settings)
                return ok_s and v
            end

            -- Short delay: let the connection settle and ShelfSync's own
            -- on-connect work start first
            local relink_fn
            relink_fn = function()
                CACHE.relink_timers[relink_fn] = nil
                local NetworkMgr = require("ui/network/manager")
                if require("device").screen_saver_mode then return end
                if not NetworkMgr:isConnected() then return end
                if not stillOpen() then return end
                local ok_a, active = pcall(engine.isActive, engine)
                if not (ok_a and active) then return end
                if not tweak("relink_on_connect") then return end
                if setting("bookLinked") then return end
                if not setting("autolinkEnabled") then return end

                pcall(engine.settings.debugLog, engine.settings,
                    engine.label .. ": network connected, retrying autolink for unlinked book")
                local ok_t, err = pcall(engine.provider.tryAutolink, engine.provider, function()
                    -- The search takes seconds: the book may be closed by now
                    if not stillOpen() then return end
                    if setting("bookLinked") then
                        -- Linked now: restart ShelfSync's startup work so status
                        -- loading and progress tracking kick in as normal
                        engine.state.read_cache_started = false
                        pcall(engine.startReadCache, engine)
                    end
                end)
                if not ok_t then
                    require("logger").warn("ShelfSync tweaks: autolink retry failed for "
                        .. tostring(engine.label) .. ": " .. tostring(err))
                end
            end
            CACHE.relink_timers[relink_fn] = true -- cancelled on sleep
            UIManager:scheduleIn(RELINK_DELAY, relink_fn)
            return ret
        end
    end
    for label, key in pairs(HIDDEN) do
        local ok_m, Menu = pcall(require, "shelfsync/lib/" .. label:lower() .. "/menu")
        if ok_m and Menu and Menu.mainMenu and not Menu.__ss_hide_patched then
            Menu.__ss_hide_patched = true
            local orig_mainMenu = Menu.mainMenu
            Menu.mainMenu = function(self)
                if tweak(key) then return nil end -- table.insert(t, nil) is a no-op
                return orig_mainMenu(self)
            end
        end
    end

    -- Quiet Sleep And Wake (1.16.0, off) -------------------------------------
    -- With ShelfSync's "Sync only when a reading session ends", ShelfSync sends
    -- the final position when it hears the device is going to sleep. But
    -- KOReader turns Wi-Fi off *before* it tells plugins about sleep, so that
    -- update never had Wi-Fi: it was queued and sent after the next wake (the
    -- look-ups and sends that slowed every wake). With this on, sleep keeps
    -- Wi-Fi up for ShelfSync's send (sleep screen already showing), then turns
    -- it off as soon as the send is done, or after 5 s at most. Never turns
    -- Wi-Fi on; a send that doesn't finish stays queued, as before.
    do
        local Device = require("device")
        local NetworkMgr = require("ui/network/manager")
        local QUIET_MAX_S = 5
        local QUIET_STEP_S = 0.25
        if not CACHE.quiet then
            CACHE.quiet = { holding = false, waiting = false, held_off = false, engines = {} }
        end
        local QS = CACHE.quiet
        QS.tweak = tweak
        QS.trace = function(...)
            local t = package.loaded.shelfsync_tweaks_trace
            if type(t) == "function" then pcall(t, ...) end
        end
        -- 1.16.1 (TK): at sleep, under 5 pages since the last sync sends nothing; the
        -- pages add up for next time. A book closing still sends what changed.
        local QUIET_MIN_PAGES = 5
        local ok_seq, SE = pcall(require, "shelfsync/lib/common/sync_engine")
        if ok_seq and type(SE) == "table" and type(SE._sessionEndProgress) == "function"
                and not SE.__ss_quiet_min_patched then
            SE.__ss_quiet_min_patched = true
            local orig_sep = SE._sessionEndProgress
            SE._sessionEndProgress = function(self, ...)
                local value, update_type, book, filename = orig_sep(self, ...)
                if not value or not QS.in_suspend or not QS.tweak("quiet_sleep_wake") then
                    return value, update_type, book, filename
                end
                local ok, short = pcall(function()
                    local base
                    local synced = self.state.synced_progress
                    if synced and synced.update_type == update_type
                            and tostring(synced.book_id) == tostring(book.book_id)
                            and tostring(synced.edition_id) == tostring(book.edition_id) then
                        base = synced.value
                    end
                    local remote = self.provider:getRemoteProgress(self.state.book_status, update_type)
                    if type(remote) == "number" and (not base or remote > base) then base = remote end
                    if type(base) ~= "number" then return false end -- nothing to compare with: send
                    local need = QUIET_MIN_PAGES
                    if update_type == "percentage" then
                        local pages = self.ui.document:getPageCount()
                        if type(pages) ~= "number" or pages <= 0 then return false end
                        need = QUIET_MIN_PAGES / pages * 100
                    end
                    if value - base < need then
                        local pct = update_type == "percentage"
                        QS.trace(string.format("quiet sleep: %s: %s is less than %d pages past"
                            .. " the last sync (%s), not sent", tostring(self.label),
                            pct and (tostring(value) .. "%") or ("page " .. tostring(value)),
                            QUIET_MIN_PAGES, pct and (tostring(base) .. "%") or ("page " .. tostring(base))))
                        return true
                    end
                    return false
                end)
                if ok and short then return nil end
                return value, update_type, book, filename
            end
        end
        -- 1.16.2 (TK Dec 11: no risky Wi-Fi at sleep): while the sleep screen is up,
        -- ShelfSync may not turn Wi-Fi on (its "Enable wifi on demand" did, inside
        -- KOReader's sleep window; once the Kobo had to kill it to sleep). Wi-Fi
        -- already on: sends as before. Off: the progress stays queued.
        local ok_awq, AW = pcall(require, "shelfsync/lib/common/auto_wifi")
        if ok_awq and type(AW) == "table" and type(AW.withWifi) == "function"
                and not AW.__ss_quiet_patched then
            AW.__ss_quiet_patched = true
            local orig_with = AW.withWifi
            AW.withWifi = function(self, callback, ...)
                if QS.tweak("quiet_sleep_wake") and Device.screen_saver_mode then
                    local ok_on, on = pcall(NetworkMgr.isWifiOn, NetworkMgr)
                    if ok_on and not on then
                        QS.trace("quiet sleep: " .. tostring(self.label)
                            .. ": Wi-Fi is off, not turned on while going to sleep; kept queued")
                        local Tr = require("ui/trapper")
                        local function run() callback(false, nil) end
                        if Tr.isWrapped and Tr:isWrapped() then run() else Tr:wrap(run) end
                        return
                    end
                end
                return orig_with(self, callback, ...)
            end
        end
        -- What was queued at sleep goes out on the first page turn after waking (the
        -- Kobo fully awake, so ShelfSync may turn Wi-Fi on the usual way), not the
        -- moment Wi-Fi comes back on wake. Closing the book sends at once, as before.
        QS.wake_gen = QS.wake_gen or 0
        if ok_seq and type(SE) == "table" and not SE.__ss_quiet_wake_patched
                and type(SE.flushPendingUpdates) == "function"
                and type(SE.onPageUpdate) == "function" then
            SE.__ss_quiet_wake_patched = true
            local orig_flush = SE.flushPendingUpdates
            SE.flushPendingUpdates = function(self, done, ...)
                if QS.wait_turn and QS.tweak("quiet_sleep_wake") and self._ss_turn_gen ~= QS.wake_gen then
                    QS.trace("quiet sleep: " .. tostring(self.label)
                        .. ": queued progress waits for the first page turn")
                    if type(done) == "function" then return done() end
                    return
                end
                return orig_flush(self, done, ...)
            end
            local orig_page = SE.onPageUpdate
            SE.onPageUpdate = function(self, ...)
                if QS.wait_turn and self._ss_turn_gen ~= QS.wake_gen and QS.tweak("quiet_sleep_wake") then
                    self._ss_turn_gen = QS.wake_gen
                    local engine = self
                    UIManager:nextTick(function() pcall(engine.flushPendingUpdates, engine) end)
                end
                return orig_page(self, ...)
            end
            if type(SE.onDocumentClose) == "function" then
                local orig_close = SE.onDocumentClose
                SE.onDocumentClose = function(self, ...)
                    self._ss_turn_gen = QS.wake_gen -- closing the book always sends
                    return orig_close(self, ...)
                end
            end
        end
        if not Device.__ss_quiet_patched and type(Device.onPowerEvent) == "function"
                and type(NetworkMgr.disableWifi) == "function" then
            Device.__ss_quiet_patched = true
            local orig_disable = NetworkMgr.disableWifi
            NetworkMgr.disableWifi = function(nm, ...)
                if QS.holding then
                    QS.held_off = true
                    return
                end
                return orig_disable(nm, ...)
            end
            local function sessionEndOn(engine)
                local ok, on = pcall(function() return engine.settings:syncOnSessionEnd() end)
                return ok and on == true
            end
            -- Does this engine still have the book's final position to send?
            local function stillPending(engine)
                local ok, pending = pcall(function()
                    if not (engine.ui and engine.ui.document) then return false end
                    local file = engine.ui.document.file
                    local book = engine:_syncedBook(file)
                    local queued = book and engine.settings.pending_updates:get(file, book)
                    return queued ~= nil and queued.progress ~= nil
                end)
                return ok and pending == true
            end
            local function finish(why)
                if QS.step then UIManager:unschedule(QS.step) end
                QS.step = nil
                QS.waiting = false
                QS.engines = {}
                -- Woke up meanwhile: leave Wi-Fi as it is
                if not Device.screen_saver_mode then
                    QS.trace("quiet sleep: woke during the wait, Wi-Fi left on (" .. why .. ")")
                    return
                end
                QS.trace("quiet sleep: Wi-Fi off (" .. why .. ")")
                if NetworkMgr:isWifiOn() then
                    local ok, err = pcall(orig_disable, NetworkMgr)
                    if not ok then
                        require("logger").warn("ShelfSync tweaks: turning Wi-Fi off for sleep failed: "
                            .. tostring(err))
                    end
                end
            end
            local function startWait()
                QS.waiting = true
                local t0 = os.time()
                local elapsed = 0
                QS.step = function()
                    -- 1.16.2: real time (timer steps run late while the device is busy)
                    elapsed = os.difftime(os.time(), t0)
                    local left = 0
                    for _i, e in ipairs(QS.engines) do
                        if stillPending(e) then left = left + 1 end
                    end
                    if left == 0 then return finish("sent in about " .. elapsed .. " s") end
                    if not Device.screen_saver_mode then return finish("woke") end
                    if elapsed >= QUIET_MAX_S then
                        return finish("gave up after " .. QUIET_MAX_S .. " s, kept queued")
                    end
                    UIManager:scheduleIn(QUIET_STEP_S, QS.step)
                end
                UIManager:scheduleIn(QUIET_STEP_S, QS.step)
            end
            local function ready()
                if not QS.tweak("quiet_sleep_wake") or QS.waiting then return false end
                local RUI = package.loaded["apps/reader/readerui"]
                if not (RUI and RUI.instance and RUI.instance.document) then return false end
                local ok, conn = pcall(NetworkMgr.isConnected, NetworkMgr)
                return ok and conn == true
            end
            local orig_power = Device.onPowerEvent
            Device.onPowerEvent = function(dev, ev, ...)
                local hold = (ev == "Power" or ev == "Suspend") and not dev.screen_saver_mode and ready()
                if not hold then return orig_power(dev, ev, ...) end
                QS.holding, QS.held_off, QS.engines = true, false, {}
                local r = pack(pcall(orig_power, dev, ev, ...))
                QS.holding = false
                if QS.held_off then
                    -- Only engines with session-end sync have a send to wait for
                    local list = {}
                    for _i, e in ipairs(QS.engines) do
                        if sessionEndOn(e) and stillPending(e) then list[#list + 1] = e end
                    end
                    QS.engines = list
                    if #list > 0 then
                        QS.trace("quiet sleep: holding Wi-Fi for " .. #list .. " ShelfSync send(s)")
                        startWait()
                    else
                        finish("nothing to send")
                    end
                end
                if not r[1] then error(r[2], 0) end
                return unpack(r, 2, r.n)
            end
        end
    end

    -- Toggles in ShelfSync > Settings, just above "Verbose logging"
    local ok_cm, CommonMenu = pcall(require, "shelfsync/lib/common/menu")
    if ok_cm and CommonMenu and not CommonMenu.__ss_tweaks_patched then
        CommonMenu.__ss_tweaks_patched = true
        local function toggle(text, key, help)
            return {
                text = text,
                checked_func = function() return tweak(key) end,
                callback = function() setTweak(key, not tweak(key)) end,
                hold_callback = function() notify(help) end,
            }
        end
        -- Quiet Sleep And Wake: in ShelfSync's own Progress tracking settings,
        -- right under "Sync only when a reading session ends" (TK, m71)
        local orig_tracking = CommonMenu.getTrackingSubMenuItems
        if type(orig_tracking) == "function" then
            CommonMenu.getTrackingSubMenuItems = function(self, ...)
                local items = orig_tracking(self, ...)
                if type(items) ~= "table" then return items end
                local at
                for i, item in ipairs(items) do
                    if item.text == _("Sync only when a reading session ends") then at = i; break end
                end
                if not at then return items end
                local session_item = items[at]
                local quiet = toggle(_("Quiet Sleep And Wake"), "quiet_sleep_wake",
                    _("Going to sleep never turns Wi-Fi on for ShelfSync (the one risky "
                        .. "moment). If Wi-Fi is already on, your progress is sent as the Kobo goes to "
                        .. "sleep (it waits up to 5 seconds). If it's off, your progress stays queued and "
                        .. "goes out on your first page turn after waking, once the Kobo is fully awake. "
                        .. "Closing the book always sends right away.\n\nUnder 5 pages since the last "
                        .. "sync, nothing is sent at sleep; the pages add up for next time.\n\nWorks with "
                        .. "\"Sync only when a reading session ends\". Added by the ShelfSync Tweaks "
                        .. "patch."))
                quiet.enabled_func = function()
                    local ok, on = pcall(function() return self.settings:syncOnSessionEnd() end)
                    return ok and on == true
                end
                -- The separator moves below the new row
                quiet.separator = session_item.separator
                session_item.separator = nil
                table.insert(items, at + 1, quiet)
                return items
            end
        end
        local orig_getSubMenuItems = CommonMenu.getSubMenuItems
        CommonMenu.getSubMenuItems = function(self)
            local items = orig_getSubMenuItems(self)
            local idx = #items + 1
            for i, item in ipairs(items) do
                if item.text == _("Verbose logging") then idx = i; break end
            end
            -- One "Tweaks" row: ShelfSync's own settings stay as they are
            local sign_in = toggle(_("Auto Re-login When Session Expires"), "auto_relogin",
                    _("When a Goodreads or StoryGraph session expires and you've saved your login, it signs in again automatically (once per 30 min) and sends your progress again. Goodreads may still ask for a verification code."))
            sign_in.separator = true
            local remember_ignore = toggle(_("Remember Ignore"), "remember_ignore",
                _("Tap Ignore on \"This book is marked Read on … Mark it as Currently Reading?\" and that site doesn't ask again for that book while its status there stays the same. Mark as Reading forgets it."))
            remember_ignore.separator = true
            local tweaks_items = {
                sign_in,
                toggle(_("Retry Autolink When Wi-Fi Connects"), "relink_on_connect",
                    _("If you open a book with Wi-Fi off, autolink can't reach the internet and the book stays unlinked. With this on, it tries again when Wi-Fi connects.")),
                toggle(_("Remember Links"), "remember_links",
                    _("Links are also kept by the book file itself, so a book you remove and download again gets its links back at once: no search, no \"Linked to\" notes. Unlinking a book by hand forgets it.")),
                toggle(_("One \"Linked To\" Note"), "merge_linked",
                    _("When opening a book links it to several sites, one note names them all (\"Linked to StoryGraph · Hardcover · Goodreads: …\") instead of one per site.")),
                remember_ignore,
                {
                    text = _("Hide Providers"),
                    sub_item_table = {
                        toggle(_("Fable"), "hide_fable",
                            _("Remove Fable from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                        toggle(_("Hardcover"), "hide_hardcover",
                            _("Remove Hardcover from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                        toggle(_("Goodreads"), "hide_goodreads",
                            _("Remove Goodreads from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                        toggle(_("Pagebound"), "hide_pagebound",
                            _("Remove Pagebound from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                        toggle(_("StoryGraph"), "hide_storygraph",
                            _("Remove StoryGraph from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                        toggle(_("LibraryThing"), "hide_librarything",
                            _("Remove LibraryThing from the Providers menu and stop it from syncing. Reopen the book or file browser to update the menu.")),
                    },
                },
            }
            if idx > 1 then items[idx - 1].separator = true end
            table.insert(items, idx, {
                text = _("Tweaks"),
                help_text = _("Settings added by the ShelfSync tweaks patch."),
                sub_item_table = tweaks_items,
                separator = true,
            })
            return items
        end
    end

    -- Link & Update hub ------------------------------------------------------
    local ok_pv, PROVIDERS = pcall(require, "shelfsync/lib/common/constants/providers")

    local function activeEngines(app)
        local list = {}
        if not ok_pv or not app or not app.engines then return list end
        for _i, p in ipairs(PROVIDERS) do
            local e = app.engines[p.key]
            if e and e.menu and e.menu.getSubMenuItems then
                local ok, active = pcall(e.isActive, e)
                if ok and active then list[#list + 1] = { label = p.label, engine = e } end
            end
        end
        table.sort(list, function(a, b) return a.label < b.label end)
        return list
    end

    local function itemText(item)
        if type(item) ~= "table" then return "" end
        if item.text then return item.text end
        if item.text_func then
            local ok, t = pcall(item.text_func)
            if ok and type(t) == "string" then return t end
        end
        return ""
    end

    -- Fresh copies of a provider's book-view items (the provider's own menu
    -- builds its own separate copies, so nothing there is modified).
    local function providerItems(entry)
        local ok, items = pcall(entry.engine.menu.getSubMenuItems, entry.engine.menu, true)
        return ok and type(items) == "table" and items or {}
    end

    local function placeholder(text)
        return { { text = text, enabled_func = function() return false end } }
    end

    local function hubLinkItems(app)
        if not (app.ui and app.ui.document) then return placeholder(_("Open A Book First")) end
        local out = {}
        for _i, entry in ipairs(activeEngines(app)) do
            local found = false
            for _j, item in ipairs(providerItems(entry)) do
                local t = itemText(item)
                if t:find("^Link book") or t:find("^Linked book") then
                    local orig = item.text_func
                    local label = entry.label
                    item.text = nil
                    item.text_func = function()
                        return label .. ": " .. (orig and orig() or t)
                    end
                    item.separator = nil
                    out[#out + 1] = item
                    found = true
                    break
                end
            end
            if not found then
                require("logger").warn("ShelfSync tweaks: no Link book item found for "
                    .. entry.label .. " -- ShelfSync wording changed?")
            end
        end
        if #out == 0 then return placeholder(_("No Enabled Providers")) end
        return out
    end

    local function hubStatusItems(app)
        if not (app.ui and app.ui.document) then return placeholder(_("Open A Book First")) end
        local out = {}
        for _i, entry in ipairs(activeEngines(app)) do
            local found = false
            for _j, item in ipairs(providerItems(entry)) do
                if itemText(item) == _("Update status") then
                    out[#out + 1] = {
                        text = entry.label,
                        enabled_func = item.enabled_func,
                        sub_item_table = item.sub_item_table,
                        sub_item_table_func = item.sub_item_table_func,
                        callback = item.callback,
                    }
                    found = true
                    break
                end
            end
            if not found then
                require("logger").warn("ShelfSync tweaks: no Update status item found for "
                    .. entry.label .. " -- ShelfSync wording changed?")
            end
        end
        if #out == 0 then return placeholder(_("No Enabled Providers")) end
        return out
    end

    local function updateAllEnabled(app, done, gen)
        done = done or function() end
        gen = gen or CACHE.sleep_gen
        if not (app.ui and app.ui.document) then
            styledNote(_("Can't update progress — no book is open"), _("No book open"), { warn = true })
            return done()
        end
        local file = app.ui.document.file
        local function stillOpen()
            return app.ui and app.ui.document and app.ui.document.file == file
        end
        local linked, unlinked, unlinked_entries = {}, {}, {}
        local has_linked_provider = false
        for _i, entry in ipairs(activeEngines(app)) do
            local ok, is_linked = pcall(entry.engine.settings.bookLinked, entry.engine.settings)
            if ok and is_linked then
                has_linked_provider = true
                -- Providers with no reading progress (LibraryThing) have
                -- nothing to sync: skip, mirroring upstream's own update-all.
                local prov = entry.engine.provider
                if not prov or prov.tracks_progress ~= false then
                    linked[#linked + 1] = entry
                end
            else
                unlinked[#unlinked + 1] = entry.label
                unlinked_entries[#unlinked_entries + 1] = entry
            end
        end
        local function names(list)
            local out = {}
            for _i, e in ipairs(list) do out[#out + 1] = e.label or e end
            return table.concat(out, ", ")
        end
        -- Autolink can finish while the update runs (it did, on a first open):
        -- only report providers that are still unlinked when the note shows.
        -- ShelfSync sends progress itself right after it links a book.
        local function stillUnlinked()
            local out = {}
            for _i, e in ipairs(unlinked_entries) do
                local ok_l, l = pcall(e.engine.settings.bookLinked, e.engine.settings)
                if not (ok_l and l) then out[#out + 1] = e.label end
            end
            return out
        end

        if #linked == 0 then
            -- Linked, but only to providers with no reading progress
            -- (LibraryThing): nothing to sync, quietly done -- like
            -- upstream's own update-all.
            if has_linked_provider and #unlinked == 0 then return done() end
            if #unlinked == 0 then
                styledNote(_("No enabled providers"), _("No providers"), { warn = true })
            else
                styledNote(_("Not linked: ") .. table.concat(unlinked, ", ")
                    .. _(" · use Link & Update > Link book"), _("Book not linked"), { warn = true })
            end
            return done()
        end

        styledNote(_("Syncing progress · ") .. names(linked), _("Syncing progress"), { timeout = 3 })

        -- One pass over `list`. Provider popups are suppressed (ShelfSync
        -- 1.5.0+); results are collected and shown as one note at the end.
        -- Stop (quietly) if the device went to sleep or the book was closed:
        -- the rest would fail or, worse, turn Wi-Fi back on under the sleep
        -- screen. ShelfSync keeps unsent progress and sends it later.
        local function shouldStop()
            return require("device").screen_saver_mode or CACHE.sleep_gen ~= gen or not stillOpen()
        end

        local function runPass(list, on_finished)
            local ok_list, failed = {}, {}
            local function step(i)
                local entry = list[i]
                if not entry then return on_finished(ok_list, failed) end
                if shouldStop() then return on_finished(ok_list, failed, true) end
                local advanced = false
                local function record(result, reason)
                    if advanced then return end
                    advanced = true
                    if result then
                        ok_list[#ok_list + 1] = entry
                    else
                        failed[#failed + 1] = { entry = entry, reason = reason }
                    end
                    step(i + 1)
                end
                local ok, err = pcall(entry.engine.onUpdateProgress, entry.engine, record, true, true)
                -- A provider throwing an error must not stop the others
                if not ok and not advanced then
                    require("logger").warn("ShelfSync tweaks: " .. entry.label
                        .. " progress update threw: " .. tostring(err))
                    record(nil, _("unexpected error"))
                end
            end
            step(1)
        end

        local function summary(synced, failed)
            local still = stillUnlinked()
            local not_linked = #still > 0 and (_(" · Not linked: ") .. table.concat(still, ", ")) or ""
            if #failed == 0 then
                styledNote(_("Progress synced · ") .. names(synced) .. not_linked,
                    _("Progress synced"), { warn = #still > 0, timeout = #still > 0 and 4 or 2 })
                return
            end
            local parts = {}
            for _i, f in ipairs(failed) do
                parts[#parts + 1] = f.entry.label .. (f.reason and (": " .. tostring(f.reason)) or "")
            end
            local text = (#synced > 0 and (_("Synced ") .. names(synced) .. " · ") or "")
                .. _("Failed: ") .. table.concat(parts, "; ") .. not_linked
            local fail_names = {}
            for _i, f in ipairs(failed) do fail_names[#fail_names + 1] = f.entry.label end
            styledNote(text, table.concat(fail_names, ", ") .. _(" sync failed"), { warn = true })
        end

        runPass(linked, function(synced, failed, stopped)
            if stopped then return done() end
            if #failed == 0 then
                summary(synced, failed)
                return done()
            end
            -- One automatic retry, only for providers that failed
            local retry = {}
            for _i, f in ipairs(failed) do retry[#retry + 1] = f.entry end
            if shouldStop() then return done() end
            styledNote(_("Retrying · ") .. names(retry), _("Retrying"), { timeout = 2 })
            local retry_fn
            retry_fn = function()
                if CACHE.retry and CACHE.retry.fn == retry_fn then CACHE.retry = nil end
                -- Asleep, or book closed (or another opened) in the meantime:
                -- no retry, no stale "failed" note.
                if shouldStop() then return done() end
                runPass(retry, function(synced2, failed2, stopped2)
                    if stopped2 then return done() end
                    for _i, e in ipairs(synced2) do synced[#synced + 1] = e end
                    summary(synced, failed2)
                    done()
                end)
            end
            -- (cancelled on sleep; see SyncEngine.onSuspend above)
            CACHE.retry = { fn = retry_fn, done = done }
            UIManager:scheduleIn(RETRY_DELAY, retry_fn)
        end)
    end

    -- Turn Wi-Fi on and wait for a real connection before running `run(done)`.
    -- If we switched Wi-Fi on and `restore_after` is set, switch it back off
    -- once `done` is called (saves battery, same as ShelfSync's auto-wifi).
    -- Wi-Fi this patch turned on is shared: if a second update starts while
    -- the first is still running, Wi-Fi goes off when the LAST one is done.
    local function releaseNetwork()
        CACHE.net_users = math.max(0, CACHE.net_users - 1)
        if CACHE.net_users == 0 and CACHE.net_ours then
            CACHE.net_ours = false
            -- going to sleep: the device turns Wi-Fi off itself
            if CACHE.suspending then return end
            local NetworkMgr = require("ui/network/manager")
            NetworkMgr:turnOffWifi(function()
                NetworkMgr.wifi_was_on = false
                G_reader_settings:saveSetting("wifi_was_on", false)
            end)
        end
    end

    -- When ShelfSync's own "Wi-Fi on demand" turned Wi-Fi on (e.g. to load
    -- the book on open), it switches it off as soon as ITS work is done --
    -- which can be in the middle of our update. Hold one of its Wi-Fi leases
    -- for the length of the update so it waits for us too. Returns a release
    -- function, or nil when ShelfSync doesn't own the connection.
    local function holdShelfSyncWifi(app)
        if not (app and app.engines) then return nil end
        -- Must be called from the main loop, not from inside a coroutine
        local cur, is_main = coroutine.running()
        if cur and not is_main then return nil end
        for _k, e in pairs(app.engines) do
            local w = e.wifi
            if type(w) == "table" and type(w.withWifi) == "function"
                    and type(w.turnedWifiOn) == "function" then
                local ok_t, owns = pcall(w.turnedWifiOn, w)
                if not (ok_t and owns) then return nil end
                local held, released = nil, false
                local ok_w = pcall(w.withWifi, w, function()
                    -- Runs in its own coroutine (Trapper), now or -- if
                    -- ShelfSync's connect is still pending -- once it's up.
                    -- Parking it here keeps the lease until we resume it.
                    if released then return end
                    local co, is_main_co = coroutine.running()
                    if co and not is_main_co then
                        held = co
                        coroutine.yield()
                    end
                end)
                if not ok_w then return nil end
                return function()
                    released = true
                    if held and coroutine.status(held) == "suspended" then
                        local ok_r, err = coroutine.resume(held)
                        if not ok_r then
                            require("logger").warn("ShelfSync tweaks: releasing Wi-Fi lease failed: " .. tostring(err))
                        end
                    end
                end
            end
        end
        return nil
    end

    local function withNetwork(run, restore_after, app, on_abort)
        local NetworkMgr = require("ui/network/manager")
        local finished = false
        local release_lease
        -- Timers this call waits on (poll, settle, DNS wait, join wait), so
        -- they can be stopped together: when the run starts, when it's done,
        -- or when the device goes to sleep (see SyncEngine.onSuspend).
        local waits, token = {}, {}
        local function later(delay, fn)
            waits[#waits + 1] = fn
            UIManager:scheduleIn(delay, fn)
        end
        local function stopWaiting()
            CACHE.net_waits[token] = nil
            for _i, fn in ipairs(waits) do UIManager:unschedule(fn) end
            waits = {}
        end
        local function finish()
            if finished then return end -- runs once: normal finish OR safety timeout
            finished = true
            stopWaiting()
            -- the safety-net timer has nothing left to do: don't leave it
            -- waiting (it would sit in the queue, through sleep, for 2 min)
            guardOff(finish)
            if release_lease then release_lease(); release_lease = nil end
            if restore_after then releaseNetwork() end
        end
        if NetworkMgr:isConnected() then
            if restore_after then
                CACHE.net_users = CACHE.net_users + 1
                release_lease = holdShelfSyncWifi(app)
            end
            completeShelfSyncRestore()
            if restore_after then
                -- Joining Wi-Fi we (or ShelfSync) turned on: same safety net,
                -- so neither can be kept on forever
                if CACHE.net_ours or release_lease then
                    guardIn(WIFI_SAFETY_TIMEOUT, finish)
                end
            end
            return run(finish)
        end
        if G_reader_settings:isTrue("airplanemode") then
            styledNote(_("Airplane mode is on · turn it off to sync"), _("Airplane mode on"), { warn = true })
            if on_abort then on_abort() end
            return
        end
        local was_on = NetworkMgr:isWifiOn()
        if restore_after then
            CACHE.net_users = CACHE.net_users + 1
            if not was_on then CACHE.net_ours = true end
        end
        local started_run = false
        -- Asleep before the run started: give up now (Wi-Fi's already going
        -- off for sleep, so it isn't switched off again here).
        CACHE.net_waits[token] = function()
            stopWaiting()
            if started_run then return end
            started_run = true
            CACHE.net_ours = false
            finish()
            if on_abort then on_abort() end
        end
        local function go()
            if started_run then return end
            started_run = true
            stopWaiting()
            -- A ShelfSync restore orphaned by this connect would otherwise
            -- time out mid-update and switch Wi-Fi off; finish it and hold a
            -- lease on it like in the already-connected case.
            if restore_after and not release_lease then
                release_lease = holdShelfSyncWifi(app)
            end
            completeShelfSyncRestore()
            -- Safety net: if a provider never reports back (error, cancelled
            -- request), don't leave Wi-Fi on draining the battery.
            if restore_after and (CACHE.net_ours or release_lease) then
                guardIn(WIFI_SAFETY_TIMEOUT, finish)
            end
            run(finish)
        end
        -- "Connected" only means there's an IP; DNS/routing can lag a few
        -- seconds, and requests sent in that gap fail. Settle, then wait
        -- until hostnames resolve (or give up waiting and try anyway).
        local function waitOnline(deadline)
            local ok, online = pcall(NetworkMgr.isOnline, NetworkMgr)
            if (ok and online) or os.time() >= deadline then return go() end
            later(1, function() waitOnline(deadline) end)
        end
        local connect_started = os.time()
        local saw_radio_on = was_on
        local function poll()
            if started_run then return end
            if NetworkMgr:isConnected() then
                later(WIFI_SETTLE, function()
                    waitOnline(os.time() + WIFI_ONLINE_WAIT)
                end)
                return
            end
            -- Connect cancelled (banner / popup tapped): the radio went off
            -- again, or never came on and nothing is connecting any more.
            -- Stop now so the next press isn't blocked by "Already syncing".
            if NetworkMgr:isWifiOn() then
                saw_radio_on = true
            elseif saw_radio_on or (not NetworkMgr.pending_connection
                    and os.time() - connect_started >= 2) then
                started_run = true
                finish()
                if on_abort then on_abort() end
                return
            end
            if os.time() - connect_started >= WIFI_CONNECT_TIMEOUT then
                -- Network Tweaks shows its own failure banner
                if not NetworkMgr.__network_tweaks then
                    styledNote(_("Couldn't connect to Wi-Fi"), _("Wi-Fi failed"), { warn = true })
                end
                started_run = true
                finish()
                if on_abort then on_abort() end
                return
            end
            later(1, poll)
        end
        -- Callback not relied on: a connect already in progress (or a
        -- background connect from Network Tweaks) may never call it.
        if was_on then
            -- Radio already on but not connected: something is already
            -- connecting (ShelfSync's on-demand Wi-Fi, the reconnect after
            -- waking). Asking again here gets KOReader's blocking "Connecting
            -- to Wi-Fi…" popup instead of the usual banner, so just wait for
            -- it, with a note in the same style. Only if it's still not
            -- connected after a while, ask KOReader to connect.
            styledNote(_("Connecting to Wi-Fi…"), _("Connecting Wi-Fi"), { timeout = 3 })
            later(WIFI_JOIN_WAIT, function()
                if started_run or NetworkMgr:isConnected() then return end
                NetworkMgr:turnOnWifiAndWaitForConnection(function() end)
            end)
        else
            NetworkMgr:turnOnWifiAndWaitForConnection(function() end)
        end
        later(1, poll)
    end

    LinkAll.D.notify = notify
    LinkAll.D.withNetwork = withNetwork
    local function engineActive(e)
        local ok, active = pcall(e.isActive, e)
        return ok and active
    end
    -- 1.13.1: ShelfSync: Link This Book / Link All Books in Bookshelf's book menu
    -- (and the file browser's long-press menu)
    pcall(LinkAll.registerCards, CACHE, engineActive)
    local function hubRootItems(app)
        return {
            {
                text = _("Link Book"),
                sub_item_table_func = function() return hubLinkItems(app) end,
            },
            {
                text = _("Update Status"),
                sub_item_table_func = function() return hubStatusItems(app) end,
            },
            {
                text = _("Link All Books"),
                help_text = _("Link every unlinked book to Goodreads, Hardcover or StoryGraph at once. Nothing changes on the site."),
                sub_item_table_func = function() return LinkAll.menuItems(app, CACHE, engineActive) end,
            },
        }
    end

    -- Standalone menu for gesture shortcuts (same widget KOReader's own menu uses)
    local showHub
    LinkAll.D.showHub = function(items) return showHub(items) end
    function showHub(items)
        local CenterContainer = require("ui/widget/container/centercontainer")
        local TouchMenu = require("ui/widget/touchmenu")
        local Screen = require("device").screen
        local container = CenterContainer:new{
            covers_header = true,
            ignore = "height",
            dimen = Screen:getSize(),
        }
        items.icon = "appbar.tools"
        local menu = TouchMenu:new{
            width = Screen:getWidth(),
            tab_item_table = { items },
            show_parent = container,
        }
        menu.close_callback = function() UIManager:close(container) end
        container[1] = menu
        UIManager:show(container)
    end

    if plugin and not plugin.__ss_hub_patched then
        plugin.__ss_hub_patched = true

        local orig_addToMainMenu = plugin.addToMainMenu
        plugin.addToMainMenu = function(self, menu_items)
            orig_addToMainMenu(self, menu_items)
            local root = menu_items.shelfsync and menu_items.shelfsync.sub_item_table
            if type(root) ~= "table" then return end
            local idx = 1
            for i, item in ipairs(root) do
                if item.text == _("Providers") then idx = i + 1; break end
            end
            local app = self
            table.insert(root, idx, {
                text = _("Link & Update"),
                sub_item_table_func = function() return hubRootItems(app) end,
            })
        end

        -- Menus need the network for searches / status lookups, so connect first
        -- (Wi-Fi is left on while you use them).
        function plugin:onShelfSyncHub()
            local app = self
            withNetwork(function() showHub(hubRootItems(app)) end, false); return true
        end
        function plugin:onShelfSyncHubLink()
            local app = self
            withNetwork(function() showHub(hubLinkItems(app)) end, false); return true
        end
        function plugin:onShelfSyncHubStatus()
            local app = self
            withNetwork(function() showHub(hubStatusItems(app)) end, false); return true
        end
        -- One update at a time: a second press while one is still running
        -- (connecting, syncing or retrying) used to start a parallel run whose
        -- requests collided with the first, failing providers that had synced.
        -- BookOrbit chain step (Sync All) --------------------------------
        -- After ShelfSync syncs the current book, BookOrbit syncs that same
        -- book, then Wi-Fi goes off. BookOrbit absent = ShelfSync-only,
        -- unchanged (no step, no note, no behavior change).
        -- The RUNNING BookOrbit instance, not the plugin class: ReaderUI
        -- registers the instance under its plugin name, and PluginLoader
        -- keeps instances in loaded_plugins. enabled_plugins holds only
        -- the class table (settings/ui nil there) — looking that up made
        -- 1.11.16 skip BookOrbit as "not logged in" every time. No class
        -- fallback: no instance means ShelfSync-only, not a bogus skip.
        local function bookorbitPlugin(app)
            if app and app.ui and type(app.ui["bookorbit"]) == "table" then
                return app.ui["bookorbit"]
            end
            local ok_pl, Loader = pcall(require, "pluginloader")
            if ok_pl and type(Loader) == "table" and type(Loader.loaded_plugins) == "table" then
                local inst = Loader.loaded_plugins["bookorbit"]
                if type(inst) == "table" then return inst end
            end
            return nil
        end

        -- Runs BookOrbit's same-book sync, then done(). Always resolves:
        -- skipped (short note) when BookOrbit can't start, 60 s timeout as
        -- backstop when it never reports back. BookOrbit's own on_done
        -- doesn't fire on its early returns (not logged in, no book open,
        -- capture failed) or if its job is dropped by its coordinator, so
        -- those three are pre-checked here instead of waited on.
        local function runBookOrbitStep(app, done, gen)
            local plugin = bookorbitPlugin(app)
            if not plugin then return done() end -- not installed: ShelfSync-only
            -- Run died to sleep, or the book closed: resolve quietly, no notes
            if CACHE.sleep_gen ~= gen then return done() end
            if not (app.ui and app.ui.document) then return done() end
            local function skip(reason)
                styledNote(reason, _("BookOrbit skipped"), { timeout = 2 })
                return done()
            end
            if type(plugin.isLoggedIn) ~= "function" then return done() end
            local ok_login, logged_in = pcall(plugin.isLoggedIn, plugin)
            if not (ok_login and logged_in) then
                return skip(_("BookOrbit skipped: not logged in"))
            end
            local BookSync = package.loaded["bookorbit_book_sync"]
            if type(BookSync) ~= "table" then
                local ok_bs, loaded = pcall(require, "bookorbit_book_sync")
                if ok_bs and type(loaded) == "table" then BookSync = loaded end
            end
            if type(BookSync) ~= "table" or type(BookSync.capture) ~= "function" then
                return skip(_("BookOrbit skipped: can't read this book"))
            end
            local ok_cap, snap = pcall(BookSync.capture, plugin)
            if not (ok_cap and snap) then
                return skip(_("BookOrbit skipped: can't read this book"))
            end
            -- done() (withNetwork's finish) is once-only, so a late on_done
            -- after the timeout is safe.
            local resolved = false
            local timeout_fn
            local function resolve()
                if resolved then return end
                resolved = true
                if timeout_fn then guardOff(timeout_fn) end
                return done()
            end
            timeout_fn = function() resolve() end
            guardIn(BOOKORBIT_TIMEOUT, timeout_fn)
            local ok_call = pcall(plugin.onBookOrbitSyncBook, plugin, {
                quiet = true, -- BookOrbit's own toasts off; the chain reports
                on_done = function(err)
                    if err then
                        styledNote(_("BookOrbit sync failed"), _("BookOrbit failed"), { warn = true })
                    else
                        styledNote(_("BookOrbit synced"), _("BookOrbit synced"), { timeout = 2 })
                    end
                    resolve()
                end,
            })
            if not ok_call then resolve() end -- calling it raised: don't hang
        end

        local function updateAllOnce(app)
            local running = CACHE.update_running
            -- A run from before the device last slept is dead: don't let it block
            if running and running.gen == CACHE.sleep_gen
                    and os.time() - running.at < WIFI_SAFETY_TIMEOUT + WIFI_CONNECT_TIMEOUT then
                styledNote(_("Already syncing progress…"), _("Already syncing"), { timeout = 2 })
                return
            end
            local gen = CACHE.sleep_gen
            local token = { at = os.time(), gen = gen }
            CACHE.update_running = token
            local function clear()
                if CACHE.update_running == token then CACHE.update_running = nil end
            end
            withNetwork(function(done)
                -- Slept while connecting: this run is over
                if CACHE.sleep_gen ~= gen then clear(); return done() end
                updateAllEnabled(app, function()
                    -- BookOrbit (if installed) syncs the same book next;
                    -- the guard stays held until the whole chain finishes.
                    runBookOrbitStep(app, function() clear(); done() end, gen)
                end, gen)
            end, true, app, clear)
        end

        -- ShelfSync's built-in "Update progress for all linked books" has no
        -- Wi-Fi handling. Since 1.5.0 it also only syncs enabled providers, so
        -- it now runs the same flow as ShelfSync All: connect and settle
        -- first, one retry, one styled summary, Wi-Fi back off afterwards.
        local orig_updateAll = plugin.onShelfSyncUpdateAllProgress
        if orig_updateAll then
            plugin.onShelfSyncUpdateAllProgress = function(self)
                -- No book / nothing linked: let the original show its message
                if not (self.ui and self.ui.document) then
                    return orig_updateAll(self)
                end
                updateAllOnce(self)
                return true
            end
        end

        -- Update progress: connect, sync, then turn Wi-Fi back off if we turned it on
        function plugin:onShelfSyncAllUpdateProgress()
            local app = self
            if not (app.ui and app.ui.document) then
                styledNote(_("Can't update progress — no book is open"), _("No book open"), { warn = true })
                return true
            end
            updateAllOnce(app); return true
        end
    end

    -- Registering is idempotent, so doing it on every re-init is harmless
    local ok_d, Dispatcher = pcall(require, "dispatcher")
    if ok_d and Dispatcher then
        Dispatcher:registerAction("shelfsync_hub", {
            category = "none", event = "ShelfSyncHub", general = true,
            title = _("ShelfSync: Link & Update Menu"),
        })
        Dispatcher:registerAction("shelfsync_hub_link", {
            category = "none", event = "ShelfSyncHubLink", general = true,
            title = _("ShelfSync: Link Book (All Providers)"),
        })
        Dispatcher:registerAction("shelfsync_hub_status", {
            category = "none", event = "ShelfSyncHubStatus", general = true,
            title = _("ShelfSync: Update Status (All Providers)"),
        })
        Dispatcher:registerAction("shelfsync_all_update_progress", {
            category = "none", event = "ShelfSyncAllUpdateProgress", general = true,
            title = _("ShelfSync All: Update Progress"),
        })
    end

    -- Auto re-login ------------------------------------------------------------
    local function engineForApi(api)
        local e = api and api.__ss_engine
        if e and e.api == api then return e end
    end

    -- After a successful re-login: re-send progress for the open book
    local function afterRelogin(engine, label)
        styledNote(label .. _(" session renewed"), label .. _(" renewed"))
        local file = engine and engine.ui and engine.ui.document and engine.ui.document.file
        if file then
            local ok_l, linked = pcall(engine.settings.bookLinked, engine.settings)
            if ok_l and linked then
                UIManager:scheduleIn(2, function()
                    if require("device").screen_saver_mode then return end
                    if not (engine.ui and engine.ui.document and engine.ui.document.file == file) then return end
                    pcall(engine.onUpdateProgress, engine, nil, false, true)
                end)
            end
        end
    end

    local function tryRelogin(api, label, cred_file, orig_notify)
        local state = CACHE.reauth[label]
        local now = os.time()
        local email, password = loadCreds(cred_file)
        -- `running` self-expires, so a callback that never fired can't wedge
        -- auto re-login for this provider forever
        local running = state and state.running and (now - state.at) < RELOGIN_RUNNING_MAX
        if not tweak("auto_relogin") or not email
                or running or (state and (now - state.at) < RELOGIN_COOLDOWN) then
            if not running then orig_notify(api) end
            return
        end
        CACHE.reauth[label] = { at = now, running = true }
        local engine = engineForApi(api)

        UIManager:scheduleIn(1, function()
            Trapper:wrap(function()
                local info = InfoMessage:new{ text = _("Renewing ") .. label .. _(" session...") }
                if require("device").screen_saver_mode then
                    -- never over the sleep screen
                elseif noteStyle() == "normal" then
                    UIManager:show(info)
                else
                    styledNote(_("Renewing ") .. label .. _(" session…"), _("Renewing ") .. label, { timeout = 3 })
                end
                UIManager:forceRePaint()

                if label == "StoryGraph" then
                    local ok, res = pcall(function() return api:login(email, password) end)
                    UIManager:close(info)
                    CACHE.reauth[label].running = false
                    if ok and res then return afterRelogin(engine, label) end
                    return orig_notify(api)
                end

                -- Goodreads
                local ok, result = pcall(function()
                    return require("shelfsync_grlogin.auth.login").perform(email, password, LOGIN_OPTS)
                end)
                UIManager:close(info)
                CACHE.reauth[label].running = false
                if not ok or not result then return orig_notify(api) end
                if result.ok and result.session and result.session.cookies
                        and result.session.cookies ~= "" then
                    local settings = (engine and engine.settings) or api.settings
                    if not settings then return orig_notify(api) end
                    settings:updateSetting(SETTING.GOODREADS.SESSION_COOKIE, result.session.cookies)
                    CACHE.csrf, CACHE.csrf_at, CACHE.uid = nil, 0, nil
                    return afterRelogin(engine, label)
                end
                if (result.needs_otp or result.needs_challenge) and engine then
                    -- Can't be silent: hand over to the normal login prompts
                    notify(_("Goodreads session expired — it needs a verification code to log back in."))
                    local helper = setmetatable({ settings = engine.settings }, { __index = GoodreadsMenu })
                    return helper:_grkHandleResult(result, { email = email, password = password })
                end
                return orig_notify(api)
            end)
        end)
    end

    local relogin_targets = {
        { path = "shelfsync/lib/goodreads/api", label = "Goodreads", file = CRED_FILE },
        { path = "shelfsync/lib/storygraph/api", label = "StoryGraph", file = SG_CRED_FILE },
    }
    for _i, t in ipairs(relogin_targets) do
        local ok_m, Api = pcall(require, t.path)
        if ok_m and Api and Api.notifyAuthFailure and not Api.__ss_relogin_patched then
            Api.__ss_relogin_patched = true
            local orig_notify = Api.notifyAuthFailure
            Api.notifyAuthFailure = function(self)
                return tryRelogin(self, t.label, t.file, orig_notify)
            end
        end
    end
end)

-- ===================================================================
--[[ Bundled login code from goodreadskosync
    https://github.com/gkgangavarapu/goodreadskosync
    Module names renamed to shelfsync_grlogin.* so they never clash with the real plugin.

MIT License

Copyright (c) 2026 G Geetha Krishna Manikanteswar

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
--]]

package.preload["shelfsync_grlogin.constants"] = function(...)
--[[--
Shared constants for the Goodreads KO Sync plugin.

No module here may require an authentication provider or a UI widget, so that
the resolver and sync engine remain usable from unit tests without KOReader.

@module koplugin.goodreads.constants
--]]

local Constants = {
    VERSION = "1.15.0",

    -- Storage schema version. Bump only alongside a migration function.
    SCHEMA_VERSION = 1,

    -- How long a fetched CSRF token is reused (seconds). Goodreads rotates it;
    -- refreshing within a sync run keeps writes fast without going stale.
    CSRF_TTL = 120,

    -- Provider identifiers. The value is also the module basename under
    -- goodreadskosync.koplugin/providers/.
    PROVIDER = {
        MOCK = "mock",
        NATIVE_KINDLE = "native_kindle",
        GOODREADS_WEB = "goodreads_web",
        OFFICIAL_API = "official_api",
    },

    -- Canonical shelf states. Providers must translate these to their own
    -- representation; the rest of the plugin only ever sees these.
    SHELF = {
        WANT_TO_READ = "want_to_read",
        CURRENTLY_READING = "currently_reading",
        READ = "read",
        DID_NOT_FINISH = "did_not_finish",
    },

    -- Normalized error codes returned by every provider and by network.lua.
    ERROR = {
        NETWORK_ERROR = "NETWORK_ERROR",
        AUTH_REQUIRED = "AUTH_REQUIRED",
        INVALID_CREDENTIALS = "INVALID_CREDENTIALS",
        SIGNIN_BLOCKED = "SIGNIN_BLOCKED",
        RATE_LIMITED = "RATE_LIMITED",
        NOT_FOUND = "NOT_FOUND",
        SERVER_ERROR = "SERVER_ERROR",
        INVALID_RESPONSE = "INVALID_RESPONSE",
        PROVIDER_UNAVAILABLE = "PROVIDER_UNAVAILABLE",
        CONFLICT = "CONFLICT",
        INVALID_REQUEST = "INVALID_REQUEST",
        UNSUPPORTED = "UNSUPPORTED",
    },

    -- How a book identity was derived, in decreasing order of authority.
    IDENTIFIER_SOURCE = {
        GOODREADS_ID = "goodreads_id",
        ISBN13 = "isbn13",
        ISBN10 = "isbn10",
        ASIN = "asin",
        FILENAME_ISBN = "filename_isbn",
        FILENAME_ASIN = "filename_asin",
        METADATA = "metadata",
        TITLE_AUTHOR = "title_author",
        TITLE = "title",
        MANUAL = "manual",
        MAPPING = "mapping",
    },

    -- Confidence thresholds for the matcher.
    CONFIDENCE = {
        AUTO = 90,     -- >= this, and an identifier matched: select silently
        CONFIRM = 70,  -- >= this: ask the user to confirm
    },

    -- Exponential retry schedule for the offline queue, in seconds.
    BACKOFF = { 30, 120, 300, 900, 1800 },

    -- Conflict policies for cloud-vs-local progress.
    CONFLICT_POLICY = {
        PREFER_LOCAL = "prefer_local",
        PREFER_CLOUD = "prefer_cloud",
        ASK = "ask",
    },

    -- Completion behavior.
    COMPLETION_BEHAVIOR = {
        EXPLICIT_ONLY = "explicit_only",
        PERCENT_99 = "percent_99",
    },

    -- Default provider discovery order (highest priority first).
    PROVIDER_ORDER = {
        "goodreads_web",
        "native_kindle",
        "official_api",
        "mock",
    },

    -- Storage file names (relative to the plugin settings directory).
    STORAGE = {
        ACCOUNT = "account",
        SESSION = "session",
        CREDENTIALS = "credentials",
        MAPPINGS = "mappings",
        BOOK_SETTINGS = "book_settings",
        SYNC_STATE = "sync_state",
        QUEUE = "queue",
        SEARCH_CACHE = "search_cache",
        SETTINGS = "settings",
    },

    -- How long a remote shelf read is reused before it is fetched again, in
    -- seconds. A fresh read is always taken on document open and manual sync.
    REMOTE_SHELF_TTL = 60 * 60,

    -- Background update check interval, in seconds (about once a day).
    UPDATE_CHECK_INTERVAL = 24 * 60 * 60,

    -- Minimum gap between the low-key "support the project" toasts shown after
    -- a successful sync, in seconds (about once every two weeks).
    SUPPORT_TOAST_INTERVAL = 14 * 24 * 60 * 60,

    -- Search cache lifetime, in seconds (7 days).
    SEARCH_CACHE_TTL = 7 * 24 * 60 * 60,

    -- Maximum entries retained in the search cache.
    SEARCH_CACHE_MAX = 200,
}

return Constants

end

package.preload["shelfsync_grlogin.logging"] = function(...)
--[[--
Redacting logging facade.

All plugin logging goes through this module so that credentials can never be
written to the KOReader log, even accidentally. It also degrades gracefully
when `logger` is not available (e.g. under the unit test runner).

@module koplugin.goodreads.logging
--]]

local Constants = require("shelfsync_grlogin.constants")

local Logging = {}

local LEVELS = { DEBUG = 1, INFO = 2, WARN = 3, ERROR = 4 }

local current_level = LEVELS.INFO
local prefix = "[goodreads]"

local ok, klogger = pcall(require, "logger")
if not ok then klogger = nil end

local fallback = {
    dbg = function(...) io.write("[goodreads] ", table.concat({ ... }, " "), "\n") end,
    info = function(...) io.write("[goodreads] ", table.concat({ ... }, " "), "\n") end,
    warn = function(...) io.write("[goodreads] ", table.concat({ ... }, " "), "\n") end,
    err = function(...) io.write("[goodreads] ", table.concat({ ... }, " "), "\n") end,
}

-- Patterns whose values must never reach the log. The replacement keeps the
-- key (useful for diagnostics) but drops the secret.
local REDACTIONS = {
    { "([Tt]oken[%s=:]+)[%w%._%-]+", "%1<redacted>" },
    { "([Cc]ookie[%s=:]+)[^\r\n]+", "%1<redacted>" },
    { "([Aa]uthorization[%s=:]+)[^\r\n]+", "%1<redacted>" },
    { "([Ss]ession[%s_]?[Ii][Dd][%s=:]+)[%w%._%-]+", "%1<redacted>" },
    { "([Pp]assword[%s=:]+)[^\r\n]+", "%1<redacted>" },
    { "([Aa]ccess[%s_]?[Tt]oken[%s=:]+)[%w%._%-]+", "%1<redacted>" },
    { "([Rr]efresh[%s_]?[Tt]oken[%s=:]+)[%w%._%-]+", "%1<redacted>" },
    { "([Cc]srf[%s=:]+)[%w%._%-]+", "%1<redacted>" },
}

function Logging.redact(value)
    if value == nil then return "" end
    local s = tostring(value)
    for _i, rule in ipairs(REDACTIONS) do
        s = s:gsub(rule[1], rule[2])
    end
    return s
end

local LEVEL_METHOD = {
    DEBUG = "dbg",
    INFO = "info",
    WARN = "warn",
    ERROR = "err",
}

local function emit(level, ...)
    if LEVELS[level] < current_level then return end
    local parts = {}
    for i = 1, select("#", ...) do
        parts[#parts + 1] = Logging.redact((select(i, ...)))
    end
    local line = table.concat(parts, " ")
    if klogger then
        klogger[LEVEL_METHOD[level]](line)
    else
        fallback[LEVEL_METHOD[level]](prefix, level, line)
    end
end

function Logging.warn(...) emit("WARN", ...) end
Logging.LEVELS = LEVELS
Logging.VERSION = Constants.VERSION

return Logging

end

package.preload["shelfsync_grlogin.crypto_util"] = function(...)
--[[--
Secret-at-rest helper (inspired by ShelfSync).

Uses AES-256-CBC through the libcrypto that KOReader already links, with the
key kept in a separate settings file. This stops secrets from sitting in
cleartext in a settings file that might be shared for support, but it is NOT
protection against someone with full filesystem access (KOReader has no OS
keystore). Every function degrades to nil when libcrypto is unavailable, so
callers can fall back to plaintext.

@module koplugin.goodreads.crypto_util
--]]

local CryptoUtil = {}

local ok_ffi, ffi = pcall(require, "ffi")
if not ok_ffi then ffi = nil end

local KEYRING_FILENAME = "goodreadskosync_keyring.lua"
local KEY_SETTING = "session_aes_key"

local libcrypto -- nil = unresolved, false = failed
local cdef_done = false

local function ensure_cdef()
    if cdef_done then return end
    cdef_done = true
    ffi.cdef([[
        typedef struct engine_st ENGINE;
        typedef struct evp_cipher_st EVP_CIPHER;
        typedef struct evp_cipher_ctx_st EVP_CIPHER_CTX;
        EVP_CIPHER_CTX *EVP_CIPHER_CTX_new(void);
        void EVP_CIPHER_CTX_free(EVP_CIPHER_CTX *);
        int EVP_EncryptInit_ex(EVP_CIPHER_CTX *, const EVP_CIPHER *, ENGINE *, const unsigned char *, const unsigned char *);
        int EVP_EncryptUpdate(EVP_CIPHER_CTX *, unsigned char *, int *, const unsigned char *, int);
        int EVP_EncryptFinal_ex(EVP_CIPHER_CTX *, unsigned char *, int *);
        int EVP_DecryptInit_ex(EVP_CIPHER_CTX *, const EVP_CIPHER *, ENGINE *, const unsigned char *, const unsigned char *);
        int EVP_DecryptUpdate(EVP_CIPHER_CTX *, unsigned char *, int *, const unsigned char *, int);
        int EVP_DecryptFinal_ex(EVP_CIPHER_CTX *, unsigned char *, int *);
        const EVP_CIPHER *EVP_aes_256_cbc(void);
        int RAND_bytes(unsigned char *, int);
    ]])
end

local function get_libcrypto()
    if libcrypto ~= nil then return libcrypto or nil end
    if not ffi then
        libcrypto = false
        return nil
    end
    local ok, result = pcall(function()
        ensure_cdef()
        -- ffi.loadlib is KOReader's own FFI extension (ffi/loadlib.lua), the
        -- same call ShelfSync uses. Fall back to plain ffi.load just in case.
        if ffi.loadlib then return ffi.loadlib("crypto", "57") end
        local ok_l, lib = pcall(ffi.load, "libs/libcrypto.so.57")
        if ok_l and lib then return lib end
        return ffi.load("crypto")
    end)
    libcrypto = (ok and result) and result or false
    return libcrypto or nil
end

local function random_bytes(lib, n)
    local buf = ffi.new("unsigned char[?]", n)
    if lib.RAND_bytes(buf, n) ~= 1 then return nil end
    return ffi.string(buf, n)
end

local function to_hex(s)
    return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local function from_hex(s)
    if type(s) ~= "string" or not s:match("^%x*$") or #s % 2 ~= 0 then return nil end
    return (s:gsub("%x%x", function(cc) return string.char(tonumber(cc, 16)) end))
end

function CryptoUtil.aesEncrypt(plaintext, key)
    local lib = get_libcrypto()
    if not lib or not plaintext or plaintext == "" or not key or #key ~= 32 then
        return nil
    end
    local iv = random_bytes(lib, 16)
    if not iv then return nil end

    local ctx = lib.EVP_CIPHER_CTX_new()
    if ctx == nil then return nil end

    local ok = lib.EVP_EncryptInit_ex(ctx, lib.EVP_aes_256_cbc(), nil, key, iv) == 1
    local output, output_len
    if ok then
        output = ffi.new("unsigned char[?]", #plaintext + 16)
        local len1 = ffi.new("int[1]")
        ok = lib.EVP_EncryptUpdate(ctx, output, len1, plaintext, #plaintext) == 1
        if ok then
            local len2 = ffi.new("int[1]")
            ok = lib.EVP_EncryptFinal_ex(ctx, output + len1[0], len2) == 1
            if ok then output_len = len1[0] + len2[0] end
        end
    end
    lib.EVP_CIPHER_CTX_free(ctx)
    if not ok then return nil end
    return to_hex(iv .. ffi.string(output, output_len))
end

function CryptoUtil.aesDecrypt(blob_hex, key)
    local lib = get_libcrypto()
    if not lib or not blob_hex or blob_hex == "" or not key or #key ~= 32 then
        return nil
    end
    local raw = from_hex(blob_hex)
    if not raw or #raw <= 16 then return nil end
    local iv = raw:sub(1, 16)
    local ciphertext = raw:sub(17)

    local ctx = lib.EVP_CIPHER_CTX_new()
    if ctx == nil then return nil end

    local ok = lib.EVP_DecryptInit_ex(ctx, lib.EVP_aes_256_cbc(), nil, key, iv) == 1
    local output, output_len
    if ok then
        output = ffi.new("unsigned char[?]", #ciphertext + 16)
        local len1 = ffi.new("int[1]")
        ok = lib.EVP_DecryptUpdate(ctx, output, len1, ciphertext, #ciphertext) == 1
        if ok then
            local len2 = ffi.new("int[1]")
            ok = lib.EVP_DecryptFinal_ex(ctx, output + len1[0], len2) == 1
            if ok then output_len = len1[0] + len2[0] end
        end
    end
    lib.EVP_CIPHER_CTX_free(ctx)
    if not ok then return nil end
    return ffi.string(output, output_len)
end

local keyring

local function get_keyring()
    if keyring then return keyring end
    local ok_ds, DataStorage = pcall(require, "datastorage")
    local ok_ls, LuaSettings = pcall(require, "luasettings")
    if not (ok_ds and ok_ls) then return nil end
    local ok, result = pcall(function()
        return LuaSettings:open(DataStorage:getSettingsDir() .. "/" .. KEYRING_FILENAME)
    end)
    if not ok then return nil end
    keyring = result
    return keyring
end

function CryptoUtil.getOrCreateKey()
    local lib = get_libcrypto()
    if not lib then return nil end
    local kr = get_keyring()
    if not kr then return nil end

    local hex_key = kr:readSetting(KEY_SETTING)
    if hex_key and #hex_key == 64 then
        local key = from_hex(hex_key)
        if key then return key end
    end

    local key = random_bytes(lib, 32)
    if not key then return nil end
    kr:saveSetting(KEY_SETTING, to_hex(key))
    kr:flush()
    return key
end

function CryptoUtil.encryptSecret(plaintext)
    local key = CryptoUtil.getOrCreateKey()
    if not key then return nil end
    return CryptoUtil.aesEncrypt(plaintext, key)
end

function CryptoUtil.decryptSecret(blob_hex)
    local key = CryptoUtil.getOrCreateKey()
    if not key then return nil end
    return CryptoUtil.aesDecrypt(blob_hex, key)
end

-- "Encrypt if possible, otherwise plaintext" convenience: returns a value and
-- whether it is encrypted.
function CryptoUtil.protect(plaintext)
    local blob = CryptoUtil.encryptSecret(plaintext)
    if blob then return blob, true end
    return plaintext, false
end

function CryptoUtil.unprotect(value, encrypted)
    if not encrypted then return value end
    return CryptoUtil.decryptSecret(value) or ""
end

return CryptoUtil

end

package.preload["shelfsync_grlogin.auth.session"] = function(...)
--[[--
Session state for the Goodreads web provider.

The session is the cookie bundle Goodreads issued at login, plus the
derived CSRF token and the legacy numeric user id. No password is stored here.

@module koplugin.goodreads.auth.session
--]]

local Session = {}

function Session.new()
    return {
        cookies = "",
        csrf_token = nil,
        csrf_at = nil,
        user_id = nil,
        username = nil,
        state = "unknown", -- unknown | valid | expired | blocked
        updated_at = nil,
        last_error = nil,
    }
end

function Session.mark_valid(session, fields)
    session.state = "valid"
    session.last_error = nil
    for key, value in pairs(fields or {}) do session[key] = value end
    return session
end

-- Copy cookie/CSRF/user state from an http.lua object back into the session.
function Session.absorb(session, http)
    session.cookies = http:get_cookie_header()
    if http.csrf_token then session.csrf_token = http.csrf_token end
    if http.csrf_at then session.csrf_at = http.csrf_at end
    if http.user_id then session.user_id = http.user_id end
    return session
end

-- Build an http.lua object preloaded with this session.
return Session

end

package.preload["shelfsync_grlogin.goodreads.http"] = function(...)
--[[--
Session-aware HTTP transport for Goodreads.

Responsibilities:
  * maintain a raw Cookie header (Goodreads auth is a cookie bundle, not a
    single token);
  * merge and rotate cookies from Set-Cookie on every hop;
  * follow redirects manually so cookies survive the hop;
  * classify responses into the plugin's normalized error codes.

The transport itself is injectable so the whole layer can be unit tested
without network access. HTTPS only; certificate validation is never disabled.

@module koplugin.goodreads.goodreads.http
--]]

local Constants = require("shelfsync_grlogin.constants")

local Http = {}
Http.__index = Http

local USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64; rv:124.0) Gecko/20100101 Firefox/124.0"

local COOKIE_ATTR = {
    path = true, domain = true, expires = true, ["max-age"] = true,
    samesite = true, secure = true, httponly = true, version = true,
    partitioned = true, ["same-site"] = true,
}

-- A stale short-lived GraphQL JWT in the Cookie header makes Goodreads reject
-- the whole request, so it is always dropped.
local COOKIE_DROP = { jwt_token = true }

local SIGN_IN_MARKERS = {
    "/user/sign_in",
    "/ap/signin",
    'name="email"',
    "something wrong with your Goodreads cookie",
}

--------------------------------------------------------------------------------
-- Cookie helpers
--------------------------------------------------------------------------------

function Http.sanitizeCookie(header)
    if type(header) ~= "string" or header == "" then return "" end
    local jar, order = {}, {}
    for name, value in header:gmatch("([%w_%-%.]+)=([^;]*)") do
        local lname = name:lower()
        if not COOKIE_ATTR[lname] and not COOKIE_DROP[name] and not COOKIE_DROP[lname] then
            value = value:match("^%s*(.-)%s*$") or value
            if value ~= "" then
                if not jar[name] then order[#order + 1] = name end
                jar[name] = value
            end
        end
    end
    local parts = {}
    for _i, name in ipairs(order) do
        parts[#parts + 1] = name .. "=" .. jar[name]
    end
    return table.concat(parts, "; ")
end

-- LuaSocket comma-folds repeated Set-Cookie headers and Expires values also
-- contain commas, so walk name=value pairs and skip attribute keys.
function Http.mergeSetCookie(jar, set_cookie)
    if type(set_cookie) ~= "string" or set_cookie == "" then
        return Http.sanitizeCookie(jar)
    end
    local jar_map, order = {}, {}
    local function put(name, value)
        -- == nil, not `not`: a cookie deleted (false) and set again in the
        -- same header must not be listed twice
        if jar_map[name] == nil then order[#order + 1] = name end
        jar_map[name] = value
    end
    for name, value in (jar or ""):gmatch("([%w_%-%.]+)=([^;]*)") do
        if not COOKIE_ATTR[name:lower()] and not COOKIE_DROP[name] then
            put(name, value)
        end
    end
    -- [ShelfSync tweaks] Split the header into individual cookies (a comma
    -- followed by "name=" starts a new one; Expires dates don't match) so a
    -- deletion (empty value, "deleted", or Max-Age<=0) removes the old cookie
    -- instead of leaving it stale in the jar.
    local marked = set_cookie:gsub(",%s*([%w_%-%.]+=)", "\1%1")
    for segment in (marked .. "\1"):gmatch("([^\1]*)\1") do
        local name, value = segment:match("^%s*([%w_%-%.]+)=([^;]*)")
        if name and not COOKIE_ATTR[name:lower()] and not COOKIE_DROP[name]
                and not COOKIE_DROP[name:lower()] then
            value = value:match("^%s*(.-)%s*$") or value
            local max_age = tonumber(segment:lower():match("max%-age=%s*(%-?%d+)"))
            if value == "" or value == "deleted" or (max_age and max_age <= 0) then
                if jar_map[name] then jar_map[name] = false end
            else
                put(name, value)
            end
        end
    end
    local parts = {}
    for _i, name in ipairs(order) do
        if jar_map[name] then parts[#parts + 1] = name .. "=" .. jar_map[name] end
    end
    return table.concat(parts, "; ")
end

--------------------------------------------------------------------------------
-- Encoding
--------------------------------------------------------------------------------

local function urlencode(value)
    if value == nil then return "" end
    value = tostring(value)
    value = value:gsub("\n", "\r\n")
    value = value:gsub("([^%w%-_%.~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    return value
end

function Http.urlencode(value)
    return urlencode(value)
end

function Http.encodeForm(data)
    local parts = {}
    for key, value in pairs(data or {}) do
        parts[#parts + 1] = urlencode(key) .. "=" .. urlencode(value)
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

function Http.absolute(base, location)
    if not location or location == "" then return location end
    if location:match("^https?://") then return location end
    if location:sub(1, 2) == "//" then return "https:" .. location end
    local scheme_host = base:match("^(https?://[^/]+)")
    if location:sub(1, 1) == "/" then
        return (scheme_host or base) .. location
    end
    return (scheme_host or base) .. "/" .. location
end

--------------------------------------------------------------------------------
-- Default transport
--------------------------------------------------------------------------------

local function default_transport(req)
    local ok_http, http = pcall(require, "socket.http")
    local ok_ltn12, ltn12 = pcall(require, "ltn12")
    local ok_sutil, socketutil = pcall(require, "socketutil")
    if not ok_http or not ok_ltn12 then
        return false, nil, nil, nil
    end

    local sink = {}
    local request = {
        url = req.url,
        method = req.method or "GET",
        headers = req.headers or {},
        sink = ltn12.sink.table(sink),
        redirect = false,
    }
    if req.body then request.source = ltn12.source.string(req.body) end

    if ok_sutil and socketutil then
        socketutil:set_timeout(req.timeout or 15, (req.timeout or 15) * 2)
    end
    -- LuaSocket's http.request returns (1, code, headers, statusline) on
    -- success or (nil, error). The first value is the success indicator, not
    -- the HTTP status code.
    local call_ok, ok, code, headers = pcall(http.request, request)
    if ok_sutil and socketutil then socketutil:reset_timeout() end

    if not call_ok or not ok then
        return false, nil, nil, nil
    end
    return true, code, headers, table.concat(sink)
end

local function normalize_headers(headers)
    local normalized = {}
    if type(headers) ~= "table" then return normalized end
    for key, value in pairs(headers) do
        normalized[tostring(key):lower()] = value
    end
    return normalized
end

--------------------------------------------------------------------------------
-- Http object
--------------------------------------------------------------------------------

function Http:new(opts)
    opts = opts or {}
    return setmetatable({
        cookies = Http.sanitizeCookie(opts.cookies or ""),
        csrf_token = opts.csrf_token,
        user_id = opts.user_id,
        base_url = opts.base_url or "https://www.goodreads.com",
        timeout = opts.timeout or 15,
        max_hops = opts.max_hops or 6,
        transport = opts.transport or default_transport,
    }, self)
end

function Http:get_cookie_header()
    return self.cookies
end

local function base_headers(self, method)
    local headers = {
        ["User-Agent"] = USER_AGENT,
        ["Accept-Language"] = "en-US,en;q=0.9",
        ["Referer"] = self.base_url .. "/",
    }
    if self.cookies and self.cookies ~= "" then
        headers["Cookie"] = self.cookies
    end
    if method == "POST" then
        headers["Accept"] = "*/*"
        headers["Origin"] = self.base_url
        headers["X-Requested-With"] = "XMLHttpRequest"
        headers["Sec-Fetch-Site"] = "same-origin"
        headers["Sec-Fetch-Mode"] = "cors"
        headers["Sec-Fetch-Dest"] = "empty"
    else
        headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        headers["Sec-Fetch-Site"] = "same-origin"
        headers["Sec-Fetch-Mode"] = "navigate"
        headers["Sec-Fetch-Dest"] = "document"
        headers["Sec-Fetch-User"] = "?1"
        headers["Upgrade-Insecure-Requests"] = "1"
    end
    return headers
end

-- Some sign-in requests are intercepted before they reach the app page. We
-- detect this generically (an accepted-but-empty status, or a response header
-- carrying a challenge marker) without hard-coding any provider specifics.
local function is_intercepted(status, headers)
    if status == 202 then return true end
    if headers then
        for _k, value in pairs(headers) do
            if type(value) == "string" and value:lower():find("challenge", 1, true) then
                return true
            end
        end
    end
    return false
end

local function classify(status, headers)
    if is_intercepted(status, headers) then
        return Constants.ERROR.SIGNIN_BLOCKED
    end
    if status == nil then return Constants.ERROR.NETWORK_ERROR end
    if status >= 200 and status < 300 then return nil end
    if status == 401 or status == 403 then return Constants.ERROR.AUTH_REQUIRED end
    if status == 404 then return Constants.ERROR.NOT_FOUND end
    if status == 409 then return Constants.ERROR.CONFLICT end
    if status == 422 then return Constants.ERROR.INVALID_REQUEST end
    if status == 429 then return Constants.ERROR.RATE_LIMITED end
    if status >= 500 then return Constants.ERROR.SERVER_ERROR end
    return Constants.ERROR.INVALID_RESPONSE
end

local function looks_like_sign_in(url, body)
    if url then
        for _i, marker in ipairs(SIGN_IN_MARKERS) do
            if url:find(marker, 1, true) then return true end
        end
    end
    if body then
        if body:find('name="email"', 1, true) and body:find("/ap/signin", 1, true) then
            return true
        end
        if body:find("something wrong with your Goodreads cookie", 1, true) then
            return true
        end
    end
    return false
end

-- Perform a request. opts:
--   body, headers, follow (default true), detect_auth (default true),
--   csrf (bool: attach X-CSRF-Token)
-- Returns a response table:
--   { status, body, headers, url, error, blocked }
function Http:request(method, url, opts)
    opts = opts or {}
    method = method or "GET"
    local current_url = url
    local current_method = method
    local current_body = opts.body
    local hops = 0
    local last

    while true do
        local headers = base_headers(self, current_method)
        if opts.headers then
            for k, v in pairs(opts.headers) do headers[k] = v end
        end
        if current_body and not headers["Content-Type"] then
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        end
        if current_body then
            headers["Content-Length"] = tostring(#current_body)
        end
        if opts.csrf and self.csrf_token then
            headers["X-CSRF-Token"] = self.csrf_token
        end
        if self.cookies and self.cookies ~= "" then
            headers["Cookie"] = self.cookies
        end

        local transport_ok, status, raw_headers, body = self.transport({
            url = current_url,
            method = current_method,
            headers = headers,
            body = current_body,
            timeout = self.timeout,
        })
        if not transport_ok then status = nil end
        local resp_headers = normalize_headers(raw_headers)

        -- Rotate cookies before any redirect decision.
        local set_cookie = resp_headers["set-cookie"]
        if set_cookie then
            self.cookies = Http.mergeSetCookie(self.cookies, set_cookie)
        end

        last = {
            status = status,
            body = body,
            headers = resp_headers,
            url = current_url,
        }

        local location = resp_headers["location"]
        local is_redirect = status == 301 or status == 302 or status == 303
            or status == 307 or status == 308

        if opts.follow ~= false and is_redirect and location and hops < self.max_hops then
            current_url = Http.absolute(current_url, location)
            if status == 301 or status == 302 or status == 303 then
                current_method = "GET"
                current_body = nil
            end
            hops = hops + 1
        else
            break
        end
    end

    local error_code = classify(last.status, last.headers)
    local blocked = is_intercepted(last.status, last.headers)

    if opts.detect_auth ~= false and not error_code then
        if looks_like_sign_in(last.url, last.body) then
            error_code = Constants.ERROR.AUTH_REQUIRED
        end
    end

    last.error = error_code
    last.blocked = blocked
    return last
end

function Http:get(url, opts)
    return self:request("GET", url, opts)
end

function Http:post_form(url, form, opts)
    opts = opts or {}
    local body = type(form) == "string" and form or Http.encodeForm(form)
    local request_opts = {
        body = body,
        headers = opts.headers,
        follow = opts.follow,
        detect_auth = opts.detect_auth,
        csrf = opts.csrf,
    }
    return self:request("POST", url, request_opts)
end

Http.default_transport = default_transport
Http._classify = classify
Http._looks_like_sign_in = looks_like_sign_in

return Http

end

package.preload["shelfsync_grlogin.auth.providers.amazon_web"] = function(...)
--[[--
On-device email/password login mechanism.

Concrete "AuthProvider" for the web provider. It follows the email sign-in
flow the site serves: a form with hidden anti-CSRF fields and email/password
inputs. Credentials are supplied by the caller and are never persisted here.

When the site answers with an image challenge, it is parsed and surfaced to
the caller (and on to the UI) so the user can solve it on-device. A challenge
that needs a browser cannot be solved here; it is reported and stops the flow.

@module koplugin.goodreads.auth.providers.amazon_web
--]]

local Constants = require("shelfsync_grlogin.constants")
local Session = require("shelfsync_grlogin.auth.session")

local AmazonWeb = {}
AmazonWeb.__index = AmazonWeb

local function parse_hidden_inputs(html)
    local fields = {}
    if type(html) ~= "string" then return fields end
    for tag in html:gmatch("<input[^>]*>") do
        local is_hidden = tag:find('type="hidden"', 1, true) or tag:find("type='hidden'", 1, true)
        if is_hidden then
            local name = tag:match('name="([^"]*)"') or tag:match("name='([^']*)'")
            local value = tag:match('value="([^"]*)"') or tag:match("value='([^']*)'")
            if name then fields[name] = value or "" end
        end
    end
    return fields
end

local function parse_form_with_password(html)
    if type(html) ~= "string" then return nil end
    for attrs, inner in html:gmatch("<form([^>]*)>(.-)</form>") do
        if inner:find('type="password"', 1, true) or inner:find("type='password'", 1, true) then
            local action = attrs:match('action="([^"]*)"') or attrs:match("action='([^']*)'")
            -- Goodreads historically used user[email]/user[password]; the
            -- Amazon AP form uses email/password (and sometimes ap_email).
            local email_name, password_name = "email", "password"
            for _i, n in ipairs({ "user[email]", "ap_email", "email" }) do
                if inner:find('name="' .. n .. '"', 1, true) then
                    email_name = n
                    break
                end
            end
            for _i, n in ipairs({ "user[password]", "ap_password", "password" }) do
                if inner:find('name="' .. n .. '"', 1, true) then
                    password_name = n
                    break
                end
            end
            local remember_name
            for tag in inner:gmatch("<input[^>]*>") do
                local name = tag:match('name="([^"]*)"') or tag:match("name='([^']*)'")
                if name and name:lower():find("remember", 1, true) then
                    remember_name = name
                    break
                end
            end
            return {
                action = action,
                hidden = parse_hidden_inputs(inner),
                email_field = email_name,
                password_field = password_name,
                remember_field = remember_name,
            }
        end
    end
    return nil
end

local function parse_otp_form(html)
    if type(html) ~= "string" then return nil end
    for attrs, inner in html:gmatch("<form([^>]*)>(.-)</form>") do
        local otp_name = inner:match('name="(otpCode)"')
            or inner:match('name="(code)"')
            or inner:match('name="([^"]*otp[^"]*)"')
        if otp_name then
            local action = attrs:match('action="([^"]*)"') or attrs:match("action='([^']*)'")
            return {
                action = action,
                hidden = parse_hidden_inputs(inner),
                otp_field = otp_name,
            }
        end
    end
    return nil
end

-- Find the challenge image. Only accept sources that look like a challenge so
-- we never mistake an ordinary page image for one.
local function find_challenge_image(html)
    if type(html) ~= "string" then return nil end
    for tag in html:gmatch("<img[^>]*>") do
        local src = tag:match('src="([^"]*)"') or tag:match("src='([^']*)'")
        if src then
            local l = src:lower()
            if l:find("captcha", 1, true) or l:find("validate", 1, true)
                or l:find("/errors/", 1, true) then
                return src
            end
        end
    end
    return nil
end

local function challenge_input_in(inner)
    if type(inner) ~= "string" then return nil end
    for tag in inner:gmatch("<input[^>]*>") do
        local typ = (tag:match('type="([^"]*)"') or tag:match("type='([^']*)'") or "text"):lower()
        local name = tag:match('name="([^"]*)"') or tag:match("name='([^']*)'")
        if name and (typ == "text" or typ == "search") then
            local l = name:lower()
            if l:find("captcha", 1, true) or l:find("keyword", 1, true) then
                return name
            end
        end
    end
    return nil
end

local function first_text_input_in(inner)
    if type(inner) ~= "string" then return nil end
    for tag in inner:gmatch("<input[^>]*>") do
        local typ = (tag:match('type="([^"]*)"') or tag:match("type='([^']*)'") or "text"):lower()
        local name = tag:match('name="([^"]*)"') or tag:match("name='([^']*)'")
        if name and (typ == "text" or typ == "search") then
            return name
        end
    end
    return nil
end

-- Parse an image challenge. The image is often outside the form, and the
-- answer field may be named in a few different ways, so the image and the
-- input are located independently.
local function parse_challenge(html)
    if type(html) ~= "string" then return nil end
    local image_url = find_challenge_image(html)
    if not image_url then return nil end

    local fallback
    for attrs, inner in html:gmatch("<form([^>]*)>(.-)</form>") do
        local action = attrs:match('action="([^"]*)"') or attrs:match("action='([^']*)'")
        local hidden = parse_hidden_inputs(inner)
        local input = challenge_input_in(inner)
        if input then
            return {
                action = action,
                hidden = hidden,
                image_url = image_url,
                input_name = input,
            }
        end
        if not fallback then
            local any_input = first_text_input_in(inner)
            if any_input then
                fallback = {
                    action = action,
                    hidden = hidden,
                    image_url = image_url,
                    input_name = any_input,
                }
            end
        end
    end
    return fallback
end

local function collect_sign_in_links(html)
    local links = {}
    if type(html) ~= "string" then return links end
    for href in html:gmatch('href="(https?://[^"]*/ap/signin%?[^"]*)"') do
        links[#links + 1] = (href:gsub("&amp;", "&"))
    end
    for href in html:gmatch("href='(https?://[^']*/ap/signin%?[^']*)'") do
        links[#links + 1] = (href:gsub("&amp;", "&"))
    end
    return links
end

local function sign_in_link(html)
    local links = collect_sign_in_links(html)
    -- Prefer the straightforward sign-in flow over the third-party buttons.
    for _i, link in ipairs(links) do
        if not link:find("identityProvider", 1, true) then return link end
    end
    return links[1]
end

local function lower(s)
    return type(s) == "string" and s:lower() or ""
end

local function contains_any(haystack, needles)
    local h = lower(haystack)
    for _i, needle in ipairs(needles) do
        if h:find(needle, 1, true) then return true end
    end
    return false
end

-- Only strong, challenge-specific phrases. Bare generic words also appear on
-- ordinary pages, so they must NOT be used to detect a challenge.
local CHALLENGE_MARKERS = {
    "enter the characters you see",
    "type the characters you see",
    "characters you see",
}
local OTP_MARKERS = { "auth-mfa", "otpcode", "verification code", "two-step verification", "enter otp" }
local BAD_CREDENTIALS_MARKERS = {
    "password is incorrect",
    "problem with your password",
    "cannot find an account",
    "your password is incorrect",
    "there was a problem with your request",
}

function AmazonWeb:new(opts)
    opts = opts or {}
    return setmetatable({
        base_url = opts.base_url or "https://www.goodreads.com",
        transport = opts.transport,
        -- Login round-trips can be slow; allow more than the
        -- generic 15s used for routine calls.
        timeout = opts.timeout or 30,
    }, self)
end

function AmazonWeb:_new_http()
    local Http = require("shelfsync_grlogin.goodreads.http")
    return Http:new{
        base_url = self.base_url,
        transport = self.transport,
        timeout = self.timeout,
    }
end

-- Fetch the sign-in page and locate the credential form.
-- Returns ctx or nil, error.
function AmazonWeb:start()
    local http = self:_new_http()
    local resp = http:get(self.base_url .. "/user/sign_in", {
        follow = true,
        detect_auth = false,
    })

    if resp.error == Constants.ERROR.SIGNIN_BLOCKED then
        return nil, Constants.ERROR.SIGNIN_BLOCKED
    end
    if resp.error then return nil, resp.error end

    local form = parse_form_with_password(resp.body)
    if form and form.action then
        form.action = require("shelfsync_grlogin.goodreads.http").absolute(self.base_url, form.action)
        return { http = http, form = form }
    end

    local link = sign_in_link(resp.body)
    if not link then
        return nil, Constants.ERROR.INVALID_RESPONSE
    end
    local form_resp = http:get(link, { follow = true, detect_auth = false })

    if form_resp.error == Constants.ERROR.SIGNIN_BLOCKED then
        return nil, Constants.ERROR.SIGNIN_BLOCKED
    end
    if form_resp.error then return nil, form_resp.error end

    form = parse_form_with_password(form_resp.body)
    if not form or not form.action then
        local challenge = parse_challenge(form_resp.body)
        if challenge then
            return {
                http = http,
                challenge = challenge,
                challenge_url = form_resp.url,
            }
        end
        if contains_any(form_resp.body, CHALLENGE_MARKERS) then
            return nil, Constants.ERROR.SIGNIN_BLOCKED
        end
        return nil, Constants.ERROR.INVALID_RESPONSE
    end
    form.action = require("shelfsync_grlogin.goodreads.http").absolute(form_resp.url, form.action)
    return { http = http, form = form }
end

function AmazonWeb:_interpret(ctx, resp)

    local body = resp.body or ""
    ctx.last_body = body
    ctx.challenge_url = resp.url or ctx.challenge_url

    -- A real image challenge is treated as solvable and takes priority, so the
    -- user can complete it on-device.
    local challenge = parse_challenge(body)
    if challenge then
        ctx.challenge = challenge
        return {
            ok = false,
            needs_challenge = true,
            ctx = ctx,
            challenge = challenge,
            stage = "challenge",
        }
    end

    if resp.error == Constants.ERROR.SIGNIN_BLOCKED then
        -- The landing page is frequently intercepted even when the credential
        -- POST already established a session. Validate against a normally
        -- served page before failing.
        local verified = self:_finalize(ctx)
        if verified.ok then return verified end
        return { ok = false, error = Constants.ERROR.SIGNIN_BLOCKED, stage = "blocked" }
    end
    if resp.error == Constants.ERROR.NETWORK_ERROR
        or resp.error == Constants.ERROR.SERVER_ERROR then
        return { ok = false, error = resp.error, stage = "network" }
    end

    -- Strong challenge text without a parseable image: an unsolvable challenge.
    -- Ordinary pages that merely mention it must NOT land here, or a successful
    -- login would be reported as blocked.
    if contains_any(body, CHALLENGE_MARKERS) then
        return { ok = false, error = Constants.ERROR.SIGNIN_BLOCKED, stage = "challenge" }
    end
    if contains_any(body, OTP_MARKERS) then
        return { ok = false, needs_otp = true, ctx = ctx, stage = "otp" }
    end
    if contains_any(body, BAD_CREDENTIALS_MARKERS) then
        return { ok = false, error = Constants.ERROR.INVALID_CREDENTIALS, stage = "credentials" }
    end
    -- If the response is still a credential form, the attempt did not progress.
    if parse_form_with_password(body) then
        return { ok = false, error = Constants.ERROR.INVALID_CREDENTIALS, stage = "credentials" }
    end

    return self:_finalize(ctx)
end

function AmazonWeb:_finalize(ctx)
    local http = ctx.http
    -- Validate against a normally-served page that, when signed in, contains
    -- the user id and a CSRF token.
    local resp = http:get(http.base_url .. "/review/list", { follow = true, detect_auth = false })
    local looks_signin = require("shelfsync_grlogin.goodreads.http")._looks_like_sign_in(resp.url, resp.body)
    local body = resp.body or ""
    local user_id = body:match("/user/show/(%d+)")
    local csrf = body:match(
        '<meta%s+[^>]-name=["\']csrf%-token["\']%s+[^>]-content=["\']([^"\']+)["\']')

    if resp.error == Constants.ERROR.SIGNIN_BLOCKED then
        return { ok = false, error = Constants.ERROR.SIGNIN_BLOCKED, stage = "blocked" }
    end
    if resp.error then
        return { ok = false, error = resp.error, stage = "finalize" }
    end

    -- Only trust a page that clearly belongs to a signed-in account.
    if not user_id or looks_signin then
        return { ok = false, error = Constants.ERROR.INVALID_CREDENTIALS, stage = "finalize" }
    end

    http.csrf_token = csrf
    http.user_id = user_id

    local session = Session.new()
    Session.absorb(session, http)
    Session.mark_valid(session)
    return {
        ok = true,
        session = session,
        account = { id = http.user_id, username = http.user_id },
    }
end

-- Submit credentials. `email`/`password` come from the UI and are not stored.
function AmazonWeb:submit(ctx, email, password)
    if not ctx or not ctx.form then
        return { ok = false, error = Constants.ERROR.AUTH_REQUIRED, stage = "submit" }
    end
    local fields = {}
    for key, value in pairs(ctx.form.hidden or {}) do fields[key] = value end
    fields[ctx.form.email_field or "email"] = email
    fields[ctx.form.password_field or "password"] = password
    -- "Keep me signed in" — request a long-lived session.
    local remember_field = ctx.form.remember_field or "rememberMe"
    if not fields[remember_field] then fields[remember_field] = "true" end


    local resp = ctx.http:post_form(ctx.form.action, fields, {
        follow = true,
        detect_auth = false,
    })
    return self:_interpret(ctx, resp)
end

function AmazonWeb:submit_otp(ctx, otp)
    if not ctx then
        return { ok = false, error = Constants.ERROR.AUTH_REQUIRED, stage = "otp" }
    end
    local otp_form = parse_otp_form(ctx.last_body)
    if not otp_form or not otp_form.action then
        return { ok = false, error = Constants.ERROR.INVALID_RESPONSE, stage = "otp" }
    end
    local fields = {}
    for key, value in pairs(otp_form.hidden or {}) do fields[key] = value end
    fields[otp_form.otp_field] = otp

    local action = require("shelfsync_grlogin.goodreads.http").absolute(ctx.http.base_url, otp_form.action)
    local resp = ctx.http:post_form(action, fields, {
        follow = true,
        detect_auth = false,
    })
    return self:_interpret(ctx, resp)
end

function AmazonWeb:submit_challenge(ctx, answer)
    if not ctx or not ctx.challenge then
        return { ok = false, error = Constants.ERROR.INVALID_RESPONSE, stage = "challenge" }
    end
    local fields = {}
    for key, value in pairs(ctx.challenge.hidden or {}) do fields[key] = value end
    fields[ctx.challenge.input_name] = answer

    local base_action = ctx.challenge.action or (ctx.form and ctx.form.action)
    local action = base_action
        and require("shelfsync_grlogin.goodreads.http").absolute(ctx.http.base_url, base_action)
    if not action then
        return { ok = false, error = Constants.ERROR.INVALID_RESPONSE, stage = "challenge" }
    end

    local resp = ctx.http:post_form(action, fields, {
        follow = true,
        detect_auth = false,
    })
    return self:_interpret(ctx, resp)
end

AmazonWeb._parse_hidden_inputs = parse_hidden_inputs
AmazonWeb._parse_form_with_password = parse_form_with_password
AmazonWeb._parse_otp_form = parse_otp_form
AmazonWeb._parse_challenge = parse_challenge
AmazonWeb._sign_in_link = sign_in_link

return AmazonWeb

end

package.preload["shelfsync_grlogin.auth.login"] = function(...)
--[[--
Interactive login orchestration.

Keeps the UI independent of the concrete authentication mechanism: the UI
calls `Login.perform(email, password)` and, if the result asks for an OTP,
`Login.submit_otp(ctx, otp)`.

Transient failures (network/timeout, server error, unparseable response) are
retried a few times with a small backoff. Authentication outcomes (bad
credentials, OTP, challenge) are never retried.

@module koplugin.goodreads.auth.login
--]]

local Constants = require("shelfsync_grlogin.constants")

local Login = {}

local TRANSIENT = {
    [Constants.ERROR.NETWORK_ERROR] = true,
    [Constants.ERROR.SERVER_ERROR] = true,
    [Constants.ERROR.INVALID_RESPONSE] = true,
}

local DEFAULT_ATTEMPTS = 3
local DEFAULT_RETRY_DELAY = 2

local function default_sleep(seconds)
    local ok, socket = pcall(require, "socket")
    if ok and socket and type(socket.sleep) == "function" then
        socket.sleep(seconds)
    end
end

local function mechanism(opts)
    opts = opts or {}
    local AmazonWeb = require("shelfsync_grlogin.auth.providers.amazon_web")
    return AmazonWeb:new{
        base_url = opts.base_url,
        transport = opts.transport,
        timeout = opts.timeout,
    }
end

-- A result is worth retrying only when it is a transient failure.
local function should_retry(result)
    return type(result) == "table"
        and not result.ok
        and not result.needs_otp
        and not result.needs_challenge
        and TRANSIENT[result.error] == true
end

local function with_retries(fn, opts)
    opts = opts or {}
    local attempts = tonumber(opts.attempts) or DEFAULT_ATTEMPTS
    if attempts < 1 then attempts = 1 end
    local delay = tonumber(opts.retry_delay) or DEFAULT_RETRY_DELAY
    local sleep = opts.sleep or default_sleep

    local result
    for attempt = 1, attempts do
        result = fn()
        if not should_retry(result) or attempt == attempts then
            return result
        end
        sleep(delay * attempt)
    end
    return result
end

-- Returns:
--   { ok = true, session = ..., account = ... }
--   { ok = false, error = <code>, stage = ... }
--   { ok = false, needs_otp = true, ctx = ... }
--   { ok = false, needs_challenge = true, ctx = ..., challenge = ... }
--   (the challenge fields are internal; the UI only needs `needs_challenge`)
function Login.perform(email, password, opts)
    if type(email) ~= "string" or email == ""
        or type(password) ~= "string" or password == "" then
        return { ok = false, error = Constants.ERROR.INVALID_REQUEST, stage = "input" }
    end

    return with_retries(function()
        local mech = mechanism(opts)
        local ctx, err = mech:start()
        if not ctx then
            return { ok = false, error = err or Constants.ERROR.PROVIDER_UNAVAILABLE, stage = "start" }
        end
        -- The sign-in page itself can present a challenge.
        if ctx.challenge then
            return { ok = false, needs_challenge = true, ctx = ctx, challenge = ctx.challenge, stage = "challenge" }
        end
        return mech:submit(ctx, email, password)
    end, opts)
end

function Login.submit_otp(ctx, otp, opts)
    if not ctx then
        return { ok = false, error = Constants.ERROR.AUTH_REQUIRED, stage = "otp" }
    end
    if type(otp) ~= "string" or otp == "" then
        return { ok = false, error = Constants.ERROR.INVALID_REQUEST, stage = "otp" }
    end
    return with_retries(function()
        local mech = mechanism(opts)
        return mech:submit_otp(ctx, otp)
    end, opts)
end

function Login.submit_challenge(ctx, answer, opts)
    if not ctx then
        return { ok = false, error = Constants.ERROR.AUTH_REQUIRED, stage = "challenge" }
    end
    if type(answer) ~= "string" or answer == "" then
        return { ok = false, error = Constants.ERROR.INVALID_REQUEST, stage = "challenge" }
    end
    return with_retries(function()
        local mech = mechanism(opts)
        return mech:submit_challenge(ctx, answer)
    end, opts)
end

return Login

end
