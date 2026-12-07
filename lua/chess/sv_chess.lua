--[[
	GarryChess — серверная логика

	Вызовы на партию, партии, контроль времени, валидация ходов, итоги.
]]

if not SERVER then return end

ChessSV = ChessSV or {}
ChessSV.games = ChessSV.games or {}
ChessSV.challenges = ChessSV.challenges or {}
ChessSV.playerGame = ChessSV.playerGame or {}
ChessSV.nextGameId = ChessSV.nextGameId or 1
ChessSV.nextChallengeId = ChessSV.nextChallengeId or 1

local CHALLENGE_RADIUS = 400   -- в каких единицах виден соперник (примерно 10 метров)
local CHALLENGE_TTL = 60       -- сколько секунд живёт вызов
local GAME_CLEANUP = 60        -- через сколько секунд удалить завершённую партию

-- -----------------------------------------------------------------------------
-- Утилиты
-- -----------------------------------------------------------------------------

local function formatTimeLabel(base, inc)
	if base == 0 then return "Без времени" end
	local m = math.floor(base / 60)
	local s = base % 60
	local str = ""
	if m > 0 then str = m .. " мин " end
	if s > 0 or m == 0 then str = str .. s .. " сек" end
	if inc > 0 then str = str .. " +" .. (inc / 1000) .. " сек" end
	return str
end

local function notify(ply, text)
	if not IsValid(ply) then return end
	net.Start("ChessNotify")
	net.WriteString(text)
	net.Send(ply)
end

-- -----------------------------------------------------------------------------
-- Рассылка состояния
-- -----------------------------------------------------------------------------

local function sendStart(ply, game, color)
	local opponent = color == "white" and game.black or game.white
	net.Start("ChessStart")
	net.WriteUInt(game.id, 16)
	net.WriteString(color)
	net.WriteString(opponent and opponent:Name() or "?")
	net.WriteString(game.tcLabel)
	net.WriteUInt(math.floor(game.time.white), 32)
	net.WriteUInt(math.floor(game.time.black), 32)
	net.WriteUInt(game.inc, 32)
	net.Send(ply)
end

