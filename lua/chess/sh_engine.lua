--[[
	GarryChess — шахматный движок (общая часть: клиент и сервер)

	Чистый Lua 5.1, без зависимостей от Garry's Mod API — можно запускать
	и тестировать отдельно (например, через lupa/lua-интерпретатор).

	Кодировка доски: клетки 1..64, a1 = 1, h1 = 8, a8 = 57, h8 = 64.
	Фигуры: "P","N","B","R","Q","K" — белые, "p","n","b","r","q","k" — чёрные, "." — пусто.
]]

Chess = Chess or {}
Chess.__index = Chess

local KNIGHT_OFFSETS = { { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 }, { 1, -2 }, { 1, 2 }, { 2, -1 }, { 2, 1 } }
local KING_OFFSETS   = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
local BISHOP_DIRS    = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
local ROOK_DIRS      = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
local PROMOTIONS     = { "Q", "R", "B", "N" }

local function split(str, sep)
	local out = {}
	for token in string.gmatch(str, "[^" .. sep .. "]+") do
		out[#out + 1] = token
	end
	return out
end

-- -----------------------------------------------------------------------------
-- Базовые функции клеток
-- -----------------------------------------------------------------------------

function Chess.fileOf(sq) return (sq - 1) % 8 + 1 end
function Chess.rankOf(sq) return math.floor((sq - 1) / 8) + 1 end
function Chess.sq(file, rank) return (rank - 1) * 8 + file end
function Chess.isValidSq(file, rank) return file >= 1 and file <= 8 and rank >= 1 and rank <= 8 end

function Chess.isWhitePiece(p) return p ~= "." and p == p:upper() end
function Chess.isBlackPiece(p) return p ~= "." and p ~= p:upper() end

function Chess:colorOf(piece)
	if piece == "." then return nil end
	return Chess.isWhitePiece(piece) and "white" or "black"
end

-- -----------------------------------------------------------------------------
-- Конструкторы
-- -----------------------------------------------------------------------------

function Chess.new()
	local self = setmetatable({}, Chess)
	self.board = {}
	local back = { "R", "N", "B", "Q", "K", "B", "N", "R" }
	for rank = 1, 8 do
		for file = 1, 8 do
			local sq = Chess.sq(file, rank)
			if rank == 1 then
				self.board[sq] = back[file]
			elseif rank == 2 then
				self.board[sq] = "P"
			elseif rank == 7 then
				self.board[sq] = "p"
			elseif rank == 8 then
				self.board[sq] = back[file]:lower()
			else
				self.board[sq] = "."
			end
		end
	end
	self.turn = "white"
	self.castling = "KQkq"
	self.ep = 0
	self.halfmove = 0
	self.fullmove = 1
	self.undoStack = {}
	self.posCounts = {}
	self.posOrder = {}
	self:recordPosition()
	return self
end

function Chess.fromFEN(fen)
	local self = setmetatable({}, Chess)
	self.board = {}
	local parts = split(fen, " ")
	local rows = split(parts[1] or "", "/")
	for rank = 8, 1, -1 do
		local row = rows[8 - rank + 1] or ""
		local file = 1
		for i = 1, #row do
			local ch = row:sub(i, i)
			if ch >= "1" and ch <= "8" then
				local n = tonumber(ch)
				for _ = 1, n do
					self.board[Chess.sq(file, rank)] = "."
					file = file + 1
				end
			else
				self.board[Chess.sq(file, rank)] = ch
				file = file + 1
			end
		end
	end
	self.turn = (parts[2] == "b") and "black" or "white"
	self.castling = (parts[3] and parts[3] ~= "-") and parts[3] or "-"
	local ep = parts[4] or "-"
	self.ep = 0
	if ep ~= "-" then
		local f = ep:sub(1, 1):byte() - 96
		local r = tonumber(ep:sub(2, 2))
		if f >= 1 and f <= 8 and r >= 1 and r <= 8 then
			self.ep = Chess.sq(f, r)
		end
	end
	self.halfmove = tonumber(parts[5] or "0") or 0
	self.fullmove = tonumber(parts[6] or "1") or 1
	self.undoStack = {}
	self.posCounts = {}
	self.posOrder = {}
	self:recordPosition()
	return self
end

function Chess:toFEN()
	local rows = {}
	for rank = 8, 1, -1 do
		local row = ""
		local empty = 0
		for file = 1, 8 do
			local p = self.board[Chess.sq(file, rank)]
			if p == "." then
				empty = empty + 1
			else
				if empty > 0 then row = row .. tostring(empty); empty = 0 end
				row = row .. p
			end
		end
		if empty > 0 then row = row .. tostring(empty) end
		rows[#rows + 1] = row
	end
	local epStr = "-"
	if self.ep ~= 0 then
		epStr = string.char(96 + Chess.fileOf(self.ep)) .. tostring(Chess.rankOf(self.ep))
	end
	return table.concat(rows, "/") .. " " .. (self.turn == "white" and "w" or "b") .. " "
		.. (self.castling == "" and "-" or self.castling) .. " " .. epStr .. " "
		.. tostring(self.halfmove) .. " " .. tostring(self.fullmove)
end

function Chess:clone()
	local c = Chess.new()
	c:applyState(self:getState())
	return c
end

-- -----------------------------------------------------------------------------
-- Состояние / повторения
-- -----------------------------------------------------------------------------

function Chess:getState()
	return {
		board = table.concat(self.board),
		turn = self.turn,
		castling = self.castling,
		ep = self.ep,
		halfmove = self.halfmove,
		fullmove = self.fullmove,
	}
end

function Chess:applyState(state)
	self.board = {}
	for i = 1, 64 do
		self.board[i] = state.board:sub(i, i)
	end
	self.turn = state.turn
	self.castling = state.castling
	self.ep = state.ep
	self.halfmove = state.halfmove
	self.fullmove = state.fullmove
	self.undoStack = {}
	self.posCounts = {}
	self.posOrder = {}
	self:recordPosition()
end

function Chess:positionKey()
	return table.concat(self.board) .. " " .. self.turn .. " " .. self.castling .. " " .. tostring(self.ep)
end

function Chess:recordPosition()
	local key = self:positionKey()
	self.posCounts[key] = (self.posCounts[key] or 0) + 1
	self.posOrder[#self.posOrder + 1] = key
	return key
end

function Chess:positionCount(key)
	return self.posCounts[key] or 0
end

-- -----------------------------------------------------------------------------
-- Атаки
-- -----------------------------------------------------------------------------

function Chess:attacksSquare(sq, byColor)
	local dir = byColor == "white" and 1 or -1

	-- Пешки
	for _, df in ipairs({ -1, 1 }) do
		local f = Chess.fileOf(sq) + df
		local r = Chess.rankOf(sq) - dir
		if Chess.isValidSq(f, r) then
			local p = self.board[Chess.sq(f, r)]
			if p ~= "." and p:lower() == "p" and self:colorOf(p) == byColor then return true end
		end
	end

	-- Кони
	for _, o in ipairs(KNIGHT_OFFSETS) do
		local f = Chess.fileOf(sq) + o[1]
		local r = Chess.rankOf(sq) + o[2]
		if Chess.isValidSq(f, r) then
			local p = self.board[Chess.sq(f, r)]
			if p ~= "." and p:lower() == "n" and self:colorOf(p) == byColor then return true end
		end
	end

	-- Король
	for _, o in ipairs(KING_OFFSETS) do
		local f = Chess.fileOf(sq) + o[1]
		local r = Chess.rankOf(sq) + o[2]
		if Chess.isValidSq(f, r) then
			local p = self.board[Chess.sq(f, r)]
			if p ~= "." and p:lower() == "k" and self:colorOf(p) == byColor then return true end
		end
	end

	-- Слоны и ферзи (диагонали)
	for _, o in ipairs(BISHOP_DIRS) do
		local f = Chess.fileOf(sq) + o[1]
		local r = Chess.rankOf(sq) + o[2]
		while Chess.isValidSq(f, r) do
			local p = self.board[Chess.sq(f, r)]
			if p ~= "." then
				if self:colorOf(p) == byColor and (p:lower() == "b" or p:lower() == "q") then return true end
				break
			end
			f = f + o[1]
			r = r + o[2]
		end
	end

	-- Ладьи и ферзи (вертикали/горизонтали)
	for _, o in ipairs(ROOK_DIRS) do
		local f = Chess.fileOf(sq) + o[1]
		local r = Chess.rankOf(sq) + o[2]
		while Chess.isValidSq(f, r) do
			local p = self.board[Chess.sq(f, r)]
			if p ~= "." then
				if self:colorOf(p) == byColor and (p:lower() == "r" or p:lower() == "q") then return true end
				break
			end
			f = f + o[1]
			r = r + o[2]
		end
	end

	return false
end

function Chess:findKing(color)
	local target = color == "white" and "K" or "k"
	for sq = 1, 64 do
		if self.board[sq] == target then return sq end
	end
	return nil
end

function Chess:isInCheck(color)
	local ksq = self:findKing(color)
	if not ksq then return false end
	return self:attacksSquare(ksq, color == "white" and "black" or "white")
end

-- -----------------------------------------------------------------------------
-- Генерация ходов
-- -----------------------------------------------------------------------------

function Chess:genPawn(moves, sq, color)
	local dir = color == "white" and 1 or -1
	local startRank = color == "white" and 2 or 7
	local lastRank = color == "white" and 8 or 1
	local promLetters = color == "white" and PROMOTIONS or { "q", "r", "b", "n" }
	local f = Chess.fileOf(sq)
	local r = Chess.rankOf(sq)

	local function addMove(from, to, extra)
		local m = {
			from = from, to = to, piece = self.board[from],
			captured = nil, promotion = nil, castle = nil, ep = false, double = false,
		}
		if extra then
			for k, v in pairs(extra) do m[k] = v end
		end
		moves[#moves + 1] = m
	end

	-- Ход вперёд
	if Chess.isValidSq(f, r + dir) and self.board[Chess.sq(f, r + dir)] == "." then
		local to = Chess.sq(f, r + dir)
		if Chess.rankOf(to) == lastRank then
			for _, prom in ipairs(promLetters) do addMove(sq, to, { promotion = prom }) end
		else
			addMove(sq, to)
			-- Двойной ход с начальной позиции
			if r == startRank and self.board[Chess.sq(f, r + 2 * dir)] == "." then
				addMove(sq, Chess.sq(f, r + 2 * dir), { double = true })
			end
		end
	end

	-- Взятия
	for _, df in ipairs({ -1, 1 }) do
		local nf, nr = f + df, r + dir
		if Chess.isValidSq(nf, nr) then
			local to = Chess.sq(nf, nr)
			local target = self.board[to]
			if target ~= "." and self:colorOf(target) ~= color then
				if Chess.rankOf(to) == lastRank then
					for _, prom in ipairs(promLetters) do addMove(sq, to, { captured = target, promotion = prom }) end
				else
					addMove(sq, to, { captured = target })
				end
			elseif to == self.ep and target == "." then
				addMove(sq, to, { captured = color == "white" and "p" or "P", ep = true })
			end
		end
	end
end

function Chess:genStep(moves, sq, color, offsets)
	local f = Chess.fileOf(sq)
	local r = Chess.rankOf(sq)
	for _, o in ipairs(offsets) do
		local nf, nr = f + o[1], r + o[2]
		if Chess.isValidSq(nf, nr) then
			local to = Chess.sq(nf, nr)
			local target = self.board[to]
			if target == "." then
				moves[#moves + 1] = { from = sq, to = to, piece = self.board[sq], captured = nil, promotion = nil, castle = nil, ep = false, double = false }
			elseif self:colorOf(target) ~= color then
				moves[#moves + 1] = { from = sq, to = to, piece = self.board[sq], captured = target, promotion = nil, castle = nil, ep = false, double = false }
			end
		end
	end
end

function Chess:genSlide(moves, sq, color, dirs)
	local f = Chess.fileOf(sq)
	local r = Chess.rankOf(sq)
	for _, o in ipairs(dirs) do
		local nf, nr = f + o[1], r + o[2]
		while Chess.isValidSq(nf, nr) do
			local to = Chess.sq(nf, nr)
			local target = self.board[to]
			if target == "." then
				moves[#moves + 1] = { from = sq, to = to, piece = self.board[sq], captured = nil, promotion = nil, castle = nil, ep = false, double = false }
			else
				if self:colorOf(target) ~= color then
					moves[#moves + 1] = { from = sq, to = to, piece = self.board[sq], captured = target, promotion = nil, castle = nil, ep = false, double = false }
				end
				break
			end
			nf = nf + o[1]
			nr = nr + o[2]
		end
	end
end

function Chess:genCastling(moves, sq, color)
	local enemy = color == "white" and "black" or "white"
	local rights = self.castling
	if color == "white" and sq ~= 5 then return end
	if color == "black" and sq ~= 61 then return end
	if self:attacksSquare(sq, enemy) then return end

	if color == "white" then
		if rights:find("K", 1, true) and self.board[6] == "." and self.board[7] == "." and self.board[8] == "R"
			and not self:attacksSquare(6, enemy) and not self:attacksSquare(7, enemy) then
			moves[#moves + 1] = { from = 5, to = 7, piece = "K", captured = nil, promotion = nil, castle = "K", ep = false, double = false }
		end
		if rights:find("Q", 1, true) and self.board[4] == "." and self.board[3] == "." and self.board[2] == "." and self.board[1] == "R"
			and not self:attacksSquare(4, enemy) and not self:attacksSquare(3, enemy) then
			moves[#moves + 1] = { from = 5, to = 3, piece = "K", captured = nil, promotion = nil, castle = "Q", ep = false, double = false }
		end
	else
		if rights:find("k", 1, true) and self.board[62] == "." and self.board[63] == "." and self.board[64] == "r"
			and not self:attacksSquare(62, enemy) and not self:attacksSquare(63, enemy) then
			moves[#moves + 1] = { from = 61, to = 63, piece = "k", captured = nil, promotion = nil, castle = "K", ep = false, double = false }
		end
		if rights:find("q", 1, true) and self.board[60] == "." and self.board[59] == "." and self.board[58] == "." and self.board[57] == "r"
			and not self:attacksSquare(60, enemy) and not self:attacksSquare(59, enemy) then
			moves[#moves + 1] = { from = 61, to = 59, piece = "k", captured = nil, promotion = nil, castle = "Q", ep = false, double = false }
		end
	end
end

function Chess:generatePseudoMoves(color)
	local moves = {}
	for sq = 1, 64 do
		local p = self.board[sq]
		if p ~= "." and self:colorOf(p) == color then
			local t = p:lower()
			if t == "p" then
				self:genPawn(moves, sq, color)
			elseif t == "n" then
				self:genStep(moves, sq, color, KNIGHT_OFFSETS)
			elseif t == "k" then
				self:genStep(moves, sq, color, KING_OFFSETS)
				self:genCastling(moves, sq, color)
			elseif t == "b" then
				self:genSlide(moves, sq, color, BISHOP_DIRS)
			elseif t == "r" then
				self:genSlide(moves, sq, color, ROOK_DIRS)
			elseif t == "q" then
				self:genSlide(moves, sq, color, ROOK_DIRS)
				self:genSlide(moves, sq, color, BISHOP_DIRS)
			end
		end
	end
	return moves
end

-- -----------------------------------------------------------------------------
-- Применение / отмена хода
-- -----------------------------------------------------------------------------

function Chess:makeMove(m)
	local undo = {
		move = m,
		captured = m.captured,
		castling = self.castling,
		ep = self.ep,
		halfmove = self.halfmove,
		fullmove = self.fullmove,
	}
	local mover = self.turn
	local p = self.board[m.from]
	self.board[m.from] = "."

	if m.ep then
		local capSq = m.to + (mover == "white" and -8 or 8)
		self.board[capSq] = "."
	end

	self.board[m.to] = m.promotion or p

	if m.castle then
		if m.to == 7 then
			self.board[8] = "."
			self.board[6] = "R"
		elseif m.to == 3 then
			self.board[1] = "."
			self.board[4] = "R"
		elseif m.to == 63 then
			self.board[64] = "."
			self.board[62] = "r"
		elseif m.to == 59 then
			self.board[57] = "."
			self.board[60] = "r"
		end
	end

	-- Права на рокировку
	if p:lower() == "k" then
		if mover == "white" then
			self.castling = (self.castling:gsub("K", "")):gsub("Q", "")
		else
			self.castling = (self.castling:gsub("k", "")):gsub("q", "")
		end
	end
	if m.from == 8 or m.to == 8 then self.castling = self.castling:gsub("K", "") end
	if m.from == 1 or m.to == 1 then self.castling = self.castling:gsub("Q", "") end
	if m.from == 64 or m.to == 64 then self.castling = self.castling:gsub("k", "") end
	if m.from == 57 or m.to == 57 then self.castling = self.castling:gsub("q", "") end
	if self.castling == "" then self.castling = "-" end

	-- Поле для взятия на проходе
	if m.double then
		self.ep = m.from + (mover == "white" and 8 or -8)
	else
		self.ep = 0
	end

	-- Счётчик полуходов (правило 50 ходов)
	if p:lower() == "p" or m.captured then
		self.halfmove = 0
	else
		self.halfmove = self.halfmove + 1
	end

	if mover == "black" then self.fullmove = self.fullmove + 1 end
	self.turn = mover == "white" and "black" or "white"

	self.undoStack[#self.undoStack + 1] = undo
	self:recordPosition()
	return undo
end

function Chess:unmakeMove()
	local undo = table.remove(self.undoStack)
	if not undo then return nil end
	local m = undo.move
	local mover = self.turn == "white" and "black" or "white"

	self.castling = undo.castling
	self.ep = undo.ep
	self.halfmove = undo.halfmove
	self.fullmove = undo.fullmove
	self.turn = mover

	local p = self.board[m.to]
	self.board[m.to] = "."
	self.board[m.from] = m.promotion and m.piece or p

	if m.ep then
		local capSq = m.to + (mover == "white" and -8 or 8)
		self.board[capSq] = undo.captured
	elseif undo.captured then
		self.board[m.to] = undo.captured
	end

	if m.castle then
		if m.to == 7 then
			self.board[6] = "."
			self.board[8] = "R"
		elseif m.to == 3 then
			self.board[4] = "."
			self.board[1] = "R"
		elseif m.to == 63 then
			self.board[62] = "."
			self.board[64] = "r"
		elseif m.to == 59 then
			self.board[60] = "."
			self.board[57] = "r"
		end
	end

	local key = table.remove(self.posOrder)
	if key then
		self.posCounts[key] = self.posCounts[key] - 1
		if self.posCounts[key] <= 0 then self.posCounts[key] = nil end
	end
	return m
end

-- -----------------------------------------------------------------------------
-- Легальность и состояние партии
-- -----------------------------------------------------------------------------

function Chess:legalMoves(color)
	local pseudo = self:generatePseudoMoves(color)
	local legal = {}
	for _, m in ipairs(pseudo) do
		self:makeMove(m)
		local ok = not self:isInCheck(color)
		self:unmakeMove()
		if ok then
			legal[#legal + 1] = m
		end
	end
	return legal
end

function Chess:isInsufficientMaterial()
	local pieces = {}
	for sq = 1, 64 do
		local p = self.board[sq]
		if p ~= "." and p:lower() ~= "k" then
			pieces[#pieces + 1] = { p = p, sq = sq }
		end
	end
	if #pieces == 0 then return true end
	if #pieces == 1 then
		local t = pieces[1].p:lower()
		if t == "b" or t == "n" then return true end
	end
	-- Только слоны, причём все на полях одного цвета
	local allBishops = true
	local sqColor = nil
	for _, v in ipairs(pieces) do
		if v.p:lower() ~= "b" then
			allBishops = false
			break
		end
		local c = (Chess.fileOf(v.sq) + Chess.rankOf(v.sq)) % 2
		if sqColor == nil then
			sqColor = c
		elseif sqColor ~= c then
			return false
		end
	end
	if allBishops then return true end
	return false
end

-- Возвращает status, winnerColor (для мата)
function Chess:getStatus()
	local moves = self:legalMoves(self.turn)
	if #moves == 0 then
		if self:isInCheck(self.turn) then
			return "checkmate", self.turn == "white" and "black" or "white"
		end
		return "stalemate", nil
	end
	if self.halfmove >= 100 then return "fifty", nil end
	if self:positionCount(self:positionKey()) >= 3 then return "threefold", nil end
	if self:isInsufficientMaterial() then return "material", nil end
	return "ongoing", nil
end

-- -----------------------------------------------------------------------------
-- Нотация (SAN)
-- -----------------------------------------------------------------------------

function Chess:moveToSAN(m)
	local pieceType = m.piece:lower()
	local san = ""

	if m.castle == "K" then
		san = "O-O"
	elseif m.castle == "Q" then
		san = "O-O-O"
	else
		if pieceType ~= "p" then
			san = m.piece:upper()
			local legal = self:legalMoves(self.turn)
			local others = {}
			for _, lm in ipairs(legal) do
				if lm.to == m.to and lm.from ~= m.from and lm.piece:lower() == pieceType then
					others[#others + 1] = lm
				end
			end
			if #others > 0 then
				local sameFile = false
				for _, lm in ipairs(others) do
					if Chess.fileOf(lm.from) == Chess.fileOf(m.from) then sameFile = true end
				end
				if not sameFile then
					san = san .. string.char(96 + Chess.fileOf(m.from))
				else
					local sameRank = false
					for _, lm in ipairs(others) do
						if Chess.rankOf(lm.from) == Chess.rankOf(m.from) then sameRank = true end
					end
					if sameRank then
						san = san .. string.char(96 + Chess.fileOf(m.from)) .. tostring(Chess.rankOf(m.from))
					else
						san = san .. tostring(Chess.rankOf(m.from))
					end
				end
			end
		end

		if m.captured or m.ep then
			if pieceType == "p" then
				san = san .. string.char(96 + Chess.fileOf(m.from))
			end
			san = san .. "x"
		end

		san = san .. string.char(96 + Chess.fileOf(m.to)) .. tostring(Chess.rankOf(m.to))

		if m.promotion then
			san = san .. "=" .. m.promotion:upper()
		end
	end

	-- Шах / мат
	self:makeMove(m)
	local oppMoves = self:legalMoves(self.turn)
	if self:isInCheck(self.turn) then
		san = san .. (#oppMoves == 0 and "#" or "+")
	end
	self:unmakeMove()

	return san
end
