-- SimpleUI Side Panel v1.0.45
-- Version: 1.0.45
-- Tools → SimpleUI Side Panel
-- Full edge-swipe panel for SimpleUI (TBR, collections, new, history, BookOrbit).
-- Changelog: changelog/2-simpleui-sidepanel.md

local VERSION = "1.0.45"

-- SimpleUI 3.2 renamed its module files (modules/module_x -> modules/sui_module_x,
-- modules/critter/x -> modules/critter/sui_x, module_stats_provider ->
-- infra/stats/sui_stats_provider). Every lookup tries the new name, then the old,
-- so this works with SimpleUI 3.1 and 3.2.
local function suiNew(name)
    if type(name) ~= "string" then return nil end
    if name == "modules/module_stats_provider" then return "infra/stats/sui_stats_provider" end
    local dir, base = name:match("^(modules/[%w_]+)/([%w_]+)$")
    if dir and not base:find("^sui_") then return dir .. "/sui_" .. base end
    base = name:match("^modules/([%w_]+)$")
    if base and not base:find("^sui_") then return "modules/sui_" .. base end
    return nil
end
local function suiRequire(name)   -- like pcall(require, name)
    local n = suiNew(name)
    if n then
        if package.loaded[n] ~= nil then return true, package.loaded[n] end
        local ok, mod = pcall(require, n)
        if ok then return ok, mod end
    end
    return pcall(require, name)
end
local TAG = "simpleui-sidepanel " .. VERSION .. ":"
local SETTINGS_KEY = "simpleui_sidepanel"
local OLD_KEY = "simpleui_mod"

local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = require("device").screen
local G_reader_settings = rawget(_G, "G_reader_settings")

local function loadConfig()
    local c = {
        tbr_panel = "right", tbr_edge = "narrow", tbr_panel_view = "tbr",
        tbr_panel_colls = {}, tbr_panel_show_tbr = true, tbr_panel_show_new = true,
        bo_colls = {}, bo_show_new = false, history_source = "device",
        tbr_panel_edge = "right", -- 1.0.43: the edge Edge Swipe goes back to when switched on
    }
    local saved = G_reader_settings and G_reader_settings:readSetting(SETTINGS_KEY)
    if type(saved) ~= "table" and G_reader_settings then
        local old = G_reader_settings:readSetting(OLD_KEY)
        if type(old) == "table" then
            saved = {}
            for _i, k in ipairs({"tbr_panel","tbr_edge","tbr_panel_view","tbr_panel_colls","tbr_panel_show_tbr","tbr_panel_show_new"}) do
                if old[k] ~= nil then saved[k] = old[k] end
            end
            local bo = G_reader_settings:readSetting("simpleui_bo_panel")
            if type(bo) == "table" and type(bo.colls) == "table" then saved.bo_colls = bo.colls end
        end
    end
    if type(saved) == "table" then
        for k, v in pairs(saved) do if c[k] ~= nil then c[k] = v end end
    end
    if type(c.tbr_panel_colls) ~= "table" then c.tbr_panel_colls = {} end
    if type(c.bo_colls) ~= "table" then c.bo_colls = {} end
    return c
end

local cfg = loadConfig()

local function saveConfig()
    if not G_reader_settings then return end
    G_reader_settings:saveSetting(SETTINGS_KEY, {
        tbr_panel = cfg.tbr_panel, tbr_edge = cfg.tbr_edge, tbr_panel_view = cfg.tbr_panel_view,
        tbr_panel_colls = cfg.tbr_panel_colls, tbr_panel_show_tbr = cfg.tbr_panel_show_tbr,
        tbr_panel_show_new = cfg.tbr_panel_show_new, bo_colls = cfg.bo_colls, bo_show_new = cfg.bo_show_new,
        history_source = cfg.history_source, tbr_panel_edge = cfg.tbr_panel_edge,
    })
    if G_reader_settings.flush then pcall(G_reader_settings.flush, G_reader_settings) end
end

local function showSimpleUIHome()
    if not (G_reader_settings and G_reader_settings:readSetting("start_with") == "homescreen_simpleui") then return end
    local UIManager = require("ui/uimanager")
    if UIManager._exit_code ~= nil then return end
    local FM = package.loaded["apps/filemanager/filemanager"]
    local fm = type(FM) == "table" and FM.instance
    local plugin = type(fm) == "table" and (fm._simpleui_plugin or fm.simpleui)
    if type(plugin) == "table" and type(plugin._navigate) == "function" then
        pcall(plugin._navigate, plugin, "homescreen", plugin.ui or fm, nil, false)
    end
end

-- ---- To Be Read side panel --------------------------------------------------------
-- Swipe in from the right (or left) edge of SimpleUI home: a panel slides in
-- with the To Be Read list, the KOReader collection Bookshelf's "Add to To Be
-- Read" and SimpleUI's TBR module both use. 5 books, one per line (cover,
-- title, author); "Show all (N)" when there are more. Tap a book to open it,
-- hold it to remove it from the list. Tap outside or swipe it back to close.
-- SimpleUI hands horizontal swipes that start at a screen edge on to
-- KOReader's gestures (they never turn its pages); we take only the one from
-- the chosen edge, on the home screen. Built only when opened.
local TBR_COLL = "To Be Read"
local TBR_ROWS = 5
-- How far in from the edge a swipe may start: Wide is KOReader's own edge
-- zone (1/8 of the screen); Narrow and Edge Only leave more room for page
-- swipes and only open the panel from right at the edge.
local EDGE_RATIOS = { wide = 1 / 8, narrow = 1 / 14, edge = 1 / 24 }
local function edgeRatio() return EDGE_RATIOS[cfg.tbr_edge] or EDGE_RATIOS.narrow end

