local _dir = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
local function lrequire(name)
    local key = _dir .. name
    if not package.loaded[key] then
        package.loaded[key] = assert(loadfile(_dir .. name .. ".lua"))()
    end
    return package.loaded[key]
end

local Device          = require("device")
local Font            = require("ui/font")
local FrameContainer  = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local Size            = require("ui/size")
local TextBoxWidget   = require("ui/widget/textboxwidget")
local UIManager       = require("ui/uimanager")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")
local _               = require("i18n")
local T               = require("ffi/util").template

local DailySeed              = require("daily_seed")
local PuzzleStats            = require("puzzle_stats")
local ScreenBase             = require("screen_base")
local MenuHelper             = require("menu_helper")
local KeyboardWidget         = lrequire("common/keyboard_widget")
local CryptogramBoard        = lrequire("board")
local CryptogramBoardWidget  = lrequire("board_widget")

local DeviceScreen = Device.screen

-- ---------------------------------------------------------------------------
-- CryptogramScreen
-- ---------------------------------------------------------------------------

local GAME_RULES_EN = _([[
Cryptogram — Rules

Decode the encrypted message by cracking the letter substitution cipher.

Each letter has been replaced by another letter.
The same substitution is used consistently throughout the message.
Tap a cipher letter to select it, then tap the keyboard to type your guess for the real letter.
Typing the same guess again erases it; Clear erases every guess.
Use logic and common word patterns to deduce the full message.

Hint writes one correct letter: a wrong guess is put right first, else the most frequent letter not decoded yet. A phrase decoded with a hint does not count in the records.

Daily Challenge: the same quotation under the same cipher for everyone today (in the game's language).
]])

local GAME_RULES_FR = [[
Cryptogramme — Règles

Décodez le message chiffré en craquant son chiffre par substitution de lettres.

Chaque lettre a été remplacée par une autre lettre, de façon cohérente dans tout le texte.
Appuyez sur une lettre chiffrée pour la sélectionner, puis tapez votre proposition.
Retapez la même lettre pour l'effacer ; « Effacer tout » retire toutes les propositions.
Utilisez les motifs des mots et la fréquence des lettres pour déduire le message complet.

Astuce écrit une lettre juste : une proposition fausse est corrigée d'abord, sinon la lettre non décodée la plus fréquente. Un message décodé avec une astuce ne compte pas dans les records.

Défi du jour : la même citation, avec le même chiffre, pour tout le monde aujourd'hui (dans la langue du jeu).
]]

-- A wider landscape side panel than the fleet default: the keyboard is the
-- whole control, and its ten keys a row need the width (common/screen_base).
local CryptogramScreen = ScreenBase:extend{
    landscape_controls_ratio = 0.45,
}

function CryptogramScreen:init()
    local state = self.plugin:loadState()
    local lang  = self.plugin:getLang({ "fr", "en" })
    -- defer: a saved game is restored without drawing (and marking as
    -- seen) a phrase that would be thrown away at once.
    self.board  = CryptogramBoard:new{ lang = lang, plugin = self.plugin, defer = true }
    if not self.board:load(state) then
        self.board:newGame()
    end
    ScreenBase.init(self)
end

-- Records (game-common's puzzle_stats.lua): phrases decoded without a
-- hint, and the streak of days with one; a Daily Challenge decoded is
-- reported to the Dashboard. No clock, no levels: counts only.
function CryptogramScreen:solveRecord()
    local b = self.board
    if not b:isComplete() then return nil end
    return {
        assisted = (b.hints_used or 0) > 0,
        daily    = b.daily and PuzzleStats.dayOfSeed(b.daily) or false,
    }
end

function CryptogramScreen:serializeState()
    return self.board:serialize()
end

-- Saves the game. A Daily Challenge is also kept apart ("daily_state"), so
-- that starting another game and coming back to today's challenge resumes
-- it instead of dealing it again.
function CryptogramScreen:_save()
    local data = self.board:serialize()
    self.plugin:saveState(data)
    if self.board.daily then self.plugin:saveSetting("daily_state", data) end
end

function CryptogramScreen:buildLayout()
    local is_landscape = self:isLandscape()

    local title_bar = self:buildTitleBar(_("Cryptogram"), function()
        return {
            { text = _("New game"),     callback = function() self:onNewGame() end },
            self:makeDailyButtonConfig(),
            { text = self:_langLabel(), callback = function() self:openLangMenu() end },
            self:makeRulesButtonConfig(GAME_RULES_EN, GAME_RULES_FR),
        }
    end)

    local controls_w = self:getControlsWidth()
    self.status_text:setMaxWidth(controls_w)
    self.keyboard_widget = KeyboardWidget.build{
        width      = controls_w,
        key_height = DeviceScreen:scaleBySize(52),
        onKey      = function(k) self:onVirtualKey(k) end,
    }
    local controls = VerticalGroup:new{
        align = "center",
        self.status_text,
        VerticalSpan:new{ width = Size.span.vertical_large },
        self.keyboard_widget,
        VerticalSpan:new{ width = Size.span.vertical_default },
        self:buildActionBar({
            { text = _("Hint"),  callback = function() self:onHint() end },
            { text = _("Clear"), callback = function() self:onClearAll() end },
        }),
    }

    -- The phrase gets the whole board budget: the widget picks the largest
    -- letter cells for which the word-wrapped text still fits.
    local frame_pad   = Size.padding.large
    local frame_extra = 2 * (frame_pad + Size.border.window)
    local budget_w, budget_h = self:getBoardBudget(title_bar, controls)

    -- Once solved, the phrase's source (author, work…) shows under it.
    local source_box, source_h = nil, 0
    if self.board.source and self.board:isComplete() then
        source_box = TextBoxWidget:new{
            text      = "— " .. self.board.source,
            face      = Font:getFace("cfont", 20),
            width     = math.max(budget_w - frame_extra, 80),
            alignment = "center",
        }
        source_h = source_box:getSize().h + Size.span.vertical_large
    end

    self.board_widget = CryptogramBoardWidget:new{
        board             = self.board,
        max_width         = math.max(budget_w - frame_extra, 80),
        max_height        = math.max(budget_h - frame_extra - source_h, 60),
        cipherTapCallback = function(ch) self:onCipherTap(ch) end,
    }

    local board_frame = FrameContainer:new{
        padding = frame_pad,
        margin  = 0,
        source_box and VerticalGroup:new{
            align = "center",
            self.board_widget,
            VerticalSpan:new{ width = Size.span.vertical_large },
            source_box,
        } or self.board_widget,
    }

    if is_landscape then
        local content = HorizontalGroup:new{
            align = "center",
            board_frame,
            HorizontalSpan:new{ width = self:getGutter() },
            controls,
        }
        self:buildLandscapeLayout(title_bar, content)
    else
        self:buildPortraitLayout(title_bar, board_frame,
            VerticalGroup:new{ align = "center", controls, VerticalSpan:new{ width = self:getGutter() } })
    end
    self:updateStatus()
end

function CryptogramScreen:isRoundOver()
    return self.board:isComplete()
end

function CryptogramScreen:onCipherTap(ch)
    self.board:selectCipher(ch)
    self.board_widget:refresh()
    self:updateStatus()
    self:_save()
end

function CryptogramScreen:onVirtualKey(key)
    if not self.board.selected_cipher then
        self:updateStatus(_("Tap a cipher letter first."))
        return
    end
    -- A key pressed on an already solved phrase must not count another win,
    -- nor does a phrase decoded with a hint.
    local was_complete = self.board:isComplete()
    self.board:assignLetter(key)
    local is_complete = self.board:isComplete()
    if is_complete and not was_complete and self.board:getHintsUsed() == 0 then
        self.board.wins = self.board.wins + 1
    end
    self:_save()
    if is_complete ~= was_complete then
        -- Solving shows the source under the phrase (re-typing a letter of
        -- a solved phrase un-solves it and hides it again): new layout.
        self:buildLayout()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
    else
        self.board_widget:refresh()
        self:updateStatus()
    end
end

function CryptogramScreen:onClearAll()
    self.board:clearAll()
    self.board_widget:refresh()
    self:refreshActionBar()
    self:updateStatus()
    self:_save()
end

function CryptogramScreen:onNewGame()
    local lang = self.plugin:getLang({ "fr", "en" })
    self.board.lang = lang
    local wins = self.board.wins
    self.board:newGame()
    self.board.wins = wins
    self:_save()
    self:buildLayout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

-- Today's quotation in the game's language (CryptogramBoard:newDailyGame).
-- Today's challenge already played -- on screen, or put aside by a game
-- started since -- is resumed where it was, never dealt again.
function CryptogramScreen:onDailyGame()
    local lang  = self.plugin:getLang({ "fr", "en" })
    local today = DailySeed.today()
    local board = self.board
    if not (board.daily == today and board.lang == lang) then
        self:newPuzzle()  -- records: another puzzle than the one on screen
        local wins  = board.wins
        local saved = self.plugin:getSetting("daily_state")
        if not (type(saved) == "table" and tonumber(saved.daily) == today
                and saved.lang == lang and board:load(saved)) then
            board.lang = lang
            board:newDailyGame()
        end
        board.wins = wins  -- the running count is today's, not the save's
        self:_save()
    end
    self:buildLayout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

-- Hint: one correct letter, written in (CryptogramBoard:findHint). The
-- phrase decoded afterwards is assisted: it does not count in the records,
-- nor in the wins.
function CryptogramScreen:onHint()
    if self.board:isComplete() then return end
    local cipher, plain = self.board:applyHint()
    if not cipher then return end
    self:markAssisted()
    self:_save()
    if self.board:isComplete() then
        -- Decoded: the source shows under the phrase.
        self:buildLayout()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
        return
    end
    self.board_widget:refresh()
    self:updateStatus(T(_("%1 stands for %2."), cipher, plain))
end

function CryptogramScreen:openLangMenu()
    local items = {
        { id = "en", text = _("English") },
        { id = "fr", text = _("Français") },
    }
    MenuHelper.openPickerMenu{
        title      = _("Language"),
        items      = items,
        current_id = self.plugin:getLang({ "fr", "en" }),
        parent     = self,
        on_select  = function(lang)
            self.plugin:setLang(lang)
            self.board.lang = lang
            if self.lang_btn then
                self.lang_btn:setText(self:_langLabel(), self.lang_btn.width)
            end
            self:onNewGame()
        end,
    }
end

function CryptogramScreen:updateStatus(msg)
    local status
    if msg then
        status = msg
    elseif self.board:isComplete() then
        status = T(_("Solved! Wins: %1"), self.board.wins)
    else
        -- The selected letter and its guess are shaded on the board itself;
        -- naming them here too only overflowed the landscape side panel.
        local decoded, total = self.board:decodedCount()
        status = self:joinStatus(self.board.daily and _("Daily Challenge") or nil,
            T(_("Decoded: %1/%2"), decoded, total))
    end
    ScreenBase.updateStatus(self, status)
end

function CryptogramScreen:_langLabel()
    local lang = self.plugin:getLang({ "fr", "en" })
    return T(_("Language: %1"), lang == "fr" and "FR" or "EN")
end

-- The phrase lists are only needed while a game is open: drop them when the
-- screen closes (the next game reads its language's list again).
function CryptogramScreen:onCloseWidget()
    CryptogramBoard.release()
end

return CryptogramScreen