local function sendState(game)
	local st = game.engine:getState()
	for _, ply in ipairs({ game.white, game.black }) do
		if IsValid(ply) then
			net.Start("ChessState")
			net.WriteUInt(game.id, 16)
			net.WriteString(st.board)
			net.WriteString(st.turn)
			net.WriteString(st.castling)
			net.WriteUInt(st.ep, 8)
			net.WriteUInt(st.halfmove, 16)
			net.WriteUInt(st.fullmove, 16)
			if game.lastMove then
				net.WriteUInt(game.lastMove.from, 8)
				net.WriteUInt(game.lastMove.to, 8)
			else
				net.WriteUInt(0, 8)
				net.WriteUInt(0, 8)
			end
			net.WriteUInt(math.max(0, math.floor(game.time.white)), 32)
			net.WriteUInt(math.max(0, math.floor(game.time.black)), 32)
			net.WriteBool(game.engine:isInCheck(st.turn))
			net.WriteUInt(#game.moveHistory, 16)
			for _, san in ipairs(game.moveHistory) do
				net.WriteString(san)
			end
			net.Send(ply)
		end
	end
end

local function sendTime(game)
	for _, ply in ipairs({ game.white, game.black }) do
		if IsValid(ply) then
			net.Start("ChessTime")
			net.WriteUInt(game.id, 16)
			net.WriteUInt(math.max(0, math.floor(game.time.white)), 32)
			net.WriteUInt(math.max(0, math.floor(game.time.black)), 32)
			net.Send(ply)
		end
	end
end

function ChessSV.EndGame(game, winner, reason)
	if game.status ~= "active" then return end
	game.status = "ended"
	game.winner = winner
	game.reason = reason

	local recipients = {}
	if IsValid(game.white) then recipients[#recipients + 1] = game.white end
	if IsValid(game.black) then recipients[#recipients + 1] = game.black end

	net.Start("ChessEnd")
	net.WriteUInt(game.id, 16)
	net.WriteString(winner and winner:Name() or "")
	net.WriteString(reason)
	net.Send(recipients)

	if IsValid(game.white) then ChessSV.playerGame[game.white:EntIndex()] = nil end
	if IsValid(game.black) then ChessSV.playerGame[game.black:EntIndex()] = nil end

	timer.Simple(GAME_CLEANUP, function()
		ChessSV.games[game.id] = nil
	end)
end

-- -----------------------------------------------------------------------------
-- Создание партии
-- -----------------------------------------------------------------------------

local function createGame(p1, p2, preset, sideChoice)
	local id = ChessSV.nextGameId
	ChessSV.nextGameId = ChessSV.nextGameId + 1

	local engine = Chess.new()
	local white, black
	if sideChoice == "white" then
		white, black = p1, p2
	elseif sideChoice == "black" then
		white, black = p2, p1
	else
		if math.random() < 0.5 then
			white, black = p1, p2
		else
			white, black = p2, p1
		end
	end

	local base = preset.base * 1000
	local game = {
		id = id,
		engine = engine,
		white = white,
		black = black,
		time = { white = base, black = base },
		inc = preset.inc,
		tcBase = preset.base,
		tcLabel = formatTimeLabel(preset.base, preset.inc),
		status = "active",
		lastTick = CurTime(),
		lastSync = CurTime(),
		lastMove = nil,
		moveHistory = {},
	}

	ChessSV.games[id] = game
	ChessSV.playerGame[white:EntIndex()] = id
	ChessSV.playerGame[black:EntIndex()] = id

	sendStart(white, game, "white")
	sendStart(black, game, "black")
	sendState(game)
	sendTime(game)

	return game
end

local function sendChallenge(challengeId, from, target, base, inc, side)
	net.Start("ChessChallenge")
	net.WriteUInt(challengeId, 16)
	net.WriteString(from:Name())
	net.WriteUInt(base, 32)
	net.WriteUInt(inc, 32)
	net.WriteString(side)
	net.Send(target)
end

local function registerChallenge(from, target, base, inc, side)
	local id = ChessSV.nextChallengeId
	ChessSV.nextChallengeId = ChessSV.nextChallengeId + 1
	ChessSV.challenges[id] = {
		from = from, to = target, base = base, inc = inc, side = side,
		expires = CurTime() + CHALLENGE_TTL,
	}
	timer.Simple(CHALLENGE_TTL, function()
		ChessSV.challenges[id] = nil
	end)
	sendChallenge(id, from, target, base, inc, side)
	return id
end

-- -----------------------------------------------------------------------------
-- Сетевые обработчики
-- -----------------------------------------------------------------------------

net.Receive("ChessNearby", function(len, ply)
	local list = {}
	for _, p in ipairs(player.GetAll()) do
		if p ~= ply and p:Alive() then
			local dist = p:GetPos():Distance(ply:GetPos())
			if dist <= CHALLENGE_RADIUS then
				list[#list + 1] = { index = p:EntIndex(), name = p:Name(), dist = math.floor(dist) }
			end
		end
	end
	table.sort(list, function(a, b) return a.dist < b.dist end)

	net.Start("ChessNearby")
	net.WriteUInt(#list, 16)
	for _, v in ipairs(list) do
		net.WriteUInt(v.index, 16)
		net.WriteString(v.name)
		net.WriteUInt(v.dist, 16)
	end
	net.Send(ply)
end)

net.Receive("ChessChallenge", function(len, ply)
	local targetIndex = net.ReadUInt(16)
	local base = net.ReadUInt(32)
	local inc = net.ReadUInt(32)
	local side = net.ReadString()

	if side ~= "white" and side ~= "black" and side ~= "random" then return end
	if base < 0 or base > 10800 then return end
	if inc < 0 or inc > 60000 then return end

	local target = Entity(targetIndex)
	if not IsValid(target) or not target:IsPlayer() or target == ply then
		notify(ply, "Соперник больше не доступен.")
		return
	end
	if ChessSV.playerGame[ply:EntIndex()] then
		notify(ply, "Вы уже играете партию.")
		return
	end
	if ChessSV.playerGame[target:EntIndex()] then
		notify(ply, "Соперник уже играет партию.")
		return
	end

	-- старые вызовы этого игрока заменяем
	for id, ch in pairs(ChessSV.challenges) do
		if ch.from == ply then
			ChessSV.challenges[id] = nil
		end
	end

	registerChallenge(ply, target, base, inc, side)
	notify(ply, "Вызов отправлен игроку " .. target:Name() .. ".")
end)

net.Receive("ChessAccept", function(len, ply)
	local id = net.ReadUInt(16)
	local ch = ChessSV.challenges[id]
	if not ch or ch.to ~= ply then return end
	ChessSV.challenges[id] = nil

	if not IsValid(ch.from) then return end
	if ChessSV.playerGame[ch.from:EntIndex()] or ChessSV.playerGame[ply:EntIndex()] then
		notify(ch.from, "Не удалось начать партию.")
		return
	end

	createGame(ch.from, ply, { base = ch.base, inc = ch.inc }, ch.side)
end)

net.Receive("ChessDecline", function(len, ply)
	local id = net.ReadUInt(16)
	local ch = ChessSV.challenges[id]
	if not ch or ch.to ~= ply then return end
	ChessSV.challenges[id] = nil
	notify(ch.from, ply:Name() .. " отклонил вызов.")
end)

net.Receive("ChessMove", function(len, ply)
	local id = net.ReadUInt(16)
	local game = ChessSV.games[id]
	if not game or game.status ~= "active" then return end

	local color = nil
	if game.white == ply then color = "white" elseif game.black == ply then color = "black" end
	if not color or game.engine.turn ~= color then return end

	local from = net.ReadUInt(8)
	local to = net.ReadUInt(8)
	local promotion = net.ReadString()
	if from < 1 or from > 64 or to < 1 or to > 64 then return end

	local legal = game.engine:legalMoves(color)
	local chosen = nil
	for _, m in ipairs(legal) do
		if m.from == from and m.to == to then
			if m.promotion then
				if promotion:upper() == m.promotion:upper() then
					chosen = m
					break
				end
			else
				chosen = m
				break
			end
		end
	end
	if not chosen then return end

	local san = game.engine:moveToSAN(chosen)
	game.engine:makeMove(chosen)
	game.lastMove = { from = from, to = to }
	game.moveHistory[#game.moveHistory + 1] = san

	if game.inc > 0 and game.time[color] > 0 then
		game.time[color] = game.time[color] + game.inc
	end
	game.lastTick = CurTime()
	game.lastSync = 0

	sendState(game)

	local status, winnerColor = game.engine:getStatus()
	if status == "checkmate" then
		ChessSV.EndGame(game, winnerColor == "white" and game.white or game.black, "checkmate")
	elseif status ~= "ongoing" then
		ChessSV.EndGame(game, nil, status)
	end
end)

net.Receive("ChessSync", function(len, ply)
	local id = net.ReadUInt(16)
	local game = ChessSV.games[id]
	if not game then return end
	if game.white ~= ply and game.black ~= ply then return end
	sendState(game)
	sendTime(game)
end)

net.Receive("ChessResign", function(len, ply)
	local id = net.ReadUInt(16)
	local game = ChessSV.games[id]
	if not game or game.status ~= "active" then return end
	if game.white ~= ply and game.black ~= ply then return end
	ChessSV.EndGame(game, game.white == ply and game.black or game.white, "resign")
end)

net.Receive("ChessRematch", function(len, ply)
	local id = net.ReadUInt(16)
	local game = ChessSV.games[id]
	if not game then return end
	if game.white ~= ply and game.black ~= ply then return end
	local opp = game.white == ply and game.black or game.white
	if not IsValid(opp) then return end
	if ChessSV.playerGame[ply:EntIndex()] or ChessSV.playerGame[opp:EntIndex()] then
		notify(ply, "Реванш уже невозможен: один из игроков занят.")
		return
	end

	for cid, ch in pairs(ChessSV.challenges) do
		if ch.from == ply then
			ChessSV.challenges[cid] = nil
		end
	end

	registerChallenge(ply, opp, game.tcBase, game.inc, "random")
	notify(ply, "Запрос на реванш отправлен.")
end)

-- -----------------------------------------------------------------------------
-- Таймеры и чистка
-- -----------------------------------------------------------------------------

hook.Add("Think", "ChessGameTick", function()
	local now = CurTime()
	for id, game in pairs(ChessSV.games) do
		if game.status == "active" then
			local dt = now - game.lastTick
			if dt > 0 then
				game.lastTick = now
				if game.tcBase > 0 then
					local side = game.engine.turn
					game.time[side] = game.time[side] - dt
					if game.time[side] <= 0 then
						game.time[side] = 0
						sendState(game)
						ChessSV.EndGame(game, side == "white" and game.black or game.white, "time")
					end
				end
			end
			if now - game.lastSync >= 0.5 then
				game.lastSync = now
				sendTime(game)
			end
		end
	end
end)

hook.Add("PlayerDisconnect", "ChessCleanup", function(ply)
	local gid = ChessSV.playerGame[ply:EntIndex()]
	if gid then
		local game = ChessSV.games[gid]
		if game and game.status == "active" then
			ChessSV.EndGame(game, game.white == ply and game.black or game.white, "disconnect")
		end
		ChessSV.playerGame[ply:EntIndex()] = nil
	end

	for id, ch in pairs(ChessSV.challenges) do
		if ch.from == ply or ch.to == ply then
			ChessSV.challenges[id] = nil
		end
	end
end)
