-- What surrounds the board of a game, on the real screens with an invented game and no network: the plates keep what they say while the clock runs, and the zen mode shows only the board and the clocks, what asks for attention and the answers to a question, with a tap outside the board to show the rest and the reader's next move or another tap to hide it.
-- Usage: KOREADER_DIR=<desktop KOReader> tools/koreader/run_headless.sh tools/koreader/check_game_screen.lua
local plugin_dir, out_dir = assert(os.getenv("PLUGIN_DIR")), os.getenv("OUTPUT_DIR")
require("setupkoenv")
local DataStorage = require("datastorage")
G_defaults = require("luadefaults"):open()
G_reader_settings = require("luasettings"):open(DataStorage:getDataDir() .. "/settings.reader.lua")
package.path = plugin_dir .. "/?.lua;" .. package.path
local Device = require("device")
local Screen = Device.screen
require("document/canvascontext"):init(Device)
local UIManager = require("ui/uimanager")
UIManager:init()
-- Nothing scheduled runs by itself: the clock is ticked by hand, and run_due runs what was asked for right away.
local due = {}
UIManager.scheduleIn = function(_, seconds, task)
    if seconds == 0 then
        due[#due + 1] = task
    end
end
local function run_due()
    local list = due
    due = {}
    for _, task in ipairs(list) do
        task()
    end
end

local Api = require("ink_knight/api")
local BoardScreen = require("ink_knight/ui/board_screen")
local Chess = require("ink_knight/chess")
local CorrespondenceScreen = require("ink_knight/ui/correspondence_screen")
local Home = require("ink_knight/ui/home")
local LiveGame = require("ink_knight/ui/live_game")
local OfflineGame = require("ink_knight/ui/offline_game")

require("ink_knight/awake").install("ink_knight")

local failures = 0
local function check(condition, message)
    if not condition then
        failures = failures + 1
        print("FAILED: " .. message)
    end
end

local home = Home:new{ version = "0" }
UIManager:show(home)
home.my_id = "reader"
home.net = { request = function() end, stream = function() return {} end, close_stream = function() end, tick = function() end, close = function() end }
local s = home.strings

local function live_game(state)
    local live = LiveGame.open(home, "gamescrn")
    local event = { moves = "e2e4 e7e5", wtime = 555000, btime = 522000, status = "started" }
    for key, value in pairs(state or {}) do
        event[key] = value
    end
    live.game:on_event({ type = "gameFull", speed = "rapid", clock = { initial = 600000, increment = 0 },
        white = { id = "reader", name = "Reader", rating = 1584 }, black = { id = "helena", name = "Helena", rating = 1612 }, state = event }, os.time())
    live:render()
    return live
end

-- The clock running does not take away what the plates say.
do
    local live = live_game()
    local top, bottom = live.screen.state.top.detail, live.screen.state.bottom.detail
    check(top and top:find("e5", 1, true) and bottom == s.status_your_turn, "the plates should say the move and the turn, not " .. tostring(top) .. " and " .. tostring(bottom))
    live:tick_clock()
    check(live.screen.state.top.detail == top and live.screen.state.bottom.detail == bottom, "the clock took the move and the turn off the plates: " .. tostring(live.screen.state.top.detail) .. ", " .. tostring(live.screen.state.bottom.detail))
    UIManager:close(live.screen)
    live = live_game({ bdraw = true })
    check(live.screen.state.top.note and live.screen.state.top.note.text == s.offers_draw_note, "the plate should say a draw is offered")
    live:tick_clock()
    check(live.screen.state.top.note and live.screen.state.top.note.text == s.offers_draw_note, "the clock took the draw offered off the plate")
    UIManager:close(live.screen)
end

-- The zen mode, in each kind of game.
-- Each tap comes long after the one before, or at once.
local seconds = 0
BoardScreen.now = function() return seconds end
local function tap(screen, x, y, at_once)
    seconds = seconds + (at_once and 0.3 or 60)
    screen:onTap(nil, { pos = { x = x, y = y } })
end
local function tap_square(screen, name)
    tap(screen, screen:square_center(Chess.square_from_name(name)))
end
local function outside(screen)
    tap(screen, screen.width / 2, screen.buttons_rect.y - screen:px(3))
end
local function shot(name)
    UIManager:forceRePaint()
    if out_dir then
        Screen.bb:writePNG(out_dir .. "/" .. name .. ".png")
    end
end
-- The regions sent to the screen while fn runs.
local function regions(fn)
    local list = {}
    UIManager:forceRePaint()
    local real = UIManager._refresh
    UIManager._refresh = function(manager, mode, region, ...)
        list[#list + 1] = { mode = mode, region = region }
        return real(manager, mode, region, ...)
    end
    fn()
    UIManager:forceRePaint()
    UIManager._refresh = real
    return list
end
local function touches_board(list, screen)
    for _, entry in ipairs(list) do
        if entry.mode == "full" or not entry.region or entry.region:intersectWith(screen.board_rect) then
            return true
        end
    end
    return false
end
local function hidden(screen)
    return #screen:button_rects() == 0 and screen:strip_region() == nil
end

check(home:option("zen_mode") == false, "the zen mode should be off by default")
do
    local live = live_game()
    check(not hidden(live.screen), "without the zen mode the buttons show")
    local moves = live.game.moves
    outside(live.screen)
    check(not hidden(live.screen) and live.game.moves == moves, "without the zen mode a tap outside the board does nothing")
    UIManager:close(live.screen)
end
home.settings:saveSetting("zen_mode", true)
home:apply_board_look()
do
    local live = live_game()
    local screen = live.screen
    check(hidden(screen), "in the zen mode a game shows no buttons, time or battery")
    check(screen:marks_last_move(), "the last move is marked, since no plate says it")
    shot("zen_live")
    local sent = regions(function() outside(screen) end)
    check(not hidden(screen) and #screen:button_rects() == #screen.state.buttons, "a tap outside the board shows the interface")
    check(#sent > 0 and not touches_board(sent, screen), "showing the interface leaves the board alone")
    shot("zen_live_interface")
    sent = regions(function() outside(screen) end)
    check(hidden(screen) and #sent > 0 and not touches_board(sent, screen), "another tap hides it, and the board stays as it is")
    tap(screen, screen.frame_rect.x + 1, screen.board_y + 10)
    check(hidden(screen), "a tap on the frame of the board does nothing")
    -- The clock ticks only on its bars, and the reader's move hides the interface.
    live:tick_clock()
    check(hidden(screen), "the clock does not bring the interface")
    outside(screen)
    tap_square(screen, "g1")
    check(not hidden(screen), "picking a piece keeps the interface")
    tap_square(screen, "f3")
    check(hidden(screen) and live.optimistic, "the reader's move hides the interface")
    UIManager:close(screen)

    -- What the other side asks shows with its answers, without the rest.
    live = live_game({ bdraw = true })
    screen = live.screen
    check(#screen:button_rects() == 3 and screen:strip_region() == nil, "a draw offered shows its answers in the zen mode")
    shot("zen_live_draw")
    local asked
    live.simple_action = function(_, request) asked = request end
    local yes = screen:button_rects()[3]
    tap(screen, yes.x + 5, yes.y + 5)
    check(asked and asked.path == Api.draw("gamescrn", true).path and hidden(screen) == false, "the answer to a draw goes out")
    live.game:on_event({ type = "gameState", moves = "e2e4 e7e5", wtime = 555000, btime = 522000, status = "started" }, os.time())
    live:render()
    check(hidden(screen), "with the question gone, its answers go too")
    -- A second tap in the same place, right after the buttons came under it, presses none of them; later it does.
    asked = nil
    local under = { x = screen.width * 0.4, y = screen.buttons_rect.y + 10 }
    tap(screen, under.x, under.y)
    tap(screen, under.x, under.y, true)
    check(not hidden(screen) and asked == nil, "a second tap at once should not offer a draw")
    tap(screen, under.x, under.y)
    check(asked ~= nil, "later the button answers")
    outside(screen)
    -- The end of the game brings everything back.
    live.game:on_event({ type = "gameState", moves = "e2e4 e7e5", wtime = 555000, btime = 522000, status = "resign", winner = "white" }, os.time())
    live:render()
    check(not hidden(screen), "the end of a game shows the interface")
    local count = #screen:button_rects()
    outside(screen)
    check(#screen:button_rects() == count, "and a tap outside the board does not hide it")
    UIManager:close(screen)

    -- A move to confirm.
    home.settings:saveSetting("confirm_moves", true)
    live = live_game()
    live:prepare_move(Chess.parse_uci(live.game.position, "g1f3"))
    check(#live.screen:button_rects() == 2, "a move to confirm shows its two answers in the zen mode")
    UIManager:close(live.screen)
    home.settings:delSetting("confirm_moves")
end
do
    home.settings:delSetting("two_player_game")
    local game = OfflineGame.open(home, { two_players = true })
    check(hidden(game.screen), "two people see only the board")
    outside(game.screen)
    tap_square(game.screen, "e2")
    tap_square(game.screen, "e4")
    check(game.moves == "e2e4" and hidden(game.screen), "a move of either hides the interface")
    outside(game.screen)
    game:on_button("undo")
    check(game.moves == "" and not hidden(game.screen), "taking a move back keeps it")
    for _, move in ipairs({ "f2f3", "e7e5", "g2g4", "d8h4" }) do
        tap_square(game.screen, move:sub(1, 2))
        tap_square(game.screen, move:sub(3, 4))
    end
    check(game.ending == "mate" and not hidden(game.screen), "mate shows the interface")
    -- A board that cannot be drawn keeps its buttons, with the way back.
    UIManager:close(game.screen)
    home.settings:delSetting("two_player_game")
    game = OfflineGame.open(home, { two_players = true })
    UIManager:forceRePaint()
    run_due()
    local function whole(list)
        for _, entry in ipairs(list) do
            if entry.mode == "full" then
                return true
            end
        end
        return false
    end
    game.screen.paint_board = function() error("planted") end
    tap_square(game.screen, "e2")
    UIManager:forceRePaint()
    check(whole(regions(run_due)) and not hidden(game.screen), "a board that cannot be drawn shows the buttons, sent to the screen")
    check(not whole(regions(run_due)), "and is sent once")
    game.screen.paint_board = nil
    tap_square(game.screen, "d2")
    UIManager:forceRePaint()
    check(whole(regions(run_due)) and hidden(game.screen), "drawn again, the board is alone again, sent whole")
    UIManager:close(game.screen)
    home.settings:delSetting("two_player_game")
    -- A clock paused, where no move can be made: the interface shows, also when the game is opened again.
    game = OfflineGame.open(home, { two_players = true, clock = "5+3" })
    tap_square(game.screen, "e2")
    tap_square(game.screen, "e4")
    tap_square(game.screen, "e7")
    tap_square(game.screen, "e5")
    check(hidden(game.screen), "with the clock running only the board and the clocks show")
    game:on_button("clock_pause")
    check(game.clock_paused and not hidden(game.screen), "a paused clock shows the interface")
    UIManager:close(game.screen)
    game = OfflineGame.open(home, { two_players = true, resume = true })
    check(game.clock_paused and not hidden(game.screen), "a paused game opened again shows the interface")
    game:on_button("clock_resume")
    check(not game.clock_paused and hidden(game.screen), "going on hides it")
    UIManager:close(game.screen)
    home.settings:delSetting("two_player_game")
end
do
    local kept = require("ink_knight/correspondence").from_playing({ gameId = "corr0001", color = "white", fen = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", lastMove = "e7e5", speed = "correspondence", secondsLeft = 90000, opponent = { username = "Helena" } }, os.time())
    home:save_correspondence({ account = "reader", name = "Reader", games = { kept } })
    local game = CorrespondenceScreen.open(home, "corr0001")
    check(hidden(game.screen), "correspondence shows only the board and the time left")
    shot("zen_correspondence")
    outside(game.screen)
    check(#game.screen:button_rects() > 0, "with its buttons a tap away")
    tap_square(game.screen, "g1")
    tap_square(game.screen, "f3")
    check(hidden(game.screen) and game.screen.state.bottom.note, "the move kept hides them and is said in a pill")
    shot("zen_correspondence_kept")
    UIManager:close(game.screen)
end

print(failures == 0 and "game screen: everything as expected" or (failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
