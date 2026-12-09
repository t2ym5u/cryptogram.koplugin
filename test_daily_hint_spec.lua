-- Daily Challenge and Hint (audit 2026-12-08, ideas 2 and 3).
--   * the daily phrase and cipher depend on the day and the language only;
--   * today's challenge already played is resumed, not dealt again;
--   * a daily phrase decoded is reported as that day's Daily Challenge;
--   * a hint writes one right letter (a wrong guess first) and makes the
--     phrase assisted.
-- The real screen.lua runs on top of permissive stubs for KOReader's UI.
local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"

local Stub
Stub = setmetatable({}, {
    __index = function() return Stub end,
    __call = function(_, a, b)
        local o = (a ~= Stub and type(a) == "table" and a) or (type(b) == "table" and b) or nil
        if o and getmetatable(o) == nil then return setmetatable(o, { __index = Stub }) end
        return o or Stub
    end,
    __add = function() return 0 end, __sub = function() return 0 end,
    __mul = function() return 0 end, __div = function() return 0 end,
    __idiv = function() return 0 end, __unm = function() return 0 end,
    __lt = function() return false end, __le = function() return true end,
    __concat = function() return "" end, __len = function() return 0 end,
})

local saved = {}
local stats_rows = {}

local function setup_env()
    saved.path = package.path
    saved.loaded = {}
    for k, v in pairs(package.loaded) do saved.loaded[k] = v end
    saved.preload = {}
    for k, v in pairs(package.preload) do saved.preload[k] = v end
    package.path = DIR .. "?.lua;" .. DIR .. "common/?.lua;" .. package.path
    for _i, m in ipairs({ "daily_seed", "puzzle_stats" }) do package.loaded[m] = nil end
    local i18n = setmetatable({ lang = function() return "en" end, extend = function() end },
        { __call = function(_, s) return s end })
    package.preload["i18n"] = function() return i18n end
    package.preload["ffi/util"] = function()
        return { template = function(s, ...)
            local args = { ... }
            return (tostring(s):gsub("%%(%d)", function(n) return tostring(args[tonumber(n)]) end))
        end }
    end
    package.preload["screen_base"] = function()
        local methods = {}
        local src = assert(io.open(DIR .. "common/screen_base.lua")):read("a")
        for m in src:gmatch("function ScreenBase:([%w_]+)") do methods[m] = true end
        local SB = {}
        SB.extend = function(self, o) o = o or {}; o.__index = o; return setmetatable(o, { __index = self }) end
        return setmetatable(SB, { __index = function(_, k) if methods[k] then return Stub end end })
    end
    package.loaded["stats_exporter"] = {
        get = function(_, id) return stats_rows[id] end,
        record = function(_, id, data)
            local row = stats_rows[id] or {}
            for k, v in pairs(data) do row[k] = v end
            stats_rows[id] = row
        end,
    }
    local searchers = package.searchers or package.loaders
    saved.searcher = function(name)
        if name:match("^ui/") or name:match("^ffi/") or name == "device" or name == "datastorage"
                or name == "luasettings" or name == "games_menu" or name == "settings_dialog" then
            return function() return Stub end, name
        end
        return nil
    end
    table.insert(searchers, 2, saved.searcher)
end

local function koreader(lang)
    _G.G_reader_settings = { readSetting = function(_, k) if k == "language" then return lang end end }
end

local function teardown_env()
    local searchers = package.searchers or package.loaders
    for i = #searchers, 1, -1 do
        if searchers[i] == saved.searcher then table.remove(searchers, i) end
    end
    for k in pairs(package.loaded) do package.loaded[k] = saved.loaded[k] end
    for k, v in pairs(saved.loaded) do package.loaded[k] = v end
    for k in pairs(package.preload) do package.preload[k] = saved.preload[k] end
    package.path = saved.path
    _G.G_reader_settings = nil
end

local function newPlugin(store)
    store = store or {}
    local PluginBase = require("plugin_base")
    local p = setmetatable({ name = "cryptogram" }, { __index = PluginBase })
    p.settings = {
        readSetting = function(_, k) return store[k] end,
        saveSetting = function(_, k, v) store[k] = v end,
        delSetting  = function(_, k) store[k] = nil end,
        flush = function() end,
    }
    p.settings_file = "/tmp/cryptogram_daily_spec.lua"
    -- PluginBase sits on stubbed KOReader classes: name the id outright.
    p.getPluginId = function() return "cryptogram" end
    return p, store
end

local function newScreen(plugin)
    local Screen = dofile(DIR .. "screen.lua")
    local s = setmetatable({ plugin = plugin }, { __index = Screen })
    s.buildLayout = function() end
    s.board_widget = Stub
    s:init()
    return s
end

-- The day DailySeed reports, for the next draws.
local function setDay(day)
    require("daily_seed").today = function() return day end
end


local function setDay(day)
    require("daily_seed").today = function() return day end
end

-- Types the right letter for every cipher letter (as a player would).
local function solve(s)
    local b = s.board
    for c, p in pairs(b.decipher_map) do
        if b.ciphered:find(c, 1, true) and b.user_map[c] ~= p then
            s:onCipherTap(c)
            s:onVirtualKey(p)
        end
    end
end

