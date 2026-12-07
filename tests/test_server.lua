-- Интеграционный тест серверной логики GarryChess (запускается в lupa после мока)

local function assert(cond, msg)
	if not cond then error("ПРОВАЛ: " .. msg, 2) end
	print("  ok: " .. msg)
end

local function findMsg(p, name)
	for _, m in ipairs(p.inbox) do
		if m.name == name then return m end
	end
	return nil
end

local p1 = MakePlayer(1, "Алиса", 0, 0, 0)
local p2 = MakePlayer(2, "Боб", 100, 0, 0)

-- 1. Список игроков рядом
ClientSend(p1, "ChessNearby", function() end)
assert(findMsg(p1, "ChessNearby") ~= nil, "сервер прислал список игроков рядом")
assert(p1.inbox[1].data[1][2] == 1, "рядом один игрок")
assert(p1.inbox[1].data[3][2] == "Боб", "в списке Боб")
p1.inbox = {}

-- 2. Вызов
ClientSend(p1, "ChessChallenge", function()
	net.WriteUInt(2, 16)
	net.WriteUInt(300, 32)
	net.WriteUInt(0, 32)
	net.WriteString("random")
end)
assert(findMsg(p2, "ChessChallenge") ~= nil, "Боб получил вызов")
local chId = p2.inbox[1].data[1][2]
p2.inbox = {}

-- 3. Принятие
ClientSend(p2, "ChessAccept", function() net.WriteUInt(chId, 16) end)
assert(findMsg(p1, "ChessStart") ~= nil, "Алиса получила старт партии")
assert(findMsg(p2, "ChessStart") ~= nil, "Боб получил старт партии")

local game
for _, g in pairs(ChessSV.games) do game = g end
assert(game ~= nil, "партия создана")
assert(game.white and game.black, "стороны назначены")
assert(game.time.white == 300000 and game.time.black == 300000, "часы выставлены (300 сек)")

local white, black = game.white, game.black
print("  белые: " .. white:Name() .. ", чёрные: " .. black:Name())

-- 4. Ход не в очереди отклоняется
ClientSend(black, "ChessMove", function()
	net.WriteUInt(game.id, 16); net.WriteUInt(14, 8); net.WriteUInt(22, 8); net.WriteString("")
end)
assert(game.engine.turn == "white", "ход чёрных в очередь белых отклонён")

-- 5. Дурацкий мат: 1.f3 e5 2.g4 Qh4#
local function move(p, from, to, promotion)
	ClientSend(p, "ChessMove", function()
		net.WriteUInt(game.id, 16)
		net.WriteUInt(from, 8)
		net.WriteUInt(to, 8)
		net.WriteString(promotion or "")
	end)
end

move(white, 14, 22) -- f2-f3
assert(game.engine.turn == "black", "после f3 ходит чёрный")
move(black, 53, 37) -- e7-e5
move(white, 15, 31) -- g2-g4
assert(game.engine.turn == "black", "после g4 ходит чёрный")
move(black, 60, 32) -- d8-h4#
assert(game.status == "ended", "партия завершена")
assert(game.reason == "checkmate", "причина — мат")
assert(game.winner == black, "победили чёрные")
assert(findMsg(p1, "ChessEnd") ~= nil and findMsg(p2, "ChessEnd") ~= nil, "оба получили итог")
assert(findMsg(p1, "ChessEnd").data[2][2] == black:Name(), "имя победителя в итоге")
assert(findMsg(p1, "ChessEnd").data[3][2] == "checkmate", "причина в итоге")

-- 6. Флаг времени
p1.inbox, p2.inbox = {}, {}
ClientSend(p1, "ChessChallenge", function()
	net.WriteUInt(2, 16); net.WriteUInt(1, 32); net.WriteUInt(0, 32); net.WriteString("white")
end)
local ch2 = findMsg(p2, "ChessChallenge")
assert(ch2 ~= nil, "второй вызов доставлен")
p2.inbox = {}
ClientSend(p2, "ChessAccept", function() net.WriteUInt(ch2.data[1][2], 16) end)
local game2
for _, g in pairs(ChessSV.games) do
	if g.status == "active" then game2 = g end
end
assert(game2 and game2.time.white == 1000, "вторая партия создана (1 сек)")
game2.time.white = 0.05
NOW = NOW + 1
RunThink()
assert(game2.status == "ended" and game2.reason == "time", "флаг упал — победа чёрных")
assert(game2.winner == game2.black, "победитель по времени — чёрные")

-- 7. Сдача
p1.inbox, p2.inbox = {}, {}
ClientSend(p2, "ChessChallenge", function()
	net.WriteUInt(1, 16); net.WriteUInt(60, 32); net.WriteUInt(0, 32); net.WriteString("black")
end)
local ch3 = findMsg(p1, "ChessChallenge")
assert(ch3 ~= nil, "третий вызов доставлен")
p1.inbox = {}
ClientSend(p1, "ChessAccept", function() net.WriteUInt(ch3.data[1][2], 16) end)
local game3
for _, g in pairs(ChessSV.games) do
	if g.status == "active" then game3 = g end
end
assert(game3 ~= nil, "третья партия создана")
local loser = game3.white
local winner = game3.black
ClientSend(loser, "ChessResign", function() net.WriteUInt(game3.id, 16) end)
assert(game3.status == "ended" and game3.reason == "resign", "партия завершена сдачей")
assert(game3.winner == winner, "победитель — соперник сдавшегося")

-- 8. Вызов занятого игрока отклоняется
local p3 = MakePlayer(3, "Вика", 200, 0, 0)
p1.inbox, p2.inbox, p3.inbox = {}, {}, {}
ClientSend(p2, "ChessChallenge", function()
	net.WriteUInt(3, 16); net.WriteUInt(60, 32); net.WriteUInt(0, 32); net.WriteString("white")
end)
local ch4 = findMsg(p3, "ChessChallenge")
assert(ch4 ~= nil, "Вика получила вызов")
p3.inbox = {}
ClientSend(p3, "ChessAccept", function() net.WriteUInt(ch4.data[1][2], 16) end)

ClientSend(p1, "ChessChallenge", function()
	net.WriteUInt(2, 16); net.WriteUInt(60, 32); net.WriteUInt(0, 32); net.WriteString("white")
end)
assert(findMsg(p2, "ChessChallenge") == nil, "занятому игроку вызов не приходит")
assert(findMsg(p1, "ChessNotify") ~= nil, "вызывающему приходит уведомление")

print("ВСЕ СЕРВЕРНЫЕ ТЕСТЫ ПРОЙДЕНЫ")