local function tbrList()
    local okm, TBR = suiRequire("modules/module_tbr")
    if okm and type(TBR) == "table" and type(TBR.getTBRList) == "function" then
        local ok, list = pcall(TBR.getTBRList)
        if ok and type(list) == "table" then return list end
    end
    -- without SimpleUI's module: read the collection directly
    local okr, RC = pcall(require, "readcollection")
    local coll = okr and type(RC) == "table" and RC.coll and RC.coll[TBR_COLL]
    if type(coll) ~= "table" then return {} end
    local lfs = require("libs/libkoreader-lfs")
    local items = {}
    for _k, it in pairs(coll) do
        if type(it) == "table" and it.file and lfs.attributes(it.file, "mode") == "file" then items[#items + 1] = it end
    end
    table.sort(items, function(a, b) return (a.order or 0) < (b.order or 0) end)
    local fps = {}
    for i, it in ipairs(items) do fps[i] = it.file end
    return fps
end

local function tbrRemove(fp)
    local okm, TBR = suiRequire("modules/module_tbr")
    if okm and type(TBR) == "table" and type(TBR.removeTBR) == "function" then
        return pcall(TBR.removeTBR, fp)
    end
    local okr, RC = pcall(require, "readcollection")
    if okr and type(RC) == "table" and type(RC.removeItem) == "function" then
        return pcall(RC.removeItem, RC, fp, TBR_COLL)
    end
end

local function newBooksList()
    -- Newly added books via SimpleUI's new_books source (by file date)
    local oks, Sources = pcall(require, "engines/sui_book_sources")
    if oks and type(Sources) == "table" and type(Sources.bind) == "function" then
        local okb, src = pcall(Sources.bind, "new_books")
        if okb and type(src) == "table" and type(src.getFileList) == "function" then
            local ok, list = pcall(src.getFileList)
            if ok and type(list) == "table" then return list end
        end
    end
    return {}   -- SimpleUI without book sources (2.7.5 and older)
end

local function historyList()
    -- Recently opened books from KOReader's reading history
    local okh, RH = pcall(require, "readhistory")
    local hist = okh and type(RH) == "table" and RH.hist
    if type(hist) ~= "table" then return {} end
    local lfs = require("libs/libkoreader-lfs")
    local fps, seen = {}, {}
    -- SimpleUI 3.1.0 can hide a book from the reading history: left out here too (1.0.37)
    local okb, SH = suiRequire("modules/module_books_shared")
    local isHidden = okb and type(SH) == "table" and type(SH.isHiddenEntry) == "function" and SH.isHiddenEntry or nil
    for i = 1, math.min(#hist, 30) do
        local fp = hist[i] and hist[i].file
        if type(fp) == "string" and not seen[fp] and not (isHidden and isHidden(hist[i]))
                and lfs.attributes(fp, "mode") == "file" then
            seen[fp] = true
            fps[#fps + 1] = fp
        end
    end
    return fps
end

-- True when the BookOrbit plugin is present (BO-only settings are hidden otherwise)
-- 1.0.38: OrbitShelf 2.2.7+ with Use BookOrbit off: the panel is this device's only
-- (BookOrbit's lists and buttons go; Book Page takes the BookOrbit button's place)
local function orbitShelfOff()
    local O = package.loaded["orbitshelf_core"]
    return type(O) == "table" and type(O.boActive) == "function" and not O.boActive()
        and type(O.HomeScreens) == "table" and type(O.HomeScreens.openPage) == "function" and O or nil
end

-- 1.0.39: OrbitShelf's Book Page opener (any Use BookOrbit state), or nil without OrbitShelf
local function bookPageHS()
    local O = package.loaded["orbitshelf_core"]
    local HS = type(O) == "table" and O.HomeScreens
    return type(HS) == "table" and type(HS.openPage) == "function" and HS or nil
end
local function openBookPage(fp, bo_id)
    local HS = bookPageHS()
    if not HS then return false end
    local ok, shown
    if type(HS.openAny) == "function" then ok, shown = pcall(HS.openAny, fp, bo_id)
    elseif type(fp) == "string" and fp ~= "" then ok, shown = pcall(HS.openPage, fp) end
    return ok and shown and true or false
end

local function bookOrbitInstalled()
    if orbitShelfOff() then return false end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes("plugins/bookorbit.koplugin/main.lua", "mode") == "file" then return true end
    if lfs.attributes("plugins/BookOrbit.koplugin/main.lua", "mode") == "file" then return true end
    local ok = pcall(require, "bookorbit_api")
    return ok
end

-- Other KOReader collections as panel views ("coll:<name>").
local function collList(name)
    local okr, RC = pcall(require, "readcollection")
    local coll = okr and type(RC) == "table" and RC.coll and RC.coll[name]
    if type(coll) ~= "table" then return {} end
    local lfs = require("libs/libkoreader-lfs")
    local items = {}
    for _k, it in pairs(coll) do
        if type(it) == "table" and it.file and lfs.attributes(it.file, "mode") == "file" then items[#items + 1] = it end
    end
    table.sort(items, function(a, b) return (a.order or 0) < (b.order or 0) end)
    local fps = {}
    for i, it in ipairs(items) do fps[i] = it.file end
    return fps
end

local function collRemove(fp, name)
    local okr, RC = pcall(require, "readcollection")
    if okr and type(RC) == "table" and type(RC.removeItem) == "function" then
        return pcall(RC.removeItem, RC, fp, name)
    end
end

-- All collection names except To Be Read (always in the panel), sorted.
local function allCollectionNames()
    local okr, RC = pcall(require, "readcollection")
    local names = {}
    if okr and type(RC) == "table" and type(RC.coll) == "table" then
        for name in pairs(RC.coll) do
            if type(name) == "string" and name ~= TBR_COLL then names[#names + 1] = name end
        end
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

local function collLabel(name)
    if name == "favorites" then return _("Favorites") end
    return name
end

local function isCollPicked(name)
    for _i, n in ipairs(cfg.tbr_panel_colls or {}) do if n == name then return true end end
    return false
end

-- The swipe order: To Be Read, the picked collections that have books, Newly Added.
-- BookOrbit path helpers (defined above panel open; stubs filled after lists)
local boCollList, boNewList, boHistoryList, boLabel, isBoPicked, openBoInCatalog, openBoBookDetail, boPlugin
local onDeviceByBookId, liveBookPath, refreshCachedBooks
-- 1.0.15: bo_quick = only the saved lists (no server); bo_stale = the list on
-- show was served old, refresh it after the panel is up
local bo_quick, bo_stale, bo_refresh_task = false, nil, nil
-- 1.0.16: true once this panel open has run its one BookOrbit refresh
local bo_refreshed_open = false
local function boQuick(fn, ...)
    local was = bo_quick
    bo_quick = true
    local ok, res = pcall(fn, ...)
    bo_quick = was
    return ok and res or {}
end

local function panelViews()
    local views = {}
    if cfg.tbr_panel_show_tbr ~= false then views[#views + 1] = "tbr" end
    for _i, name in ipairs(cfg.tbr_panel_colls or {}) do
        if type(name) == "string" and #collList(name) > 0 then views[#views + 1] = "coll:" .. name end
    end
    -- 1.0.43 (TK): every ticked BookOrbit collection has its page, even when its saved list
    -- is empty (it was hidden then, so a refresh that came back empty took it away for good)
    for _i, e in ipairs(cfg.bo_colls or {}) do
        if type(e) == "table" and e.id then
            views[#views + 1] = "bo:" .. tostring(e.id)
        end
    end
    if cfg.bo_show_new and type(boNewList) == "function" then
        views[#views + 1] = "bo:new"
    end
    if cfg.tbr_panel_show_new ~= false then views[#views + 1] = "new" end
    if #views == 0 then views[1] = "tbr" end
    return views
end

-- Says why a picked collection isn't in the panel (no books yet). Once per
-- collection per KOReader start, so it doesn't nag on every open.
local empty_noted = {}
local panelNote   -- shows a short note (defined after the shared note helper)
local function noteEmptyCollections(force_name)
    local empty = {}
    for _i, name in ipairs(cfg.tbr_panel_colls or {}) do
        if (force_name == name or not empty_noted[name]) and #collList(name) == 0 then
            empty_noted[name] = true
            empty[#empty + 1] = collLabel(name)
        end
    end
    if #empty > 0 and panelNote then
        panelNote(string.format(_("%s has no books yet, so it isn't shown in the side panel. Add a book and it'll appear."),
            table.concat(empty, ", ")))
    end
end

local function bookMeta(fp)
    local okb, SH = suiRequire("modules/module_books_shared")
    local bd = okb and type(SH) == "table" and type(SH.getBookData) == "function"
        and select(2, pcall(SH.getBookData, fp))
    local title = type(bd) == "table" and bd.title or nil
    if not title or title == "" then
        title = (fp:match("([^/]+)$") or fp):gsub("%.[^.]+$", "")
    end
    local percent = type(bd) == "table" and bd.percent or nil
    local status = type(bd) == "table" and bd.status or nil
    return title, type(bd) == "table" and bd.authors or "", okb and SH or nil, percent, status
end

local tbr_panel_open = false
local tbr_panel_view = "tbr"   -- "tbr" | "new" | "history"
local tbr_panel_prev_view = "tbr"   -- view to return to when leaving History
local tbr_panel_root = nil   -- the open panel widget, for suspend-dismiss

-- reuse: the open panel, to rebuild in place (view switch): no close, no
-- repaint of the home behind it, just this panel's area refreshed.
-- True if this view key is currently allowed (Views In Panel + non-empty colls)
local function viewIsAvailable(v)
    if type(v) ~= "string" then return false end
    if v == "history" then return true end  -- history is icon-only, always ok
    if v == "tbr" then return cfg.tbr_panel_show_tbr ~= false end
    if v == "new" then return cfg.tbr_panel_show_new ~= false end
    if v == "bo:new" then return cfg.bo_show_new == true end
    if v:sub(1, 5) == "coll:" then
        local n = v:sub(6)
        return isCollPicked(n) and #collList(n) > 0
    end
    if v:sub(1, 3) == "bo:" then
        -- 1.0.43 (TK): a ticked BookOrbit collection always has its page, even empty
        return type(isBoPicked) == "function" and isBoPicked(v:sub(4))
    end
    return false
end

local function firstAvailableView()
    local views = panelViews()
    if #views > 0 then return views[1] end
    return "tbr"
end

-- If Panel Opens To points at a disabled view, reset it and save
local function clampOpensToSetting()
    local dv = cfg.tbr_panel_view
    if dv == "last" or dv == "history" then return end
    if not viewIsAvailable(dv) then
        cfg.tbr_panel_view = firstAvailableView()
        saveConfig()
    end
end

local boAfterShow -- 1.0.15, set after the BookOrbit list code
local openPanelSettings -- 1.0.43 (TK, m51): the gear; set after the settings menu
local BoThumbs = {} -- 1.0.30: covers of BookOrbit books not on this device (below)

-- Compact book detail dialog (tap instead of immediate open).
-- Cover is display-only; only the buttons open the book or BookOrbit.
-- Side panel is closed while this is open so the dialog sits cleanly on home.
local function showCompactBookDetail(hs, opts)
    -- opts: title, authors, fp (or nil), entry (BO table or nil), percent, status,
    --       on_device (bool), is_bo (bool)
    local UIManager       = require("ui/uimanager")
    -- One at a time: a second tap that reaches here (or another patch asking
    -- for it again) doesn't stack a second window under the first, which
    -- made Cancel look like it did nothing (it closed the top one).
    for _i, e in ipairs(UIManager._window_stack or {}) do
        if type(e.widget) == "table" and e.widget.name == "sui_sidepanel_compact_detail" then return end
    end
    local InputContainer  = require("ui/widget/container/inputcontainer")
    local FrameContainer  = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local VerticalGroup   = require("ui/widget/verticalgroup")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local VerticalSpan    = require("ui/widget/verticalspan")
    local HorizontalSpan  = require("ui/widget/horizontalspan")
    local TextWidget      = require("ui/widget/textwidget")
    local TextBoxWidget   = require("ui/widget/textboxwidget")
    local Font            = require("ui/font")
    local Geom            = require("ui/geometry")
    local GestureRange    = require("ui/gesturerange")
    local Size            = require("ui/size")
    local Blitbuffer      = require("ffi/blitbuffer")

    local title     = opts.title or _("Untitled")
    local authors   = opts.authors or ""
    local fp        = opts.fp
    local entry     = opts.entry
    local percent   = opts.percent
    local status    = opts.status
    local on_device = opts.on_device
    local is_bo     = opts.is_bo

    -- Try to pull a short description from local book metadata
    local description = ""
    if type(fp) == "string" and fp ~= "" then
        local okb, SH = suiRequire("modules/module_books_shared")
        if okb and type(SH) == "table" and type(SH.getBookData) == "function" then
            local okd, bd = pcall(SH.getBookData, fp)
            if okd and type(bd) == "table" then
                description = bd.description or bd.summary or bd.comment or ""
                if type(description) ~= "string" then description = "" end
                if description ~= "" then
                    description = description:gsub("<[^>]+>", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or description
                    if #description > 220 then
                        description = description:sub(1, 217) .. "…"
                    end
                end
            end
        end
        if description == "" then
            local okds, DocSettings = pcall(require, "docsettings")
            if okds and type(DocSettings) == "table" then
                local okopen, ds = pcall(function() return DocSettings:open(fp) end)
                if okopen and type(ds) == "table" then
                    local summary = ds:readSetting("summary")
                    if type(summary) == "table" and type(summary.note) == "string" and summary.note ~= "" then
                        description = summary.note
                    end
                    local props = ds:readSetting("doc_props") or ds:readSetting("custom_props")
                    if description == "" and type(props) == "table" then
                        description = props.description or props.summary or ""
                    end
                    if type(description) == "string" and description ~= "" then
                        description = description:gsub("<[^>]+>", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or description
                        if #description > 220 then description = description:sub(1, 217) .. "…" end
                    else
                        description = ""
                    end
                    if type(ds.close) == "function" then pcall(ds.close, ds) end
                end
            end
        end
    end

    -- Status line
    local status_text
    if is_bo then
        status_text = on_device and _("On device") or _("Not on device")
    end
    if status == "complete" or (percent and percent >= 1) then
        status_text = (status_text and (status_text .. " · ") or "") .. _("Completed")
    elseif percent and percent > 0 then
        status_text = (status_text and (status_text .. " · ") or "")
            .. string.format(_("%d%% read"), math.floor(percent * 100))
    elseif not status_text and not is_bo then
        status_text = _("Not started")
    end

    -- Close the side panel so the dialog is the only overlay
    if tbr_panel_open and tbr_panel_root then
        local root = tbr_panel_root
        tbr_panel_open, tbr_panel_root = false, nil
        if bo_refresh_task then
            pcall(UIManager.unschedule, UIManager, bo_refresh_task)
            bo_refresh_task = nil
        end
        bo_refreshed_open = false
        -- 1.0.42 (TK): with the panel's own area refreshed (the same "full" as closing it),
        -- or its top, above the sheet, stayed on screen
        local region = root._sui_panel_dimen
        if region then
            pcall(UIManager.close, UIManager, root, "full", region)
        else
            pcall(UIManager.close, UIManager, root)
        end
    end

    -- 1.0.42 (TK): a BookOrbit book with OrbitShelf on: OrbitShelf's own book sheet, the
    -- same as its shelves' (Get it / This book / More, the Queue with Wi-Fi off, its Popup
    -- Style, Colour and flashes), with the cover, year · format · size and the description
    do
        local O = package.loaded["orbitshelf_core"]
        local id = is_bo and type(entry) == "table" and tonumber(entry.id) or nil
        if id and type(O) == "table" and type(O.bookSheet) == "function" and not orbitShelfOff()
                and (type(O.boActive) ~= "function" or O.boActive()) then
            local function book()
                return { bookorbit_id = id, title = title, display_title = title, author = authors,
                    filepath = (type(fp) == "string" and fp ~= "") and fp or nil,
                    cover_image_path = BoThumbs.path and BoThumbs.path(entry) or nil,
                    description = description ~= "" and description or nil }
            end
            local extra
            if opts.remove_label and type(opts.on_remove) == "function" then
                extra = { { text = opts.remove_label, callback = function() pcall(opts.on_remove) end } }
            end
            local sheet_opts = { detail = BoThumbs.detailOf and BoThumbs.detailOf(id) or nil, extra = extra,
                flash = type(O.cfg) == "table" and O.cfg.flash_download_menu or nil,
                on_downloaded = function() if type(opts.on_downloaded) == "function" then pcall(opts.on_downloaded) end end }
            local okS, shown, sheet = pcall(O.bookSheet, book(), sheet_opts)
            if okS and shown then
                -- BookOrbit's details not in yet (Wi-Fi on): shown again once they are.
                -- 1.0.42: not for a book on the device (its file gives the format and size);
                -- after the sheet is on screen (the fetch holds the screen while it runs);
                -- drawn again in place, without flashes
                local on_dev = type(fp) == "string" and fp ~= ""
                if not sheet_opts.detail and not on_dev and BoThumbs.fetchDetail then
                    local function isUp()
                        local st = UIManager._window_stack or {}
                        for i = 1, #st do
                            if st[i].widget == sheet then return true end
                        end
                        return false
                    end
                    UIManager:scheduleIn(0.4, function()
                        if not (sheet and isUp()) then return end
                        BoThumbs.fetchDetail(id, function(body)
                            if not (sheet and isUp()) then return end
                            sheet_opts.detail = body
                            sheet_opts.replaces = sheet
                            local okR, shownR, sheetR = pcall(O.bookSheet, book(), sheet_opts)
                            sheet_opts.replaces = nil
                            if okR and shownR then sheet = sheetR end
                        end)
                    end)
                end
                return
            end
        end
    end

    local sw, sh = Screen:getWidth(), Screen:getHeight()
    -- 1.0.42: a sheet across the screen (was a card, 86%)
    local dlg_w = sw - Screen:scaleBySize(16) - 2 * Size.border.window
    local pad = Screen:scaleBySize(14)
    local cover_h = Screen:scaleBySize(110)
    local cover_w = math.floor(cover_h * 2 / 3)
    local text_w = dlg_w - pad * 3 - cover_w

    local title_face  = Font:getFace("smalltfont")
    local author_face = Font:getFace("cfont", 15)
    local status_face = Font:getFace("cfont", 14)
    local desc_face   = Font:getFace("cfont", 14)

    -- Cover (display only — no gesture handlers)
    local cover_widget
    local okb, SH = suiRequire("modules/module_books_shared")
    if on_device and type(fp) == "string" and fp ~= "" and okb and type(SH) == "table" then
        if type(SH.getBookCover) == "function" then
            cover_widget = SH.getBookCover(fp, cover_w, cover_h)
        end
        if not cover_widget and type(SH.coverPlaceholder) == "function" then
            cover_widget = SH.coverPlaceholder(title, authors, cover_w, cover_h)
        end
    end
    -- 1.0.31: a BookOrbit book not on the device: its cached BookOrbit cover
    local bo_id = is_bo and type(entry) == "table" and tonumber(entry.id) or nil
    if not cover_widget and bo_id and BoThumbs.path then
        local tp = BoThumbs.path(entry)
        if tp then
            local okI, ImageWidget = pcall(require, "ui/widget/imagewidget")
            if okI then
                local okW, w = pcall(function()
                    return FrameContainer:new{ bordersize = Size.border.thin, padding = 0, margin = 0,
                        ImageWidget:new{ file = tp, width = cover_w - 2 * Size.border.thin,
                            height = cover_h - 2 * Size.border.thin, scale_factor = 0 } }
                end)
                if okW then cover_widget = w end
            end
        elseif BoThumbs.fetchItems and not opts._tw_cover_tried then
            opts._tw_cover_tried = true
            BoThumbs.fetchItems({ entry }, function()
                for _i, e in ipairs(UIManager._window_stack or {}) do
                    if type(e.widget) == "table" and e.widget.name == "sui_sidepanel_compact_detail" then
                        UIManager:close(e.widget)
                        return showCompactBookDetail(hs, opts)
                    end
                end
            end)
        end
    end
    if not cover_widget and okb and type(SH) == "table" and type(SH.coverPlaceholder) == "function" then
        cover_widget = SH.coverPlaceholder(title, authors, cover_w, cover_h)
    end
    if not cover_widget then
        cover_widget = FrameContainer:new{
            bordersize = Size.border.thin, padding = 0,
            dimen = Geom:new{ w = cover_w, h = cover_h },
            VerticalSpan:new{ width = cover_h - 2 },
        }
    end

    local meta = VerticalGroup:new{ align = "left" }
    meta[#meta + 1] = TextBoxWidget:new{
        text = title, face = title_face, bold = true, width = text_w,
        height = title_face.size * 2.8, height_adjust = true,
        height_overflow_show_ellipsis = true,
    }
    if authors ~= "" then
        meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(3) }
        meta[#meta + 1] = TextWidget:new{ text = authors, face = author_face, max_width = text_w }
    end
    if status_text then
        meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(4) }
        meta[#meta + 1] = TextWidget:new{ text = status_text, face = status_face, max_width = text_w }
    end
    -- 1.0.31: what BookOrbit knows about it (series, year, pages, the file)
    local bod = bo_id and BoThumbs.detailOf and BoThumbs.detailOf(bo_id) or nil
    if type(bod) == "table" then
        local bits = {}
        if type(bod.seriesName) == "string" and bod.seriesName ~= "" then
            local n = tonumber(bod.seriesIndex)
            bits[#bits + 1] = n and string.format("%s #%s", bod.seriesName, n == math.floor(n) and tostring(math.floor(n)) or tostring(n)) or bod.seriesName
        end
        if bod.publishedYear then bits[#bits + 1] = tostring(bod.publishedYear) end
        if tonumber(bod.pageCount) then bits[#bits + 1] = string.format(_("%d pages"), tonumber(bod.pageCount)) end
        if not on_device then
            local fl = BoThumbs.fileLabel(BoThumbs.pickFile(bod))
            if fl and fl ~= "" then bits[#bits + 1] = fl end
        end
        if #bits > 0 then
            meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(3) }
            meta[#meta + 1] = TextBoxWidget:new{ text = table.concat(bits, " · "), face = status_face, width = text_w,
                height = status_face.size * 2.6, height_adjust = true, height_overflow_show_ellipsis = true }
        end
        if description == "" and type(bod.description) == "string" then
            description = bod.description:gsub("<[^>]+>", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
            if #description > 220 then description = description:sub(1, 217) .. "…" end
        end
    elseif bo_id and BoThumbs.fetchDetail and not opts._tw_detail_tried then
        -- shown now; redrawn once BookOrbit's page data is in
        opts._tw_detail_tried = true
        BoThumbs.fetchDetail(bo_id, function()
            for _i, e in ipairs(UIManager._window_stack or {}) do
                if type(e.widget) == "table" and e.widget.name == "sui_sidepanel_compact_detail" then
                    UIManager:close(e.widget)
                    return showCompactBookDetail(hs, opts)
                end
            end
        end)
    end

    local top = HorizontalGroup:new{ align = "center",
        cover_widget,
        HorizontalSpan:new{ width = pad },
        meta,
    }

    local content = VerticalGroup:new{ align = "center", top }
    if description ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(10) }
        content[#content + 1] = TextBoxWidget:new{
            text = description,
            face = desc_face,
            width = dlg_w - pad * 2,
            height = desc_face.size * 4.2,
            height_adjust = true,
            height_overflow_show_ellipsis = true,
        }
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(12) }

    local open_enabled = type(fp) == "string" and fp ~= ""
    local bo_id = entry and entry.id
    local show_bo_btn = is_bo and type(bo_id) ~= "nil" and bookOrbitInstalled()

    local dlg, frame   -- frame: the dialog card, built below
    local function closeDlg()
        if not dlg then return end
        -- Refresh only the dialog card area (not the whole screen) to clear
        -- the e-ink ghost without a full-screen flash.
        local region = (frame and frame.dimen) or dlg.dimen
        UIManager:close(dlg, "ui", region)
        if region then
            UIManager:setDirty("all", function() return "ui", region end)
        end
    end

    -- 1.0.42 (TK, m45d): OrbitShelf's look: a sheet from the bottom, a section per kind of
    -- thing (Get it, This book), pill buttons; black and white, Cancel at the bottom
    local get, this = {}, {}
    -- 1.0.31: not on the device: Download, straight from BookOrbit (1.0.42: always just
    -- "Download"; the format and size are on the line above)
    if is_bo and not open_enabled and bo_id and bookOrbitInstalled() then
        get[#get + 1] = {
            text = _("Download"), fill = true,
            callback = function()
                closeDlg()
                BoThumbs.download({ id = bo_id, title = title }, function()
                    if type(opts.on_downloaded) == "function" then pcall(opts.on_downloaded) end
                end)
            end,
        }
    else
        -- 1.0.32: says what opening it means: Read, Continue Reading or Read Again
        local open_text = _("Open")
        if not open_enabled and orbitShelfOff() then open_text = _("Not on this Kobo") end
        if open_enabled then
            if status == "complete" or (percent and percent >= 1) then open_text = _("Read Again")
            elseif percent and percent > 0 then open_text = _("Continue Reading")
            else open_text = _("Read") end
        end
        get[#get + 1] = {
            text = open_text, fill = true,
            enabled = open_enabled,
            callback = function()
                closeDlg()
                if open_enabled then
                    local open_fn = hs and hs._ctx_cache and hs._ctx_cache.open_fn
                    if type(open_fn) == "function" then
                        open_fn(fp)
                    else
                        require("apps/reader/readerui"):showReader(fp)
                    end
                end
            end,
        }
    end
    -- 1.0.32: a BookOrbit book on the device can go again (it stays in
    -- BookOrbit): KOReader's own delete, which also clears its sidecar
    if is_bo and open_enabled and bookOrbitInstalled() then
        get[#get + 1] = {
            text = _("Remove From Device"),
            callback = function()
                closeDlg()
                local FM = require("apps/filemanager/filemanager")
                local fm = FM and FM.instance
                if fm and type(fm.showDeleteFileDialog) == "function" then
                    fm:showDeleteFileDialog(fp, function()
                        if G_reader_settings and bo_id then
                            local mine = G_reader_settings:readSetting("simpleui_sidepanel_bo_local")
                            if type(mine) == "table" and mine[tostring(bo_id)] then
                                mine[tostring(bo_id)] = nil
                                G_reader_settings:saveSetting("simpleui_sidepanel_bo_local", mine)
                            end
                        end
                        pcall(onDeviceByBookId, true)
                        if type(opts.on_downloaded) == "function" then pcall(opts.on_downloaded) end
                    end)
                else
                    UIManager:show(require("ui/widget/infomessage"):new{ text = _("Open the file browser to remove this book.") })
                end
            end,
        }
    end
    if opts.remove_label and type(opts.on_remove) == "function" then
        get[#get + 1] = {
            text = opts.remove_label,
            callback = function() closeDlg() pcall(opts.on_remove) end,
        }
    end
    -- 1.0.39: the Book Page button whenever OrbitShelf is installed (was: only with Use BookOrbit off)
    if bookPageHS() and (open_enabled or (bo_id and not orbitShelfOff())) then
        this[#this + 1] = {
            text = _("Book Page"), fill = true,
            callback = function()
                closeDlg()
                UIManager:nextTick(function() openBookPage(open_enabled and fp or nil, bo_id) end)
            end,
        }
    end
    if show_bo_btn then
        this[#this + 1] = {
            text = _("Open In BookOrbit"),
            callback = function()
                closeDlg()
                if hs then hs._navbar_closing_intentionally = true end
                UIManager:nextTick(function()
                    local ok = openBoBookDetail(bo_id, title)
                    if hs then hs._navbar_closing_intentionally = nil end
                    if not ok then
                        panelNote(_("Could not open BookOrbit. Is the plugin installed and signed in?"))
                    end
                end)
            end,
        }
    end

    local INK, PAPER = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
    local RULE, DIM = Blitbuffer.COLOR_LIGHT_GRAY, Blitbuffer.COLOR_DARK_GRAY
    local function px(v) return Screen:scaleBySize(v) end
    local sheet_w = sw - 2 * px(8)
    local in_w = sheet_w - 2 * pad - 2 * Size.border.window
    local taps = {}
    local function tapped(w, cb)
        local box = InputContainer:new{ dimen = Geom:new{ w = w:getSize().w, h = w:getSize().h }, w }
        taps[#taps + 1] = { box = box, cb = cb }
        return box
    end
    local function pill(p)
        local enabled = p.enabled ~= false
        local t = TextWidget:new{ text = p.text, face = Font:getFace("cfont", 16), bold = true,
            fgcolor = (p.fill and enabled) and PAPER or (enabled and INK or DIM), max_width = in_w - px(60) }
        local h = t:getSize().h + px(16)
        local f = FrameContainer:new{ radius = math.floor(h / 2), bordersize = px(2), color = enabled and INK or DIM,
            background = (p.fill and enabled) and INK or PAPER, padding = 0, padding_left = px(20), padding_right = px(20),
            padding_top = px(8), padding_bottom = px(8), margin = 0, t }
        return enabled and tapped(f, p.callback) or f
    end
    local function pillRows(list, w)
        local g = VerticalGroup:new{ align = "left" }
        local row, used = HorizontalGroup:new{ align = "center" }, 0
        for i = 1, #list do
            local p = pill(list[i])
            local pw = p:getSize().w
            if used > 0 and used + px(10) + pw > w then
                g[#g + 1] = row
                g[#g + 1] = VerticalSpan:new{ width = px(8) }
                row, used = HorizontalGroup:new{ align = "center" }, 0
            end
            if used > 0 then row[#row + 1] = HorizontalSpan:new{ width = px(10) } used = used + px(10) end
            row[#row + 1] = p
            used = used + pw
        end
        if #row > 0 then g[#g + 1] = row end
        return g
    end
    local function section(head, list, chip, strong)
        local w = in_w - 2 * px(14)
        local g = VerticalGroup:new{ align = "left",
            TextWidget:new{ text = head, face = Font:getFace("cfont", 12), bold = true, fgcolor = DIM, max_width = w } }
        if chip then
            g[#g + 1] = VerticalSpan:new{ width = px(8) }
            g[#g + 1] = FrameContainer:new{ radius = px(12), bordersize = px(1), color = INK, padding = 0,
                padding_left = px(10), padding_right = px(10), padding_top = px(2), padding_bottom = px(2), margin = 0,
                TextWidget:new{ text = chip, face = Font:getFace("cfont", 13), bold = true, max_width = w - px(24) } }
        end
        g[#g + 1] = VerticalSpan:new{ width = px(10) }
        g[#g + 1] = pillRows(list, w)
        return FrameContainer:new{ width = in_w, radius = px(16), bordersize = strong and px(2) or px(1),
            color = strong and INK or RULE, padding = px(14), margin = 0, g }
    end
    local upper = function(x) return (tostring(x):upper()) end
    content[#content + 1] = section(upper(_("Get it")), get,
        is_bo and (on_device and _("On this device") or _("Not on this device")) or nil, true)
    if #this > 0 then
        content[#content + 1] = VerticalSpan:new{ width = px(10) }
        content[#content + 1] = section(upper(_("This book")), this)
    end
    content[#content + 1] = VerticalSpan:new{ width = px(12) }
    local ct = TextWidget:new{ text = _("Cancel"), face = Font:getFace("cfont", 16), bold = true }
    local cancel_h = ct:getSize().h + px(16)
    content[#content + 1] = tapped(FrameContainer:new{ width = in_w, radius = math.floor(cancel_h / 2), bordersize = px(2),
        color = INK, padding = 0, padding_top = px(8), padding_bottom = px(8), margin = 0,
        CenterContainer:new{ dimen = Geom:new{ w = in_w - px(4), h = ct:getSize().h }, ct } }, function() closeDlg() end)

    frame = FrameContainer:new{
        width = sheet_w,
        background = PAPER,
        bordersize = Size.border.window,
        radius = px(22),
        padding = pad,
        padding_bottom = pad + px(14),
        margin = 0,
        content,
    }

    local BottomContainer = require("ui/widget/container/bottomcontainer")
    dlg = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh },
        -- 1.0.39: not modal, so KOReader's screenshot dialog (and other popups) show on top
        name = "sui_sidepanel_compact_detail",
        BottomContainer:new{
            dimen = Geom:new{ w = sw, h = sh + px(14) },
            frame,
        },
    }

    -- a pill tapped runs its callback; outside the sheet closes it (Cancel)
    dlg.ges_events = {
        TapClose = { GestureRange:new{ ges = "tap", range = function() return dlg.dimen end } },
    }
    function dlg:onTapClose(_arg, ges)
        if not ges or not ges.pos then return true end
        for i = 1, #taps do
            local d = taps[i].box.dimen
            if d and d.x and ges.pos:intersectWith(d) then
                pcall(taps[i].cb)
                return true
            end
        end
        if frame.dimen and not frame.dimen:contains(ges.pos) then
            closeDlg()
        end
        return true
    end

    UIManager:show(dlg)
end

local function openTBRPanel(hs, view, switching, reuse)
    if tbr_panel_open and not reuse then return end
    -- Apply the configured default view on every open, unless set to "last"
    -- (which keeps wherever you left off — still clamped to an available view).
    local dv = cfg.tbr_panel_view
    if switching then
        -- switching views inside an open panel: keep the view asked for
    elseif dv == "last" then
        -- keep tbr_panel_view as-is (where you left off)
    elseif dv == "history" then
        tbr_panel_view = "history"
    elseif viewIsAvailable(dv) then
        tbr_panel_view = dv
    else
        tbr_panel_view = firstAvailableView()
    end
    -- a view switch has already set where "back" goes (history icon);
    -- overwriting it here made back from History land on History again
    if not switching then tbr_panel_prev_view = tbr_panel_view end
    tbr_panel_view = view or tbr_panel_view or firstAvailableView()
    -- Always land on a view that is still enabled
    if tbr_panel_view ~= "history" and not viewIsAvailable(tbr_panel_view) then
        tbr_panel_view = firstAvailableView()
    end
    if not switching then pcall(noteEmptyCollections) end
    if not switching and not reuse and BoThumbs.reset then BoThumbs.reset() end
    local side = cfg.tbr_panel
    local UIManager       = require("ui/uimanager")
    local InputContainer  = require("ui/widget/container/inputcontainer")
    local FrameContainer  = require("ui/widget/container/framecontainer")
    local VerticalGroup   = require("ui/widget/verticalgroup")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local VerticalSpan    = require("ui/widget/verticalspan")
    local HorizontalSpan  = require("ui/widget/horizontalspan")
    local LineWidget      = require("ui/widget/linewidget")
    local TextWidget      = require("ui/widget/textwidget")
    local TextBoxWidget   = require("ui/widget/textboxwidget")
    local Font            = require("ui/font")
    local Geom            = require("ui/geometry")
    local GestureRange    = require("ui/gesturerange")
    local Size            = require("ui/size")
    local Blitbuffer      = require("ffi/blitbuffer")

    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local pw = math.floor(sw * 0.42)
    local px = (side == "left") and 0 or (sw - pw)
    local panel_dimen = Geom:new{ x = px, y = 0, w = pw, h = sh }
    local pad = Screen:scaleBySize(14)
    local cover_h = Screen:scaleBySize(96)
    local cover_w = math.floor(cover_h * 2 / 3)
    local text_w = pw - pad * 3 - cover_w
    -- View: "tbr" (To Be Read), "new" (Newly Added), "history" (Recent History)
    local view = tbr_panel_view
    local coll_name = view:sub(1, 5) == "coll:" and view:sub(6) or nil
    -- 1.0.39: Use BookOrbit off (OrbitShelf): a BookOrbit view shows this device's nearest one
    -- until it's on again (the saved view stays as it was). 1.0.40 (TK): BookOrbit's Newly
    -- Added -> Newly Added (was To Be Read); a BookOrbit list -> To Be Read; History follows
    -- its own source (this device's with BookOrbit off)
    if view:sub(1, 3) == "bo:" and orbitShelfOff() then view = (view == "bo:new") and "new" or "tbr" end
    local bo_view = (view:sub(1, 3) == "bo:") and view or nil
    local list, view_title
    if coll_name then
        list = collList(coll_name)
        view_title = collLabel(coll_name)
    elseif bo_view == "bo:new" then
        list = type(boNewList) == "function" and boNewList() or {}
        view_title = _("BookOrbit Newly Added")
    elseif bo_view then
        local id = bo_view:sub(4)
        list = type(boCollList) == "function" and boCollList(id) or {}
        view_title = type(boLabel) == "function" and boLabel(id) or id
    elseif view == "new" then
        list = newBooksList()
        view_title = _("Newly Added")
    elseif view == "history" then
        if cfg.history_source == "bookorbit" and bookOrbitInstalled()
                and type(boHistoryList) == "function" then
            list = boHistoryList() or {}
            view_title = _("History · BookOrbit")
        else
            list = historyList()
            view_title = _("History")
        end
    else
        list = tbrList()
        view_title = _("To Be Read")
    end
    local changed = false

    local root
    if reuse then
        root = reuse
        for k = #root, 1, -1 do root[k] = nil end
    else
        -- 1.0.44: not modal (KOReader keeps modal windows above the rest, so the
        -- screenshot dialog and other popups opened while the panel is up went under it)
        root = InputContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh },
            name = "sui_tbr_panel",
        }
    end
    -- close(true): only to reopen in another view right away. No refresh
    -- here: the new view's own refresh covers the same area.
    local function close(for_switch)
        tbr_panel_open = false
        tbr_panel_root = nil
        -- a pending BookOrbit refresh has nothing to redraw now
        if bo_refresh_task and not for_switch then
            UIManager:unschedule(bo_refresh_task)
            bo_refresh_task = nil
        end
        if not for_switch then bo_refreshed_open = false end
        if for_switch then
            UIManager:close(root)
            return
        end
        UIManager:close(root, "full", panel_dimen)
        if changed and hs and type(hs._refreshImmediate) == "function" then
            pcall(hs._refreshImmediate, hs, false)   -- the home's TBR module catches up
        end
    end
    local function showAll()
        close()
        if bo_view and type(openBoInCatalog) == "function" then
            if hs then hs._navbar_closing_intentionally = true end
            if bo_view == "bo:new" then
                openBoInCatalog(nil, view_title, { sort = "recently_added" })
            else
                openBoInCatalog(bo_view:sub(4), view_title)
            end
            if hs then hs._navbar_closing_intentionally = nil end
            return
        end
        local FM = package.loaded["apps/filemanager/filemanager"]
        local fm = type(FM) == "table" and FM.instance
        if not (fm and fm.collections and type(fm.collections.onShowColl) == "function") then return end
        if hs then hs._navbar_closing_intentionally = true end
        pcall(fm.collections.onShowColl, fm.collections, coll_name or TBR_COLL)
        if hs then hs._navbar_closing_intentionally = nil end
        local bm = fm.collections.booklist_menu
        if type(bm) == "table" and type(bm.close_callback) == "function" then
            bm.onReturn = function()
                bm.close_callback()
                pcall(showSimpleUIHome)
            end
        end
    end

    local title_face = Font:getFace("smalltfont")
    local author_face = Font:getFace("cfont", 16)
    local head_face = Font:getFace("tfont", 22)
    local group = VerticalGroup:new{ align = "left" }
    -- Header: title on the left, history icon on the right (top-right)
    local title_text = (#list > 0) and string.format("%s (%d)", view_title, #list) or view_title
    -- 1.0.17: the whole title shows. 22, or 20 if that fits one line;
    -- longer, it wraps onto two lines at full size (22), and only a title
    -- longer than two lines is cut.
    local title_avail = pw - pad * 3 - Screen:scaleBySize(32)
    local title_widget
    for _i, size in ipairs({ 22, 20 }) do
        local tw = TextWidget:new{ text = title_text, face = Font:getFace("tfont", size), bold = true }
        if tw:getSize().w <= title_avail then title_widget = tw break end
        tw:free()
    end
    if not title_widget then
        -- 1.0.19: measured by the text box itself. Its lines are taller than a
        -- plain text line, so "two plain lines" only held one and the title was
        -- still cut after a word or two.
        title_widget = TextBoxWidget:new{ text = title_text, face = head_face, bold = true, width = title_avail }
        local lh = tonumber(title_widget.line_height_px)
        if lh and lh > 0 and title_widget:getSize().h > lh * 2 + 1 then
            title_widget:free()
            title_widget = TextBoxWidget:new{
                text = title_text, face = head_face, bold = true, width = title_avail,
                height = lh * 2, height_overflow_show_ellipsis = true,
            }
        end
    end
    -- Header icon (top-right): context-aware.
    -- In TBR/New views: SimpleUI's history.svg → tap goes to History.
    -- In History view: "<" text → tap goes back to previous view.
    -- (back.svg doesn't load reliably on-device; text always renders.)
    local hist_size = Screen:scaleBySize(28)
    local IconWidget = require("ui/widget/iconwidget")
    local is_history_view = (view == "history")
    local hist_icon_path = nil
    if not is_history_view then
        -- Use SimpleUI's own path resolver for the absolute plugin directory.
        local okp, SuiPaths = pcall(require, "infra/sui_paths")
        if okp and type(SuiPaths) == "table" and type(SuiPaths.getPluginDir) == "function" then
            local okd, pdir = pcall(SuiPaths.getPluginDir)
            if okd and type(pdir) == "string" and pdir ~= "" then
                local p = pdir .. "icons/history.svg"
                local lfs = require("libs/libkoreader-lfs")
                if lfs.attributes(p, "mode") == "file" then hist_icon_path = p end
            end
        end
    end
    local hist_icon_child
    if not is_history_view and hist_icon_path then
        hist_icon_child = IconWidget:new{ file = hist_icon_path, width = hist_size, height = hist_size }
    elseif is_history_view then
        -- Simple text back arrow; always renders on Kobo
        hist_icon_child = TextWidget:new{
            text = "<", face = Font:getFace("tfont", 24), bold = true,
        }
    else
        hist_icon_child = VerticalSpan:new{ width = hist_size }
    end
    local hist_icon = InputContainer:new{
        dimen = Geom:new{ w = hist_size, h = hist_size },
        hist_icon_child,
    }
    hist_icon.ges_events = {
        TapHist = { GestureRange:new{ ges = "tap", range = hist_icon.dimen } },
    }
    function hist_icon:onTapHist()
        local v = tbr_panel_view
        if v == "history" then
            -- back to the view we came from
            tbr_panel_view = tbr_panel_prev_view
        else
            -- remember where we were, go to history
            tbr_panel_prev_view = v
            tbr_panel_view = "history"
        end
        openTBRPanel(hs, tbr_panel_view, true, root)
        return true
    end
    local header = HorizontalGroup:new{ align = "center" }
    header[#header + 1] = title_widget
    header[#header + 1] = HorizontalSpan:new{ width = pad }
    header[#header + 1] = hist_icon
    group[#group + 1] = header
    group[#group + 1] = VerticalSpan:new{ width = pad }
    if #list == 0 then
        local empty_text
        if view == "new" then
            empty_text = _("No new books. Add books to your library and they'll show up here.")
        elseif view == "history" then
            empty_text = _("No reading history yet. Open a book and it'll show up here.")
        elseif bo_view then
            empty_text = _("No books in this BookOrbit list (or could not load them).")
        else
            empty_text = _("Nothing here yet. Hold a book in Bookshelf and choose To Be Read to add it.")
        end
        group[#group + 1] = TextBoxWidget:new{
            text = empty_text,
            face = author_face, width = pw - pad * 2,
        }
    end
    -- Open the BookOrbit detail page for this book (download / formats live there)
    local function openBoDetail(entry)
        local title = (entry and entry.title) or _("Book")
        local id = entry and entry.id
        close()  -- dismiss side panel before BookOrbit UI
        if hs then hs._navbar_closing_intentionally = true end
        -- nextTick so the panel close/paint finishes before BookOrbit opens
        UIManager:nextTick(function()
            local ok = openBoBookDetail(id, title)
            if hs then hs._navbar_closing_intentionally = nil end
            if not ok then
                panelNote(_("Could not open BookOrbit. Is the plugin installed and signed in?"))
            end
        end)
    end

    local SH
    for i = 1, math.min(TBR_ROWS, #list) do
        local item = list[i]
        local history_is_bo = (view == "history" and cfg.history_source == "bookorbit"
                and bookOrbitInstalled() and type(item) == "table")
        local is_bo = (bo_view or history_is_bo) and type(item) == "table"
        local fp, title, authors, percent, status, on_device
        if is_bo then
            fp = liveBookPath(item.id, item.path)
            item.path = fp
            title = item.title or _("Untitled")
            authors = item.authors or ""
            on_device = type(fp) == "string" and fp ~= ""
            if on_device then
                local t2, a2, sh2, p2, s2 = bookMeta(fp)
                SH = SH or sh2
                if t2 and t2 ~= "" then title = t2 end
                if a2 and a2 ~= "" then authors = a2 end
                percent, status = p2, s2
            end
        else
            fp = item
            local sh_mod
            title, authors, sh_mod, percent, status = bookMeta(fp)
            SH = SH or sh_mod
            on_device = true
        end
        local cover
        if on_device and fp then
            cover = SH and SH.getBookCover and SH.getBookCover(fp, cover_w, cover_h)
            -- 1.0.42 (TK): a BookOrbit book just downloaded has no cover from the file
            -- yet: BookOrbit's saved one below until KOReader has it
            if not cover and not is_bo and SH and SH.coverPlaceholder then
                cover = SH.coverPlaceholder(title, authors, cover_w, cover_h)
            end
        end
        -- 1.0.30: a BookOrbit book not on this device: its cover from
        -- BookOrbit's own cover cache (fetched when it isn't there yet)
        local tp = not cover and is_bo and BoThumbs.path and BoThumbs.path(item) or nil
        if not cover and is_bo and (tp or not on_device) and BoThumbs.path then
            if tp then
                local okI, ImageWidget = pcall(require, "ui/widget/imagewidget")
                if okI then
                    local okW, w = pcall(function()
                        return FrameContainer:new{ bordersize = Size.border.thin, padding = 0, margin = 0,
                            ImageWidget:new{ file = tp, width = cover_w - 2 * Size.border.thin,
                                height = cover_h - 2 * Size.border.thin, scale_factor = 0 } }
                    end)
                    if okW then cover = w end
                end
            elseif BoThumbs.want then
                BoThumbs.want(item)
            end
        end
        if not cover and SH and SH.coverPlaceholder then
            cover = SH.coverPlaceholder(title, authors, cover_w, cover_h)
        end
        cover = cover or FrameContainer:new{ bordersize = Size.border.thin, padding = 0,
            dimen = Geom:new{ w = cover_w, h = cover_h }, VerticalSpan:new{ width = cover_h - 2 } }
        -- BookOrbit: same on-device / download corner mark as the catalog cover
        if is_bo then
            local lfs = require("libs/libkoreader-lfs")
            local icon_name = on_device and "bookorbit.on-device.svg" or "bookorbit.download.svg"
            local icon_path = "plugins/bookorbit.koplugin/assets/" .. icon_name
            if lfs.attributes(icon_path, "mode") ~= "file" then
                -- older plugin layout kept assets next to the plugin root
                icon_path = "plugins/bookorbit.koplugin/" .. icon_name
            end
            if lfs.attributes(icon_path, "mode") == "file" then
                local IconWidget = require("ui/widget/iconwidget")
                local OverlapGroup = require("ui/widget/overlapgroup")
                local BottomContainer = require("ui/widget/container/bottomcontainer")
                local RightContainer = require("ui/widget/container/rightcontainer")
                local icon_sz = Screen:scaleBySize(22)
                local pad_i = Screen:scaleBySize(3)
                local badge_icon = IconWidget:new{
                    file = icon_path, width = icon_sz, height = icon_sz,
                }
                cover = OverlapGroup:new{
                    dimen = Geom:new{ w = cover_w, h = cover_h },
                    cover,
                    BottomContainer:new{
                        dimen = Geom:new{ w = cover_w, h = cover_h },
                        RightContainer:new{
                            dimen = Geom:new{ w = cover_w, h = icon_sz + pad_i },
                            HorizontalGroup:new{
                                badge_icon,
                                HorizontalSpan:new{ width = pad_i },
                            },
                        },
                    },
                }
            end
        end
        local meta = VerticalGroup:new{ align = "left",
            TextBoxWidget:new{ text = title, face = title_face, bold = true, width = text_w,
                               height = title_face.size * 3, height_adjust = true, height_overflow_show_ellipsis = true },
        }
        if authors ~= "" then
            meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(4) }
            meta[#meta + 1] = TextWidget:new{ text = authors, face = author_face, max_width = text_w }
        end
        if is_bo then
            local badge = on_device and _("On device") or _("Not on device · tap to download")
            meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(4) }
            meta[#meta + 1] = TextWidget:new{ text = badge, face = author_face, max_width = text_w }
        end
        if view == "history" then
            local prog_text
            if status == "complete" or (percent and percent >= 1) then
                prog_text = _("Completed")
            elseif percent and percent > 0 then
                prog_text = string.format(_("%d%% read"), math.floor(percent * 100))
            else
                prog_text = _("Not started")
            end
            meta[#meta + 1] = VerticalSpan:new{ width = Screen:scaleBySize(4) }
            meta[#meta + 1] = TextWidget:new{ text = prog_text, face = author_face, max_width = text_w }
        end
        local row = InputContainer:new{
            dimen = Geom:new{ w = pw - pad * 2, h = cover_h },
            HorizontalGroup:new{ align = "center", cover, HorizontalSpan:new{ width = pad }, meta },
        }
        row.ges_events = {
            TapRow  = { GestureRange:new{ ges = "tap",  range = function() return row.dimen end } },
            HoldRow = { GestureRange:new{ ges = "hold", range = function() return row.dimen end } },
        }
        if is_bo then
            local entry = item
            function row:onTapRow()
                showCompactBookDetail(hs, {
                    title = title, authors = authors, fp = fp, entry = entry,
                    percent = percent, status = status, on_device = on_device,
                    is_bo = true,
                })
                return true
            end
            -- 1.0.39 (TK): hold opens OrbitShelf's Book Page when it's installed (the book on
            -- the device, else the BookOrbit book); without it, BookOrbit's book detail
            function row:onHoldRow()
                if bookPageHS() then
                    close()
                    UIManager:nextTick(function()
                        if not openBookPage(fp, entry and entry.id) then openBoDetail(entry) end
                    end)
                    return true
                end
                openBoDetail(entry)
                return true
            end
        else
            function row:onTapRow()
                showCompactBookDetail(hs, {
                    title = title, authors = authors, fp = fp, entry = nil,
                    percent = percent, status = status, on_device = true,
                    is_bo = false,
                    -- 1.0.39: Remove From To Be Read / a collection lives here now that
                    -- hold opens the Book Page
                    remove_label = (view == "tbr" or coll_name) and bookPageHS() and string.format(_("Remove from %s"),
                        coll_name and collLabel(coll_name) or _("To Be Read")) or nil,
                    on_remove = function()
                        if coll_name then collRemove(fp, coll_name) else tbrRemove(fp) end
                        changed = true
                        close()
                        UIManager:nextTick(function() openTBRPanel(hs, tbr_panel_view, true) end)
                    end,
                })
                return true
            end
            function row:onHoldRow()
                -- 1.0.39 (TK): hold opens OrbitShelf's Book Page when it's installed
                -- (Remove From To Be Read moves to the tap window)
                if bookPageHS() and type(fp) == "string" and fp ~= "" then
                    close()
                    UIManager:nextTick(function() openBookPage(fp) end)
                    return true
                end
                if view ~= "tbr" and not coll_name then return false end
                local ButtonDialog = require("ui/widget/buttondialog")
                local dlg
                dlg = ButtonDialog:new{
                    title = title, title_align = "center",
                    buttons = {
                        {{ text = string.format(_("Remove from %s"), coll_name and collLabel(coll_name) or _("To Be Read")),
                           callback = function()
                            UIManager:close(dlg)
                            if coll_name then collRemove(fp, coll_name) else tbrRemove(fp) end
                            changed = true
                            close()
                            UIManager:nextTick(function() openTBRPanel(hs, tbr_panel_view, true) end)
                        end }},
                        {{ text = _("Cancel"), callback = function() UIManager:close(dlg) end }},
                    },
                }
                UIManager:show(dlg)
                return true
            end
        end
        group[#group + 1] = row
        group[#group + 1] = VerticalSpan:new{ width = pad }
        group[#group + 1] = LineWidget:new{ dimen = Geom:new{ w = pw - pad * 2, h = Size.line.thin } }
        group[#group + 1] = VerticalSpan:new{ width = pad }
    end
    if (view == "tbr" or coll_name) and #list > TBR_ROWS then
        local more = InputContainer:new{
            dimen = Geom:new{ w = pw - pad * 2, h = Screen:scaleBySize(40) },
            TextWidget:new{ text = string.format(_("Show all (%d)"), #list) .. "  \226\128\186",
                            face = title_face, bold = true },
        }
        more.ges_events = { TapMore = { GestureRange:new{ ges = "tap", range = function() return more.dimen end } } }
        function more:onTapMore() showAll() return true end
        group[#group + 1] = more
    end

    -- View indicators at the bottom: 2 dots for the swipeable views
    -- (To Be Read / Newly Added). Filled dot = current view.
    -- History is tap-only via the icon, not swipeable.
    -- Same drawn-dot style as Currently Reading.
    local views = panelViews()
    local cur
    for i, v in ipairs(views) do if v == view then cur = i end end
    if cur then
    do
        local dots = HorizontalGroup:new{ align = "center" }
        local dot_r = Screen:scaleBySize(4)
        local dot_gap = Screen:scaleBySize(10)
        for i = 1, #views do
            local dot = InputContainer:new{
                dimen = Geom:new{ w = dot_r * 2, h = dot_r * 2 },
            }
            local filled = (i == cur)
            dot.paintTo = function(self, bb, x, y)
                local cx, cy = x + dot_r, y + dot_r
                local col = Blitbuffer.COLOR_BLACK
                if filled then
                    -- filled circle
                    for dy = -dot_r, dot_r do
                        local hw = math.floor(math.sqrt(dot_r * dot_r - dy * dy))
                        bb:paintRect(cx - hw, cy + dy, hw * 2, 1, col)
                    end
                else
                    -- outline circle (8 segments)
                    for s = 0, 7 do
                        local a1, a2 = (s * 2 * math.pi) / 8, ((s + 1) * 2 * math.pi) / 8
                        local x1, y1 = cx + dot_r * math.cos(a1), cy + dot_r * math.sin(a1)
                        local x2, y2 = cx + dot_r * math.cos(a2), cy + dot_r * math.sin(a2)
                        bb:paintRect(math.min(x1, x2), math.min(y1, y2),
                                     math.abs(x2 - x1) + 2, math.abs(y2 - y1) + 2, col)
                    end
                end
            end
            dots[#dots + 1] = dot
            if i < #views then dots[#dots + 1] = HorizontalSpan:new{ width = dot_gap } end
        end
        group[#group + 1] = VerticalSpan:new{ width = pad }
        group[#group + 1] = dots
    end
    end

    local frame = FrameContainer:new{
        width = pw, height = sh,
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0, padding = pad, margin = 0,
        group,
    }
    local edge = LineWidget:new{ dimen = Geom:new{ w = Size.border.thick, h = sh } }
    root[1] = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, frame }
    -- 1.0.43 (TK, m51): a gear at the bottom right opens the settings window (with
    -- OrbitShelf 2.2.17+); drawn with the panel, a bigger tap area than the icon
    local gear, gear_tap
    do
        local O = package.loaded["orbitshelf_core"]
        if type(O) == "table" and type(O.Settings) == "table" and O.Settings.OPTS and openPanelSettings then
            local gs = Screen:scaleBySize(44)
            local okI, IconWidget = pcall(require, "ui/widget/iconwidget")
            local icon = okI and IconWidget:new{ icon = "appbar.settings", width = gs - Screen:scaleBySize(16),
                height = gs - Screen:scaleBySize(16) } or nil
            if icon then
                local gx = px + pw - pad - gs
                local gy = sh - pad - gs
                gear = { x = gx, y = gy, s = gs, icon = icon }
                local slop = Screen:scaleBySize(14)
                gear_tap = Geom:new{ x = gx - slop, y = gy - slop, w = gs + 2 * slop, h = gs + 2 * slop }
            end
        end
    end
    -- paint just the panel (and its edge line) at its side; the home stays visible beside it
    root.paintTo = function(self, bb, x, y)
        frame:paintTo(bb, x + px, y)
        edge:paintTo(bb, (side == "left") and (x + pw - Size.border.thick) or (x + px), y)
        if gear then
            local gx, gy, gs = x + gear.x, y + gear.y, gear.s
            bb:paintRoundedRect(gx, gy, gs, gs, Blitbuffer.COLOR_WHITE, math.floor(gs / 2))
            bb:paintBorder(gx, gy, gs, gs, Size.border.thick, Blitbuffer.COLOR_BLACK, math.floor(gs / 2))
            local isz = gear.icon:getSize()
            gear.icon:paintTo(bb, gx + math.floor((gs - isz.w) / 2), gy + math.floor((gs - isz.h) / 2))
        end
    end
    -- the gear's tap comes first (before a book row under it)
    if gear_tap then
        local orig_handle = root.handleEvent
        root.handleEvent = function(self, event)
            if event and event.handler == "onGesture" then
                local g = event.args and event.args[1]
                if type(g) == "table" and g.ges == "tap" and g.pos and gear_tap:contains(g.pos) then
                    close()
                    UIManager:nextTick(function() pcall(openPanelSettings) end)
                    return true
                end
            end
            return orig_handle(self, event)
        end
    end
    root.ges_events = {
        TapOutside = { GestureRange:new{ ges = "tap", range = root.dimen } },
        SwipeClose = { GestureRange:new{ ges = "swipe", range = root.dimen } },
    }
    function root:onTapOutside(_, ges)
        if ges and ges.pos and not panel_dimen:contains(ges.pos) then close() end
        return true
    end
    function root:onSwipeClose(_, ges)
        local dir = ges and ges.direction
        if dir ~= "west" and dir ~= "east" then return true end
        -- Swipe cycles between the 2 swipeable views (TBR / New).
        -- History is tap-only via the icon. Never closes on swipe;
        -- only tapping outside the panel closes it.
        local v = tbr_panel_view
        if v == "history" then return true end  -- no swipe in History view
        -- west = next view, east = previous; loops around
        local order = panelViews()
        local at = 1
        for i, ov in ipairs(order) do if ov == v then at = i end end
        local step = (dir == "west") and 1 or -1
        local okbd, BD = pcall(require, "ui/bidi")
        if okbd and type(BD) == "table" and BD.mirroredUILayout and BD.mirroredUILayout() then step = -step end
        local next_view = order[(at - 1 + step) % #order + 1]
        tbr_panel_view = next_view
        openTBRPanel(hs, next_view, true, root)
        return true
    end
    tbr_panel_open = true
    tbr_panel_root = root
    root._sui_panel_dimen = panel_dimen -- 1.0.42: a book tap closes it with this area's refresh
    -- "full" (one flash of just the panel area) on open and close: a plain
    -- "ui" refresh left ghosts of the covers/home behind. "full" also isn't
    -- downgraded by "Avoid mandatory black flashes in UI".
    -- Switching views inside the open panel uses a quick "ui" refresh
    -- (~0.15 s instead of ~0.6 s); any faint ghost from it is cleared by
    -- the full flash when the panel closes.
    if reuse then
        UIManager:setDirty(root, function() return "ui", panel_dimen end)
    else
        UIManager:show(root, switching and "ui" or "full", panel_dimen)
    end
    -- 1.0.15: the list on show was an old saved copy: fetch it fresh now
    -- that the panel is up, then redraw it in place (once; a refresh that
    -- finds nothing new just keeps what's shown)
    local stale = bo_stale
    bo_stale = nil
    if stale and boAfterShow then boAfterShow(hs, stale, tbr_panel_view) end
    -- covers still missing: fetched in the background, then shown in place
    -- (not while the list itself is about to be refreshed: that redraw asks)
    if not stale and BoThumbs.fetch then BoThumbs.fetch(hs, tbr_panel_view) end
end

-- hookHomeEdgeSwipe moved to onHomeShow in this patch

-- Dismiss the TBR side panel on suspend: it should not stay open over the
-- sleep screen. Hooks UIManager.broadcastEvent for the onSuspend event,
-- the same pattern Network Tweaks uses.
do
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and type(UIManager) == "table" and type(UIManager.broadcastEvent) == "function" then
        local orig_broadcast = UIManager.broadcastEvent
        UIManager.broadcastEvent = function(self, event, ...)
            local handler = type(event) == "table" and event.handler
            if handler == "onSuspend" and bo_refresh_task then
                pcall(UIManager.unschedule, UIManager, bo_refresh_task)
                bo_refresh_task = nil
            end
            if handler == "onSuspend" and tbr_panel_open and tbr_panel_root then
                local root = tbr_panel_root
                tbr_panel_open, tbr_panel_root = false, nil
                pcall(UIManager.close, UIManager, root)
            end
            return orig_broadcast(self, event, ...)
        end
    end
end


panelNote = function(text)
    local ok, Notification = pcall(require, "ui/widget/notification")
    if ok and type(Notification) == "table" and type(Notification.notify) == "function" then
        Notification:notify(text)
        return
    end
    local ok2, InfoMessage = pcall(require, "ui/widget/infomessage")
    if ok2 then
        local UIManager = require("ui/uimanager")
        UIManager:show(InfoMessage:new{ text = text, timeout = 4 })
    end
end


-- ---- BookOrbit data ---------------------------------------------------------------
local BO_COLLS_CACHE_KEY = "simpleui_sidepanel_bo_collections"
local BO_BOOKS_CACHE_KEY = "simpleui_sidepanel_bo_books"
local BO_BOOKS_TTL = 6 * 3600       -- offline: keep cache this long (seconds)
local BO_BOOKS_SOFT_TTL = 30 * 60   -- online: refresh (after the panel is up) if older than this

local function boApiClient()
    local s = G_reader_settings and G_reader_settings:readSetting("bookorbit")
    if type(s) ~= "table" or not s.server_url or not s.username or not s.userkey then
        return nil, "not signed in"
    end
    local ok, BookOrbitApi = pcall(require, "bookorbit_api")
    if not ok or type(BookOrbitApi) ~= "table" or type(BookOrbitApi.new) ~= "function" then
        return nil, "BookOrbit not installed"
    end
    return BookOrbitApi.new({
        server_url = s.server_url, username = s.username, userkey = s.userkey, device_id = s.device_id,
    })
end

onDeviceByBookId = function(refresh)
    local ok, SM = pcall(require, "bookorbit_state_manager")
    if not (ok and type(SM) == "table") then return {} end
    -- Drop stale maps so deleted files are not still treated as on-device
    if refresh and type(SM.invalidate) == "function" then
        pcall(SM.invalidate)
    end
    if type(SM.onDeviceMaps) == "function" then
        local okm, maps = pcall(SM.onDeviceMaps)
        if okm and type(maps) == "table" and type(maps.byBookId) == "table" then return maps.byBookId end
    end
    return {}
end

-- Path only if the file still exists on disk (clears deleted-book false positives)
liveBookPath = function(book_id, cached_path)
    local lfs = require("libs/libkoreader-lfs")
    if type(cached_path) == "string" and cached_path ~= ""
            and lfs.attributes(cached_path, "mode") == "file" then
        return cached_path
    end
    if book_id == nil then return nil end
    local on_device = onDeviceByBookId(false)
    local fp = on_device[book_id] or on_device[tostring(book_id)] or on_device[tonumber(book_id)]
    local linked = type(fp) == "string" and fp ~= "" and lfs.attributes(fp, "mode") == "file"
    -- 1.0.32: downloaded from here (even before BookOrbit has linked it).
    -- 1.0.33: an entry goes once BookOrbit knows the file, or the file was
    -- deleted, so the list only holds what's waiting to be linked.
    local mine = G_reader_settings and G_reader_settings:readSetting("simpleui_sidepanel_bo_local")
    local own = type(mine) == "table" and mine[tostring(book_id)] or nil
    if own ~= nil then
        local here = type(own) == "string" and lfs.attributes(own, "mode") == "file"
        if linked or not here then
            mine[tostring(book_id)] = nil
            G_reader_settings:saveSetting("simpleui_sidepanel_bo_local", mine)
        end
        if not linked and here then return own end
    end
    if linked then return fp end
    return nil
end

refreshCachedBooks = function(books)
    if type(books) ~= "table" then return books end
    local out = {}
    for _i, b in ipairs(books) do
        if type(b) == "table" then
            local path = liveBookPath(b.id, b.path)
            out[#out + 1] = {
                id = b.id, title = b.title, authors = b.authors or "", path = path, cv = b.cv,
            }
        end
    end
    return out
end

local function loadBoCache(key)
    local t = G_reader_settings and G_reader_settings:readSetting(key)
    return type(t) == "table" and t or {}
end

local function saveBoCache(key, t)
    if not G_reader_settings then return end
    G_reader_settings:saveSetting(key, t or {})
    if G_reader_settings.flush then pcall(G_reader_settings.flush, G_reader_settings) end
end

local function fetchBoCollections()
    local client, err = boApiClient()
    if not client then return nil, err end
    local body, ferr = client:catalogSection("collections")
    if not body then return nil, ferr or "fetch failed" end
    local items = body.items or body.collections or body.entries or {}
    local out = {}
    for _i, entry in ipairs(items) do
        if type(entry) == "table" and entry.id then
            out[#out + 1] = { id = tonumber(entry.id) or entry.id, title = entry.title or entry.name or tostring(entry.id) }
        end
    end
    table.sort(out, function(a, b) return tostring(a.title):lower() < tostring(b.title):lower() end)
    saveBoCache(BO_COLLS_CACHE_KEY, out)
    return out
end

local function isWifiOn()
    local ok, NM = pcall(require, "ui/network/manager")
    if not (ok and type(NM) == "table") then return false end
    if type(NM.isOnline) == "function" then
        local ok2, online = pcall(NM.isOnline, NM)
        if ok2 and online then return true end
    end
    if type(NM.isWifiOn) == "function" then
        local ok2, on = pcall(NM.isWifiOn, NM)
        if ok2 and on then return true end
    end
    if type(NM.isConnected) == "function" then
        local ok2, on = pcall(NM.isConnected, NM)
        if ok2 and on then return true end
    end
    return false
end

-- Returns { { id, title, authors, path }, ... } — path is set only when the file is on device.
-- With Wi-Fi on: refresh from BookOrbit if cache is older than SOFT_TTL (like catalog Newly Added).
-- Offline: serve cache up to BO_BOOKS_TTL, with live path checks.
local function fetchBoEntries(cache_key, api_params, force, pre_body)
    local cache = loadBoCache(BO_BOOKS_CACHE_KEY)
    local entry = cache[cache_key]
    local age = (type(entry) == "table" and type(entry.at) == "number") and (os.time() - entry.at) or nil
    local wifi = isWifiOn()

    -- Only the saved list (view checks): never the server
    if bo_quick and not force then
        -- 1.0.43: a list saved empty before 1.0.43 (a failed refresh emptied it) counts as
        -- never fetched, so it's offered once more; only one BookOrbit answered empty is hidden
        if type(entry) == "table" and type(entry.books) == "table"
                and (#entry.books > 0 or entry.ok) then
            return refreshCachedBooks(entry.books)
        end
        -- never fetched yet: count it as having books, so its view is offered
        -- (opening it fetches the list)
        return { true }
    end
    -- 1.0.43: a list saved empty by a failed refresh before 1.0.43 is fetched again
    local emptied = type(entry) == "table" and type(entry.books) == "table" and #entry.books == 0 and not entry.ok
    if not force and not emptied and type(entry) == "table" and type(entry.books) == "table" and age then
        local ttl = wifi and BO_BOOKS_SOFT_TTL or BO_BOOKS_TTL
        if age < ttl then
            return refreshCachedBooks(entry.books)
        end
        -- old but there: show it now, refresh once the panel is up
        if wifi then
            bo_stale = { key = cache_key, params = api_params }
            return refreshCachedBooks(entry.books)
        end
    end
    -- migrate old path-only cache (offline)
    if not force and not wifi and type(entry) == "table" and type(entry.paths) == "table"
            and age and age < BO_BOOKS_TTL then
        local books = {}
        for _i, fp in ipairs(entry.paths) do
            books[#books + 1] = { id = nil, title = nil, authors = "", path = liveBookPath(nil, fp) }
        end
        return books
    end
    local client, err = boApiClient()
    if not client then
        if type(entry) == "table" and type(entry.books) == "table" then
            return refreshCachedBooks(entry.books), err
        end
        return {}, err
    end
    if not force and not wifi and type(entry) == "table" and type(entry.books) == "table" then
        return refreshCachedBooks(entry.books)
    end
    local on_device = onDeviceByBookId()
    local books, seen_id, page, page_size = {}, {}, 1, 100
    local failed -- 1.0.43: BookOrbit didn't answer: the saved list stays
    for _i = 1, 1 do -- one request (up to 100 books): the panel shows a handful
        local q = {}
        for k, v in pairs(api_params or {}) do q[k] = v end
        q.page, q.size = page, page_size
        -- 1.0.43: pre_body: BookOrbit's answer, already got in the background (false: none)
        local okB, body, berr
        if pre_body ~= nil then
            okB, body, berr = true, pre_body or nil, "no answer"
        else
            okB, body, berr = pcall(client.catalogBooks, client, q)
        end
        if not okB or type(body) ~= "table" then
            failed = tostring(okB and (berr or "no answer") or body)
            break
        end
        local items = body.items or body.books or body.entries or {}
        if type(items) ~= "table" or #items == 0 then break end
        for _i, book in ipairs(items) do
            if type(book) == "table" and book.id and not seen_id[book.id] then
                seen_id[book.id] = true
                local fp = liveBookPath(book.id,
                    on_device[book.id] or on_device[tostring(book.id)] or on_device[tonumber(book.id)])
                local authors = ""
                if type(book.authors) == "table" then
                    local parts = {}
                    for _j, a in ipairs(book.authors) do
                        if type(a) == "string" then parts[#parts + 1] = a
                        elseif type(a) == "table" and a.name then parts[#parts + 1] = a.name end
                    end
                    authors = table.concat(parts, ", ")
                elseif type(book.author) == "string" then
                    authors = book.author
                end
                books[#books + 1] = {
                    id = book.id,
                    title = book.title or book.name or _("Untitled"),
                    authors = authors,
                    path = type(fp) == "string" and fp or nil,
                    -- BookOrbit names its cached covers <id>_<this>.jpg
                    cv = (function()
                        local t = tostring(book.updatedAt or ""):gsub("%D", "")
                        if #t > 32 then t = t:sub(1, 16) .. t:sub(-16) end
                        return t ~= "" and t or "0"
                    end)(),
                }
            end
        end
        local total = tonumber(body.total) or tonumber(body.totalCount)
        if total and page * page_size >= total then break end
        if #items < page_size then break end
        page = page + 1
    end
    if failed then
        logger.warn(TAG, "BookOrbit list", tostring(cache_key), "not refreshed (kept the saved one):", failed)
        if type(entry) == "table" and type(entry.books) == "table" then return refreshCachedBooks(entry.books), failed end
        return {}, failed
    end
    cache[cache_key] = { books = books, at = os.time(), ok = true }
    saveBoCache(BO_BOOKS_CACHE_KEY, cache)
    return books
end

boAfterShow = function(hs, stale, view)
    local UIManager = require("ui/uimanager")
    -- One refresh per panel open: views swiped to after it keep their saved list.
    if bo_refreshed_open then return end
    if bo_refresh_task then UIManager:unschedule(bo_refresh_task) end
    bo_refresh_task = function()
        bo_refresh_task = nil
        if not tbr_panel_open or tbr_panel_view ~= view or not tbr_panel_root then return end
        bo_refreshed_open = true
        local function redraw()
            if tbr_panel_open and tbr_panel_view == view and tbr_panel_root then
                bo_stale = nil
                openTBRPanel(hs, view, true, tbr_panel_root)
                bo_stale = nil -- just refreshed: don't go round again
            end
        end
        -- 1.0.43 (speed): with OrbitShelf, BookOrbit is asked by its background worker, so
        -- the panel isn't held while it answers (about half a second each open in the log)
        local O = package.loaded["orbitshelf_core"]
        local client = type(O) == "table" and type(O.runWorker) == "function" and boApiClient() or nil
        if client then
            local q = {}
            for k, v in pairs(stale.params or {}) do q[k] = v end
            q.page, q.size = 1, 100
            local okW = pcall(O.runWorker, client, function() return client:catalogBooks(q) end, function(res)
                -- saved even if the panel closed meanwhile; drawn again only if it's up
                local ok = pcall(fetchBoEntries, stale.key, stale.params, true, type(res) == "table" and res or false)
                if ok then redraw() end
            end, 30)
            if okW then return end
        end
        local ok = pcall(fetchBoEntries, stale.key, stale.params, true)
        if ok then redraw() end
    end
    UIManager:scheduleIn(0.4, bo_refresh_task)
end

-- ── 1.0.30: covers for BookOrbit books not on this device ─────────────────
-- BookOrbit keeps the covers it has shown in koreader/cache/bookorbit/ as
-- <book id>_<cover version>.jpg. The panel uses those; a cover that isn't
-- there yet is fetched the way BookOrbit does (in the background, a few at a
-- time, only with Wi-Fi on) into the same folder, so BookOrbit gets it too.
do
    local index, index_at   -- book id -> newest cached file, rebuilt per panel open
    local wanted, tried, busy = {}, {}, false
    local function dir()
        return require("datastorage"):getDataDir() .. "/cache/bookorbit"
    end
    local function buildIndex()
        local lfs = require("libs/libkoreader-lfs")
        index = {}
        local d = dir()
        if lfs.attributes(d, "mode") ~= "directory" then return end
        for f in lfs.dir(d) do
            local id, tok = f:match("^(%d+)_(%d+)%.jpg$")
            if id and (not index[id] or tok > index[id].tok) then index[id] = { tok = tok, path = d .. "/" .. f } end
        end
    end
    function BoThumbs.reset() index = nil end
    function BoThumbs.path(item)
        if type(item) ~= "table" or item.id == nil then return nil end
        if not index or os.time() - (index_at or 0) > 600 then buildIndex(); index_at = os.time() end
        local hit = index[tostring(item.id)]
        -- 1.0.33: gone since (Clean Up Cache, BookOrbit's own pruning):
        -- forgotten, so it's fetched again
        if hit and require("libs/libkoreader-lfs").attributes(hit.path, "mode") ~= "file" then
            index[tostring(item.id)] = nil
            tried[tonumber(item.id)] = nil
            return nil
        end
        return hit and hit.path or nil
    end
    -- forget what's known about the cover files (after a clean up)
    function BoThumbs.forget()
        index, tried = nil, {}
    end
    function BoThumbs.want(item)
        local id = tonumber(item and item.id)
        if id and not tried[id] then wanted[id] = item.cv or "0" end
    end
    -- covers for any list of { id, cv } (Reading Log's picks too); on_done(n)
    -- once fetched. Same folder and names as BookOrbit's own.
    function BoThumbs.fetchItems(items, on_done)
        for _i, it in ipairs(items or {}) do BoThumbs.want(it) end
        BoThumbs.fetch(nil, nil, on_done)
    end

    -- ── a book's BookOrbit page data (description, series, files), kept in
    -- memory for this session; fetched in the background
    local details, detail_busy = {}, {}
    function BoThumbs.detailOf(id) return details[tonumber(id) or id] end
    function BoThumbs.fetchDetail(id, on_done)
        id = tonumber(id)
        if not id or details[id] or detail_busy[id] or not isWifiOn() then return false end
        local client = boApiClient()
        if not client then return false end
        detail_busy[id] = true
        -- 1.0.43: with OrbitShelf, its background worker: the screen isn't held while
        -- BookOrbit answers (Trapper's wait held it about half a second)
        local O = package.loaded["orbitshelf_core"]
        if type(O) == "table" and type(O.runWorker) == "function" then
            local okW = pcall(O.runWorker, client, function() return client:catalogBook(id) end, function(res)
                detail_busy[id] = nil
                local body = type(res) == "table" and (type(res.body) == "table" and res.body or res) or nil
                if type(body) == "table" then
                    details[id] = body
                    if on_done then on_done(body) end
                end
            end, 30)
            if okW then return true end
        end
        require("ui/trapper"):wrap(function()
            local ok_run, completed, result = pcall(client.runInSubprocess, client, function()
                return client:catalogBook(id)
            end)
            detail_busy[id] = nil
            local body = ok_run and completed and type(result) == "table" and result.body
            if type(body) == "table" then
                details[id] = body
                if on_done then on_done(body) end
            end
        end)
        return true
    end

    -- the file a download takes: the main supported one
    local function pickFile(detail)
        local okU, CU = pcall(require, "bookorbit_catalog_util")
        local function ok(f) return type(f) == "table" and f.id and (not okU or CU.isSupportedFormat(f.format)) end
        for _i, f in ipairs(type(detail) == "table" and detail.files or {}) do
            if ok(f) and f.role == "primary" then return f end
        end
        for _i, f in ipairs(type(detail) == "table" and detail.files or {}) do
            if ok(f) then return f end
        end
        return nil
    end
    BoThumbs.pickFile = pickFile

    -- "EPUB · 1.2 MB"
    function BoThumbs.fileLabel(file)
        if type(file) ~= "table" then return nil end
        local bits = { tostring(file.format or ""):upper() }
        local n = tonumber(file.sizeBytes)
        if n and n > 0 then
            bits[#bits + 1] = n >= 1048576 and string.format("%.1f MB", n / 1048576) or string.format("%d KB", math.ceil(n / 1024))
        end
        return table.concat(bits, " · ")
    end

    -- Downloads a book straight from BookOrbit the way its own book page
    -- does: KOReader's download folder, BookOrbit's folder layout, checked
    -- against the server's hash, then linked so BookOrbit syncs it.
    -- entry = { id, title }. on_done(path) once it's on the device.
    function BoThumbs.download(entry, on_done)
        local id = tonumber(entry and entry.id)
        if not id then return end
        local client = boApiClient()
        if not client then panelNote(_("Sign in to BookOrbit first.")) return end
        local UIManager = require("ui/uimanager")
        local function fail(msg)
            logger.warn("simpleui-sidepanel " .. VERSION .. ": download failed:", tostring(id), msg)
            UIManager:show(require("ui/widget/infomessage"):new{ text = msg })
        end
        local function run()
            require("ui/trapper"):wrap(function()
                local okT, Toast = pcall(require, "bookorbit_toast")
                local pill = okT and Toast.loading and Toast.loading(T(_("Downloading %1…"), tostring(entry.title or _("book")))) or nil
                local function done() if pill and pill.close then pcall(pill.close, pill) end end
                local detail = details[id]
                if type(detail) ~= "table" then
                    local ok_run, completed, result = pcall(client.runInSubprocess, client, function() return client:catalogBook(id) end)
                    detail = ok_run and completed and type(result) == "table" and result.body or nil
                    if type(detail) == "table" then details[id] = detail end
                end
                local file = pickFile(detail)
                if not file then done(); return fail(_("BookOrbit has no file of this book this device can open.")) end
                local okR, Root = pcall(require, "bookorbit_download_root")
                local root = okR and Root.get() or (G_reader_settings and G_reader_settings:readSetting("home_dir"))
                if type(root) ~= "string" or root == "" then done(); return fail(_("Set a download folder in BookOrbit first.")) end
                local util = require("util")
                -- the server's folder layout under the download folder, like BookOrbit
                local rel
                local dp = tostring(file.devicePath or ""):gsub("\\", "/"):gsub("^/+", "")
                if dp ~= "" then
                    local segs, bad = {}, false
                    for seg in dp:gmatch("[^/]+") do
                        if seg == ".." then bad = true break end
                        if seg ~= "." then segs[#segs + 1] = util.getSafeFilename(seg, root) end
                    end
                    if not bad and #segs > 0 then rel = table.concat(segs, "/") end
                end
                if not rel then
                    local okC, CU = pcall(require, "bookorbit_catalog_util")
                    local base = okC and CU.safeFilenameBase(detail) or tostring(detail.title or ("book-" .. id))
                    rel = util.getSafeFilename(base .. "." .. tostring(file.format or "epub"):lower(), root)
                end
                local path = (root ~= "/" and root or "") .. "/" .. rel
                local parent = path:match("^(.*)/[^/]+$")
                if parent then util.makePath(parent) end
                local lfs = require("libs/libkoreader-lfs")
                if lfs.attributes(path, "mode") ~= "file" then
                    local okX, Transfer = pcall(require, "bookorbit_download_transfer")
                    if not okX then done(); return fail(_("This BookOrbit version can't download from here.")) end
                    pcall(Transfer.sweepStale, root)
                    local ok_t, ok, err = pcall(Transfer.run, {
                        root = root, destination = path, generation = os.time(),
                        expected_bytes = file.sizeBytes, expected_hash = file.fileHash, hash = "partial_md5",
                        perform = function(o)
                            o.variant = file.selection and (file.requestedVariant or file.downloadVariant) or nil
                            o.selection = file.selection
                            return client:downloadCatalogFile(file.id, path, o)
                        end,
                    })
                    if not (ok_t and ok) then
                        done()
                        if err ~= "cancelled" then fail(T(_("Couldn't download it:\n%1"), tostring(ok_t and err or ok))) end
                        return
                    end
                end
                -- this panel (and Reading Log) know it's here straight away
                if G_reader_settings then
                    local mine = G_reader_settings:readSetting("simpleui_sidepanel_bo_local")
                    if type(mine) ~= "table" then mine = {} end
                    mine[tostring(id)] = path
                    G_reader_settings:saveSetting("simpleui_sidepanel_bo_local", mine)
                end
                -- linked to its BookOrbit book, so it syncs (like BookOrbit's own download)
                pcall(function()
                    local digest = util.partialMD5(path)
                    if not digest then return end
                    local body = client:matchCheck({ digest }, { [digest] = { source = "file", book_file_id = file.id } })
                    local SM = require("bookorbit_state_manager")
                    if type(body) ~= "table" then return end
                    if SM.applyLibraryVersion then SM.applyLibraryVersion(body.libraryVersion) end
                    for _i, m in ipairs(body.matches or {}) do
                        if m.hash == digest then
                            SM.linkFile(digest, m.bookFileId, m.bookId, path)
                            return
                        end
                    end
                end)
                done()
                if on_done then pcall(on_done, path) end
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text = T(_("Downloaded %1.\n\nOpen it now?"), tostring(entry.title or "")),
                    ok_text = _("Open"),
                    cancel_text = _("Later"),
                    ok_callback = function() require("apps/reader/readerui"):showReader(path) end,
                })
            end)
        end
        -- 1.0.41 (TK's log, Dec 3): with Wi-Fi off, KOReader runs the download as soon as
        -- there's an address, often while the router is still handing one out, so it failed.
        -- When Wi-Fi had to come on: wait until the network answers (once a second, at most
        -- 20 s), then download. OrbitShelf's own wait when OrbitShelf is there.
        local O = package.loaded["orbitshelf_core"]
        if type(O) == "table" and type(O.runWhenOnline) == "function" then return O.runWhenOnline(run) end
        local okN, NetworkMgr = pcall(require, "ui/network/manager")
        if not (okN and NetworkMgr.runWhenConnected) then return run() end
        local okC, connected = pcall(NetworkMgr.isConnected, NetworkMgr)
        if okC and connected then return run() end
        NetworkMgr:runWhenConnected(function()
            local tries = 0
            local function check()
                tries = tries + 1
                local okO, online = pcall(NetworkMgr.isOnline, NetworkMgr)
                if (okO and online) or tries >= 20 then run() else UIManager:scheduleIn(1, check) end
            end
            UIManager:scheduleIn(1, check)
        end)
    end

    function BoThumbs.fetch(hs, view, on_done)
        if busy or next(wanted) == nil or not isWifiOn() then return end
        local client = boApiClient()
        if not client then wanted = {} return end
        local jobs, d = {}, dir()
        for id, cv in pairs(wanted) do
            if #jobs < 8 then
                tried[id] = true
                jobs[#jobs + 1] = { id = id, path = string.format("%s/%d_%s.jpg", d, id, cv) }
            end
        end
        for _i, j in ipairs(jobs) do wanted[j.id] = nil end -- the rest wait for the next call
        if #jobs == 0 then return end
        busy = true
        require("util").makePath(d)
        local Trapper = require("ui/trapper")
        Trapper:wrap(function()
            local got = 0
            local ok_run, completed, result = pcall(client.runInSubprocess, client, function()
                local n = 0
                for _i, j in ipairs(jobs) do
                    local ok = client:downloadCatalogThumbnail(j.id, j.path,
                        { temp_path = j.path .. ".part", max_bytes = 4 * 1024 * 1024, background = false })
                    if ok then n = n + 1 end
                end
                return n
            end)
            busy = false
            if ok_run and completed and type(result) == "table" then got = tonumber(result.body) or 0 end
            -- more waiting (over 8): the next batch, right after this one
            if next(wanted) ~= nil then
                require("ui/uimanager"):nextTick(function() BoThumbs.fetch(hs, view, on_done) end)
            end
            if got > 0 then
                index = nil
                if view and tbr_panel_open and tbr_panel_view == view and tbr_panel_root then
                    openTBRPanel(hs, view, true, tbr_panel_root)
                end
                if on_done then pcall(on_done, got) end
            end
        end)
    end
end

boCollList = function(id, force)
    return fetchBoEntries("coll:" .. tostring(id), { collectionId = tonumber(id) or id }, force == true) or {}
end
boNewList = function(force)
    return fetchBoEntries("new", { sort = "recently_added" }, force == true) or {}
end
boHistoryList = function(force)
    return fetchBoEntries("history", { sort = "recently_read" }, force == true) or {}
end

isBoPicked = function(id)
    id = tonumber(id) or id
    for _i, e in ipairs(cfg.bo_colls or {}) do
        if type(e) == "table" and (tonumber(e.id) or e.id) == id then return true end
    end
    return false
end
boLabel = function(id)
    id = tonumber(id) or id
    for _i, e in ipairs(cfg.bo_colls or {}) do
        if type(e) == "table" and (tonumber(e.id) or e.id) == id then return e.title or tostring(id) end
    end
    for _i, e in ipairs(loadBoCache(BO_COLLS_CACHE_KEY)) do
        if type(e) == "table" and (tonumber(e.id) or e.id) == id then return e.title or tostring(id) end
    end
    return tostring(id)
end
-- 1.0.18: the saved BookOrbit lists, for Reading Log Tweaks. Never the
-- server: collections = what was last fetched for this panel's settings,
-- books(id) = that collection's last saved list ({ id, title, authors, path },
-- path only for books on this device; {} when it was never opened here).
package.loaded["simpleui_sidepanel_bo"] = {
    collections = function()
        local out = {}
        for _i, e in ipairs(loadBoCache(BO_COLLS_CACHE_KEY)) do
            if type(e) == "table" and e.id then out[#out + 1] = { id = e.id, title = e.title or tostring(e.id) } end
        end
        for _i, e in ipairs(cfg.bo_colls or {}) do   -- picked ones, even before a fetch
            if type(e) == "table" and e.id then
                local seen = false
                for _j, o in ipairs(out) do if tostring(o.id) == tostring(e.id) then seen = true break end end
                if not seen then out[#out + 1] = { id = e.id, title = e.title or tostring(e.id) } end
            end
        end
        return out
    end,
    books = function(id)
        local out = {}
        for _i, b in ipairs(boQuick(boCollList, id)) do
            if type(b) == "table" then out[#out + 1] = b end
        end
        return out
    end,
}

boPlugin = function()
    local FM = package.loaded["apps/filemanager/filemanager"]
    local fm = type(FM) == "table" and FM.instance
    local plugin = type(fm) == "table" and (fm.bookorbit or fm.BookOrbit)
    if type(plugin) ~= "table" then
        local RUI = package.loaded["apps/reader/readerui"]
        local reader = type(RUI) == "table" and RUI.instance
        plugin = type(reader) == "table" and (reader.bookorbit or reader.BookOrbit)
    end
    return type(plugin) == "table" and plugin or nil
end

openBoInCatalog = function(coll_id, title, params)
    local plugin = boPlugin()
    if not plugin then return false end
    if type(plugin.browseCatalog) == "function" and not plugin.catalog_browser then
        pcall(plugin.browseCatalog, plugin, false)
    elseif type(plugin.openBookOrbit) == "function" and not plugin.catalog_browser then
        pcall(plugin.openBookOrbit, plugin)
    end
    local catalog = plugin.catalog_browser
    if type(catalog) == "table" and type(catalog.loadBooks) == "function" then
        local q = params or (coll_id and { collectionId = tonumber(coll_id) or coll_id } or { sort = "recently_added" })
        return pcall(catalog.loadBooks, catalog, q, title or _("Books"), true)
    end
    return false
end

-- Open BookOrbit on a single book's detail page (download / formats live there)
openBoBookDetail = function(book_id, title)
    local plugin = boPlugin()
    if not plugin then
        logger.warn(TAG, "openBoBookDetail: no BookOrbit plugin instance")
        return false
    end
    -- Prefer opening the catalog UI first so detail has a parent stack
    if not plugin.catalog_browser then
        if type(plugin.openBookOrbit) == "function" then
            pcall(plugin.openBookOrbit, plugin)
        end
        if not plugin.catalog_browser and type(plugin.browseCatalog) == "function" then
            pcall(plugin.browseCatalog, plugin, false)
        end
        if not plugin.catalog_browser and type(plugin.openCatalogBrowser) == "function" then
            pcall(plugin.openCatalogBrowser, plugin)
        end
    end
    local catalog = plugin.catalog_browser
    if type(catalog) ~= "table" then
        logger.warn(TAG, "openBoBookDetail: still no catalog_browser after open")
        return false
    end
    if type(catalog.loadBookDetail) == "function" then
        local ok, err = pcall(catalog.loadBookDetail, catalog, book_id)
        if not ok then logger.warn(TAG, "openBoBookDetail: loadBookDetail failed:", err) end
        return ok
    end
    if type(catalog.loadBooks) == "function" and title then
        local ok, err = pcall(catalog.loadBooks, catalog, { q = title, sort = "recently_added" }, title, true)
        if not ok then logger.warn(TAG, "openBoBookDetail: loadBooks failed:", err) end
        return ok
    end
    logger.warn(TAG, "openBoBookDetail: no usable catalog method")
    return false
end

-- ---- Hook home edge swipe -----------------------------------------------------------
local function tryOpenFromGes(self, ges)
    local side = cfg.tbr_panel
    if side == "off" or type(ges) ~= "table" or not ges.pos then return false end
    local sw = Screen:getWidth()
    local dir = ges.direction
    local edge = math.floor(sw * edgeRatio())
    if (side == "left" and dir == "east" and ges.pos.x <= edge)
            or (side ~= "left" and dir == "west" and ges.pos.x >= sw - edge) then
        local ok, err = pcall(openTBRPanel, self)
        if not ok then
            tbr_panel_open = false
            logger.warn(TAG, "panel:", err)
        end
        return true
    end
    return false
end

local function onHomeShow(hs)
    if type(hs) ~= "table" or rawget(hs, "_sui_sidepanel_hooked") then return end
    -- SimpleUI home uses onScreenSwipe; fall back to onSwipe if needed
    local method = nil
    if type(hs.onScreenSwipe) == "function" then method = "onScreenSwipe"
    elseif type(hs.onSwipe) == "function" then method = "onSwipe"
    end
    if not method then
        logger.warn(TAG, "home has no swipe handler to hook")
        return
    end
    rawset(hs, "_sui_sidepanel_hooked", true)
    local orig = hs[method]
    hs[method] = function(self, args, ges, ...)
        if tryOpenFromGes(self, ges) then return true end
        -- some handlers put ges as the first arg
        if type(args) == "table" and args.pos and tryOpenFromGes(self, args) then return true end
        return orig(self, args, ges, ...)
    end
end

-- 1.0.34: the "SimpleUI Side Panel" gesture action, anywhere but in a book: on
-- SimpleUI home, the stock library / Project: Title, Bookshelf. KOReader sends a
-- gesture action's event only to the window on top, and one that covers the screen
-- (Bookshelf) would keep it, so the event is taken here before it's sent. The panel
-- slides in over whatever is showing (it needs home only to refresh home's lists).
local function openFromGesture()
    -- 1.0.36: Panel: Off turns the edge swipe off, not the gesture (it then opens on the right)
    local RUI = package.loaded["apps/reader/readerui"]
    if type(RUI) == "table" and RUI.instance then return end -- not while reading
    local okU, UIManager = pcall(require, "ui/uimanager")
    local home
    if okU then
        local stack = UIManager._window_stack or {}
        local top = stack[#stack] and stack[#stack].widget
        if type(top) == "table" and top.name == "homescreen" and not top._parked then home = top end
    end
    local ok, err = pcall(openTBRPanel, home)
    if not ok then
        tbr_panel_open = false
        logger.warn(TAG, "panel (gesture):", err)
    end
end

do
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and type(UIManager) == "table" and type(UIManager.sendEvent) == "function"
            and not UIManager._sui_sidepanel_event_hooked then
        UIManager._sui_sidepanel_event_hooked = true
        local orig_send = UIManager.sendEvent
        UIManager.sendEvent = function(self, event, ...)
            if type(event) == "table" and event.handler == "onSimpleUISidePanelOpen" then
                openFromGesture()
                return true
            end
            return orig_send(self, event, ...)
        end
        -- in case a KOReader version broadcasts gesture actions instead
        if type(UIManager.broadcastEvent) == "function" then
            local orig_bcast = UIManager.broadcastEvent
            UIManager.broadcastEvent = function(self, event, ...)
                if type(event) == "table" and event.handler == "onSimpleUISidePanelOpen" then
                    openFromGesture()
                    return true
                end
                return orig_bcast(self, event, ...)
            end
        end
    end
end

-- Hook UIManager.show for future home opens; also attach if home is already up
do
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and type(UIManager) == "table" and type(UIManager.show) == "function" then
        local orig_show = UIManager.show
        UIManager.show = function(self, w, ...)
            if type(w) == "table" and w.name == "homescreen" then
                pcall(onHomeShow, w)
            end
            return orig_show(self, w, ...)
        end
    end
    -- Home may already be on the stack when patches load after a restart-in-place
    local HS = package.loaded["screens/sui_homescreen"]
    if type(HS) == "table" and type(HS._instance) == "table" then
        pcall(onHomeShow, HS._instance)
    end
end

-- 1.0.34: a gesture action, "SimpleUI Side Panel", in KOReader's Gestures (the file
-- browser side: SimpleUI home, the library, Project: Title, Bookshelf; not in a book).
-- It works with any Swipe Zone, and with Panel: Off (no edge swipe).
do
    local okD, Dispatcher = pcall(require, "dispatcher")
    if okD and type(Dispatcher) == "table" and type(Dispatcher.registerAction) == "function" then
        local okR, err = pcall(Dispatcher.registerAction, Dispatcher, "simpleui_sidepanel_open", {
            category = "none", event = "SimpleUISidePanelOpen",
            title = _("SimpleUI Side Panel"), filemanager = true,
        })
        if not okR then logger.warn(TAG, "gesture action:", err) end
    end
end

local function buildMenu()
    local function edgeItem(label, value)
        return {
            text = label, radio = true,
            checked_func = function() return cfg.tbr_panel == value end,
            callback = function() cfg.tbr_panel = value; saveConfig() end,
        }
    end

    local function opensToLabel()
        local names = {
            tbr = _("To Be Read"), new = _("Newly Added"), history = _("History"), last = _("Last View"),
        }
        local v = cfg.tbr_panel_view
        return names[v]
            or (type(v) == "string" and v:sub(1, 5) == "coll:" and collLabel(v:sub(6)))
            or (v == "bo:new" and _("BookOrbit Newly Added"))
            or (type(v) == "string" and v:sub(1, 3) == "bo:" and boLabel(v:sub(4)))
            or tostring(v)
    end

    -- 1.0.43 (TK, m49): the settings in groups, A to Z with Help last, switches first:
    -- BookOrbit, On This Device, Panel, Help. With OrbitShelf installed they open in its
    -- settings window (its look, stays open until ✕); without it, KOReader's menu, same groups.
    local function boCount(id)
        local n = 0
        for _i, b in ipairs(boQuick(boCollList, id)) do
            if type(b) == "table" and type(b.path) == "string" and b.path ~= "" then n = n + 1 end
        end
        return n
    end
    local function refreshListsNow()
        local InfoMessage = require("ui/widget/infomessage")
        local UIManager = require("ui/uimanager")
        if not isWifiOn() then
            UIManager:show(InfoMessage:new{ text = _("Turn Wi-Fi on first."), timeout = 2 })
            return
        end
        local busy = InfoMessage:new{ text = _("Getting your BookOrbit lists…") }
        UIManager:show(busy)
        UIManager:forceRePaint()
        local done, failed = 0, 0
        local function one(key, params)
            local res = { pcall(fetchBoEntries, key, params, true) }
            if res[1] and res[3] == nil then done = done + 1 else failed = failed + 1 end
        end
        if cfg.bo_show_new then one("new", { sort = "recently_added" }) end
        for _i, e in ipairs(cfg.bo_colls or {}) do
            if type(e) == "table" and e.id then one("coll:" .. tostring(e.id), { collectionId = tonumber(e.id) or e.id }) end
        end
        if cfg.history_source == "bookorbit" then one("history", { sort = "recently_read" }) end
        UIManager:close(busy)
        local msg
        if done + failed == 0 then
            msg = _("No BookOrbit lists are ticked.")
        elseif failed == 0 then
            msg = string.format(_("%d BookOrbit lists refreshed."), done)
        else
            msg = string.format(_("%d refreshed, %d couldn't be reached (their saved lists are kept)."), done, failed)
        end
        UIManager:show(InfoMessage:new{ text = msg, timeout = 3 })
    end
    local function refreshNames(touchmenu_instance)
        local InfoMessage = require("ui/widget/infomessage")
        local UIManager = require("ui/uimanager")
        local list2, err = fetchBoCollections()
        if not list2 then
            UIManager:show(InfoMessage:new{
                text = _("Could not load BookOrbit collections.")
                    .. (err and ("\n" .. tostring(err)) or ""),
                timeout = 3,
            })
            return
        end
        local ids = {}
        for _i, e in ipairs(list2) do ids[tostring(e.id)] = e end
        local kept = {}
        for _i, e in ipairs(cfg.bo_colls or {}) do
            local hit = ids[tostring(e and e.id)]
            if hit then kept[#kept + 1] = { id = hit.id, title = hit.title } end
        end
        cfg.bo_colls = kept
        clampOpensToSetting()
        saveConfig()
        UIManager:show(InfoMessage:new{
            text = string.format(_("Loaded %d BookOrbit collections."), #list2),
            timeout = 2,
        })
        if touchmenu_instance and touchmenu_instance.updateItems then
            touchmenu_instance:updateItems()
        end
    end

    local function bookOrbitGroup()
        local rows = {
            { text = _("Newly Added"),
              help_text = _("BookOrbit's Newly Added as a panel view."),
              checked_func = function() return cfg.bo_show_new == true end,
              keep_menu_open = true,
              callback = function()
                  cfg.bo_show_new = not cfg.bo_show_new
                  if cfg.bo_show_new then pcall(boNewList) end
                  clampOpensToSetting()
                  saveConfig()
              end },
        }
        local list = loadBoCache(BO_COLLS_CACHE_KEY)
        if #list == 0 then
            rows[#rows + 1] = { text = _("No collections saved yet: Refresh Collection Names"), enabled = false }
        else
            for _i, entry in ipairs(list) do
                local id, title = entry.id, entry.title or tostring(entry.id)
                rows[#rows + 1] = {
                    text_func = function()
                        if not isBoPicked(id) then return title end
                        local n = boCount(id)
                        return n > 0 and (title .. " · " .. (n == 1 and _("1 book") or string.format(_("%d books"), n))) or title
                    end,
                    help_text = _("A BookOrbit collection as a panel view (its books on this Kobo)."),
                    checked_func = function() return isBoPicked(id) end,
                    keep_menu_open = true,
                    callback = function()
                        local cur, out, found = cfg.bo_colls or {}, {}, false
                        for _j, e in ipairs(cur) do
                            if type(e) == "table" and (tonumber(e.id) or e.id) == (tonumber(id) or id) then
                                found = true
                            else
                                out[#out + 1] = e
                            end
                        end
                        if not found then
                            out[#out + 1] = { id = id, title = title }
                            pcall(fetchBoEntries, "coll:" .. tostring(id), { collectionId = id }, true)
                        end
                        cfg.bo_colls = out
                        clampOpensToSetting()
                        saveConfig()
                    end,
                }
            end
        end
        rows[#rows].separator = true
        rows[#rows + 1] = {
            text_func = function()
                return string.format(_("History From: %s"), cfg.history_source == "bookorbit" and _("BookOrbit") or _("Device"))
            end,
            help_text = _("History icon in the panel: Device = KOReader reading history on this device; BookOrbit = recently read from your BookOrbit library."),
            sub_item_table = {
                { text = _("Device"), radio = true,
                  checked_func = function() return cfg.history_source ~= "bookorbit" end,
                  callback = function() cfg.history_source = "device" saveConfig() end },
                { text = _("BookOrbit"), radio = true,
                  checked_func = function() return cfg.history_source == "bookorbit" end,
                  callback = function()
                      cfg.history_source = "bookorbit"
                      if type(boHistoryList) == "function" then pcall(boHistoryList) end
                      saveConfig()
                  end },
            },
        }
        rows[#rows + 1] = {
            text = _("Refresh Lists Now"),
            help_text = _("Gets Newly Added and every ticked collection from BookOrbit again (Wi-Fi on). A list BookOrbit doesn't answer for keeps what was saved."),
            keep_menu_open = true,
            callback = function() refreshListsNow() end,
        }
        rows[#rows + 1] = {
            text = _("Refresh Collection Names"),
            help_text = _("Gets the names of your BookOrbit collections again, after adding or renaming one on the server."),
            keep_menu_open = true,
            callback = function(tmi) refreshNames(tmi) end,
        }
        return rows
    end

    local function deviceGroup()
        local rows = {
            { text = _("To Be Read"),
              checked_func = function() return cfg.tbr_panel_show_tbr ~= false end,
              keep_menu_open = true,
              callback = function()
                  cfg.tbr_panel_show_tbr = not (cfg.tbr_panel_show_tbr ~= false)
                  clampOpensToSetting()
                  saveConfig()
              end },
            { text = _("Newly Added"),
              help_text = _("The newest books on this Kobo."),
              checked_func = function() return cfg.tbr_panel_show_new ~= false end,
              keep_menu_open = true,
              callback = function()
                  cfg.tbr_panel_show_new = not (cfg.tbr_panel_show_new ~= false)
                  clampOpensToSetting()
                  saveConfig()
              end,
              separator = true },
        }
        local names = allCollectionNames()
        if #names == 0 then
            rows[#rows + 1] = { text = _("No other collections yet"), enabled = false }
        else
            for _i, name in ipairs(names) do
                rows[#rows + 1] = {
                    text = collLabel(name),
                    help_text = _("A KOReader collection as a panel view (shown once it has books)."),
                    checked_func = function() return isCollPicked(name) end,
                    keep_menu_open = true,
                    callback = function()
                        local list, out, found = cfg.tbr_panel_colls or {}, {}, false
                        for _j, n in ipairs(list) do
                            if n == name then found = true else out[#out + 1] = n end
                        end
                        if not found then out[#out + 1] = name end
                        cfg.tbr_panel_colls = out
                        clampOpensToSetting()
                        saveConfig()
                    end,
                }
            end
        end
        return rows
    end

    local function panelGroup()
        local EDGE = { right = _("Right Edge"), left = _("Left Edge") }
        return {
            { text_func = function()
                  if cfg.tbr_panel == "off" then return _("Edge Swipe") end
                  return string.format(_("Edge Swipe: %s"), EDGE[cfg.tbr_panel] or EDGE.right)
              end,
              help_text = _("Swipe in from the home screen edge to open the panel. Off turns the edge swipe off; the \"SimpleUI Side Panel\" gesture action (KOReader's Gestures) still opens it, on home, the library, Project: Title and Bookshelf, not in a book."),
              checked_func = function() return cfg.tbr_panel ~= "off" end,
              -- the switch: off, or back to the edge it was on
              callback = function()
                  if cfg.tbr_panel == "off" then
                      cfg.tbr_panel = cfg.tbr_panel_edge == "left" and "left" or "right"
                  else
                      cfg.tbr_panel_edge = cfg.tbr_panel
                      cfg.tbr_panel = "off"
                  end
                  saveConfig()
              end,
              sub_item_table = {
                  edgeItem(_("Right Edge"), "right"),
                  edgeItem(_("Left Edge"), "left"),
                  edgeItem(_("Off"), "off"),
              } },
            { text_func = function()
                  local names = { wide = _("Wide"), narrow = _("Narrow"), edge = _("Edge Only") }
                  return string.format(_("Swipe Zone: %s"), names[cfg.tbr_edge] or names.narrow)
              end,
              help_text = _("How close to the screen edge a swipe must start to open the panel (on SimpleUI home)."),
              sub_item_table_func = function()
                  local rows = {}
                  for _i, opt in ipairs({ {"wide", _("Wide")}, {"narrow", _("Narrow")}, {"edge", _("Edge Only")} }) do
                      rows[#rows + 1] = {
                          text = opt[2], radio = true,
                          checked_func = function() return cfg.tbr_edge == opt[1] end,
                          callback = function() cfg.tbr_edge = opt[1]; saveConfig() end,
                      }
                  end
                  return rows
              end },
            { text_func = function()
                  return string.format(_("Opens To: %s"), opensToLabel())
              end,
              help_text = _("Which list the panel shows when you open it. Last View reopens wherever you left off."),
              sub_item_table_func = function()
                  local function opt(label, value)
                      return {
                          text = label, radio = true,
                          checked_func = function() return cfg.tbr_panel_view == value end,
                          callback = function() cfg.tbr_panel_view = value; saveConfig() end,
                      }
                  end
                  local rows = {}
                  if cfg.tbr_panel_show_tbr ~= false then rows[#rows + 1] = opt(_("To Be Read"), "tbr") end
                  for _i, name in ipairs(cfg.tbr_panel_colls or {}) do
                      rows[#rows + 1] = opt(collLabel(name), "coll:" .. name)
                  end
                  if bookOrbitInstalled() then
                      for _i, e in ipairs(cfg.bo_colls or {}) do
                          if type(e) == "table" and e.id then
                              rows[#rows + 1] = opt(e.title or tostring(e.id), "bo:" .. tostring(e.id))
                          end
                      end
                      if cfg.bo_show_new then rows[#rows + 1] = opt(_("BookOrbit Newly Added"), "bo:new") end
                  end
                  if cfg.tbr_panel_show_new ~= false then rows[#rows + 1] = opt(_("Newly Added (device)"), "new") end
                  rows[#rows + 1] = opt(_("History"), "history")
                  rows[#rows + 1] = opt(_("Last View"), "last")
                  return rows
              end },
        }
    end

    local function helpGroup()
        local InfoMessage = require("ui/widget/infomessage")
        local UIManager = require("ui/uimanager")
        local function page(t, body)
            return { text = t, keep_menu_open = true,
                callback = function() UIManager:show(InfoMessage:new{ text = body }) end }
        end
        return {
            page(_("Using The Panel"), _("Swipe in from the edge of SimpleUI's home screen (Panel › Edge Swipe) to open it. Swipe left or right inside it for the next list. Tap a book for its popup, hold it for OrbitShelf's Book Page when OrbitShelf is installed.")),
            page(_("BookOrbit Lists"), _("Newly Added and the collections you tick under BookOrbit show as views. A view is refreshed from BookOrbit when you open it with Wi-Fi on (or with Refresh Lists Now). If BookOrbit doesn't answer, the saved list is kept. A collection with no books on this Kobo isn't shown.")),
            { text = string.format(_("SimpleUI Side Panel %s"), VERSION), enabled = false },
        }
    end

    local function groups()
        local out = {}
        if bookOrbitInstalled() then
            out[#out + 1] = { text = _("BookOrbit"), help_text = _("BookOrbit lists in the panel."), sub_item_table = bookOrbitGroup() }
        end
        out[#out + 1] = { text = _("On This Device"), help_text = _("This Kobo's own lists in the panel."), sub_item_table = deviceGroup() }
        out[#out + 1] = { text = _("Panel"), help_text = _("The edge swipe and where the panel opens."), sub_item_table = panelGroup() }
        out[#out + 1] = { text = _("Help"), sub_item_table = helpGroup() }
        return out
    end

    -- OrbitShelf's settings window when it's there (2.2.17+: it takes our title), else
    -- KOReader's menu with the same groups. Decided on the tap, not when the menu is made:
    -- patches (and the Add-ons menu) are set up before plugins like OrbitShelf load.
    local function windowReady()
        local O = package.loaded["orbitshelf_core"]
        if type(O) ~= "table" then return nil end
        if type(O.Settings) ~= "table" then pcall(require, "orbitshelf_settings") end
        if type(O.Settings) == "table" and O.Settings.OPTS and type(O.Settings.show) == "function" then return O end
        return nil
    end
    return {
        text = _("SimpleUI Side Panel"),
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            local O = windowReady()
            if not O then
                -- KOReader's menu: the groups as this entry's page
                if touchmenu_instance and type(touchmenu_instance.onMenuSelect) == "function" then
                    touchmenu_instance:onMenuSelect({ text = _("SimpleUI Side Panel"), sub_item_table = groups() })
                end
                return
            end
            if touchmenu_instance and type(touchmenu_instance.closeMenu) == "function" then
                pcall(touchmenu_instance.closeMenu, touchmenu_instance)
            end
            require("ui/uimanager"):nextTick(function()
                local ok, shown = pcall(O.Settings.show, groups, { title = _("Side Panel"), version = VERSION })
                if not ok or shown == false then
                    -- 1.0.43: said, not silent: what went wrong goes to crash.log
                    logger.warn(TAG, "settings window didn't open:", tostring(shown))
                    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                        text = _("The Side Panel's settings window didn't open. crash.log has why."), timeout = 3 })
                end
            end)
        end,
    }
end


-- ---- Tools menu (same pattern as SimpleUI Tweaks / tweaks-menu) --------------------
local function addToOrder(order_mod)
    local ok, order = pcall(require, order_mod)
    if not ok or type(order) ~= "table" or type(order.tools) ~= "table" then return end
    for _i, v in ipairs(order.tools) do
        if v == "simpleui_sidepanel" then return end
    end
    local pos = #order.tools + 1
    for i, v in ipairs(order.tools) do
        if type(v) == "string" and v:find("^%-%-%-") then pos = i break end
    end
    table.insert(order.tools, pos, "simpleui_sidepanel")
end

openPanelSettings = function()
    local item = buildMenu()
    if type(item) == "table" and type(item.callback) == "function" then item.callback(nil) end
end

local function lazyMenu()
    local menu = buildMenu()
    menu.sorting_hint = "tools"
    return menu
end

-- Appears under Tools > Add-ons when 2-tweaks-menu.lua is installed
local TM = package.loaded.tweaks_mods or {}
package.loaded.tweaks_mods = TM
TM.entries = TM.entries or {}
TM.entries.simpleui_sidepanel = {
    text  = "SimpleUI Side Panel",
    where = "filemanager",
    build = lazyMenu,
}

local function hookMenu(menu_mod, order_mod)
    local ok, Menu = pcall(require, menu_mod)
    if not ok or type(Menu) ~= "table" or type(Menu.setUpdateItemTable) ~= "function" then return end
    if Menu._simpleui_sidepanel_hooked then return end
    Menu._simpleui_sidepanel_hooked = true
    local orig = Menu.setUpdateItemTable
    Menu.setUpdateItemTable = function(self, ...)
        -- Our own Tools entry only without the Add-ons menu (2-tweaks-menu.lua),
        -- or when it's turned off there. Checked at menu build time, so patch
        -- file order doesn't matter.
        local in_addons = TM.active and (type(TM.shows) ~= "function" or TM.shows("simpleui_sidepanel"))
        if type(self.menu_items) == "table" and not in_addons then
            pcall(addToOrder, order_mod)
            self.menu_items.simpleui_sidepanel = lazyMenu()
        end
        return orig(self, ...)
    end
end

pcall(hookMenu, "apps/filemanager/filemanagermenu", "ui/elements/filemanager_menu_order")
pcall(hookMenu, "apps/reader/readermenu", "ui/elements/reader_menu_order")

package.loaded.simpleui_sidepanel = {
    name = "simpleui_sidepanel",
    version = VERSION,
    onHomeShow = onHomeShow,
    -- Shared compact book detail (cover, author, description, Open / BookOrbit / Cancel).
    -- Used by this panel and by Reading Log Tweaks (Book Club, etc.).
    showCompactBookDetail = showCompactBookDetail,
    -- 1.0.31: BookOrbit books that aren't on the device, for other patches
    -- (Reading Log Tweaks' picks). item = { id, cv (cover version) }
    boCoverPath = function(item) return BoThumbs.path and BoThumbs.path(item) or nil end,
    boFetchCovers = function(items, on_done) if BoThumbs.fetchItems then BoThumbs.fetchItems(items, on_done) end end,
    boDownload = function(entry, on_done) if BoThumbs.download then BoThumbs.download(entry, on_done) end end,
    -- 1.0.32: where a BookOrbit book is on this device, or nil
    boLocalPath = function(id) return liveBookPath(id, nil) end,
    -- 1.0.33: forget the cover files known (after Clean Up Cache)
    boCoverForget = function() if BoThumbs.forget then BoThumbs.forget() end end,
}

-- Patch Backup & Restore (2-backup-patches.lua): our settings as a backup
-- target. Works in either patch load order.
do
    local BK = package.loaded.backup_patches or { targets = {} }
    package.loaded.backup_patches = BK
    BK.targets = BK.targets or {}
    local target = {
        id = "simpleui_sidepanel",
        text = "SimpleUI Side Panel",
        setting_prefix = SETTINGS_KEY,
        -- BookOrbit lists kept for the panel: fetched again when needed
        skip_keys = { BO_COLLS_CACHE_KEY, BO_BOOKS_CACHE_KEY },
    }
    if type(BK.register) == "function" then pcall(BK.register, target) else table.insert(BK.targets, target) end
end

logger.info(TAG, "========== v" .. VERSION .. " LOADED ==========")