describe("Cryptogram Daily Challenge", function()
    local Board
    setup(function()
        setup_env()
        Board = dofile(DIR .. "board.lua")
    end)
    teardown(teardown_env)

    it("deals the same phrase and cipher all day, per language", function()
        setDay(2026343)
        local a, b = Board:new{ lang = "en", defer = true }, Board:new{ lang = "en", defer = true }
        a:newDailyGame()
        math.randomseed(1234)
        b:newDailyGame()
        assert.are.equal(a.phrase, b.phrase)
        assert.are.equal(a.ciphered, b.ciphered)
        assert.are.equal(2026343, a.daily)
        local fr = Board:new{ lang = "fr", defer = true }
        fr:newDailyGame()
        assert.are_not.equal(a.phrase, fr.phrase)
    end)

    it("changes from one day to the next", function()
        local phrases, n = {}, 0
        for day = 2026343, 2026349 do
            setDay(day)
            local b = Board:new{ lang = "en", defer = true }
            b:newDailyGame()
            if not phrases[b.phrase] then n = n + 1 end
            phrases[b.phrase] = true
        end
        assert.is_true(n >= 6, "a week of daily phrases should hardly repeat")
    end)

    it("today's challenge resumes where it was after another game", function()
        koreader("en")
        setDay(2026343)
        local s = newScreen((newPlugin()))
        s:onDailyGame()
        local phrase = s.board.phrase
        local c = s.board.ciphered:match("%u")
        s:onCipherTap(c)
        s:onVirtualKey(s.board.decipher_map[c])
        s:onNewGame()
        assert.is_nil(s.board.daily)
        s:onDailyGame()
        assert.are.equal(phrase, s.board.phrase)
        assert.are.equal(s.board.decipher_map[c], s.board.user_map[c])
        -- in French, French's own challenge
        koreader("fr")
        s:onDailyGame()
        assert.are.equal("fr", s.board.lang)
        assert.are.equal(2026343, s.board.daily)
        assert.are_not.equal(phrase, s.board.phrase)
    end)

    it("a daily phrase decoded is that day's Daily Challenge for the Dashboard", function()
        koreader("en")
        setDay(2026343)
        local PuzzleStats = require("puzzle_stats")
        local s = newScreen((newPlugin()))
        s:onDailyGame()
        PuzzleStats.observe(s)
        solve(s)
        local rec = s:solveRecord()
        assert.are.equal(PuzzleStats.dayOfSeed(2026343), rec.daily)
        assert.is_false(rec.assisted)
        stats_rows = {}
        PuzzleStats.observe(s)
        assert.are.equal(PuzzleStats.dayOfSeed(2026343), stats_rows.cryptogram.daily_day)
    end)

    it("a regular phrase decoded is no Daily Challenge", function()
        koreader("en")
        local s = newScreen((newPlugin()))
        s:onNewGame()
        solve(s)
        assert.is_false(s:solveRecord().daily)
    end)
end)

describe("Cryptogram hint", function()
    local Board
    setup(function()
        setup_env()
        Board = dofile(DIR .. "board.lua")
    end)
    teardown(teardown_env)

    local function letters(b)
        local set, n = {}, 0
        for ch in b.ciphered:gmatch("%u") do
            if not set[ch] then set[ch] = true; n = n + 1 end
        end
        return set, n
    end

    it("reveals one right letter at a time until the phrase is decoded", function()
        for seed = 1, 5 do
            math.randomseed(seed)
            local b = Board:new{ lang = "en" }
            local _set, n = letters(b)
            for i = 1, n do
                local c, p = b:applyHint()
                assert.are.equal(b.decipher_map[c], p)
                assert.are.equal(p, b.user_map[c])
                assert.are.equal(c, b.selected_cipher)
                local decoded = b:decodedCount()
                assert.are.equal(i, decoded)
            end
            assert.is_true(b:isComplete())
            assert.is_nil(b:findHint())
            assert.are.equal(n, b:getHintsUsed())
        end
    end)

    it("puts a wrong guess right first", function()
        math.randomseed(3)
        local b = Board:new{ lang = "en" }
        local c = b.ciphered:match("%u")
        local right = b.decipher_map[c]
        b.user_map[c] = right == "E" and "Z" or "E"
        assert.are.equal(c, b:findHint())
        b:applyHint()
        assert.are.equal(right, b.user_map[c])
    end)

    it("starts with the most frequent cipher letter", function()
        math.randomseed(5)
        local b = Board:new{ lang = "en" }
        local counts = {}
        for ch in b.ciphered:gmatch("%u") do counts[ch] = (counts[ch] or 0) + 1 end
        local max = 0
        for _c, n in pairs(counts) do max = math.max(max, n) end
        assert.are.equal(max, counts[b:findHint()])
    end)

    it("takes the right letter off a cipher letter that had it", function()
        math.randomseed(8)
        local b = Board:new{ lang = "en" }
        local target = b:findHint()
        local plain = b.decipher_map[target]
        local other
        for ch in b.ciphered:gmatch("%u") do if ch ~= target then other = ch break end end
        b.user_map = { [other] = plain }  -- wrong: that letter is the target's
        -- the wrong guess comes first
        assert.are.equal(other, b:findHint())
        b:applyHint()
        assert.are.equal(b.decipher_map[other], b.user_map[other])
        -- then the target gets its letter, and no other cipher letter has it
        b:applyHint()
        assert.are.equal(plain, b.user_map[target])
        for k, v in pairs(b.user_map) do
            if v == plain then assert.are.equal(target, k) end
        end
    end)

    it("survives a save", function()
        local b = Board:new{ lang = "en" }
        b:applyHint()
        local c = Board:new{ lang = "en", defer = true }
        c:load(b:serialize())
        assert.are.equal(1, c:getHintsUsed())
    end)

    it("makes the phrase decoded an assisted one, not a win", function()
        koreader("en")
        local s = newScreen((newPlugin()))
        local marked = false
        s.markAssisted = function() marked = true end
        s:onNewGame()
        local wins = s.board.wins
        s:onHint()
        assert.is_true(marked)
        solve(s)
        assert.is_true(s:solveRecord().assisted)
        assert.are.equal(wins, s.board.wins)
    end)
end)
