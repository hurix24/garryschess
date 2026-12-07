--[[
	GarryChess — клиент: доска, ходы, часы, итог партии
]]

if not CLIENT then return end

surface.CreateFont("ChessPieceFont", {
	font = "Roboto",
	size = 38,
	weight = 800,
	antialias = true,
})

ChessClient.boardFrame = nil
ChessClient.boardPanel = nil
ChessClient.squarePanels = {}
ChessClient.squarePieces = {}
ChessClient.moveList = nil
ChessClient.myClock = nil
ChessClient.oppClock = nil
ChessClient.statusLabel = nil
ChessClient.selectedSquare = nil
ChessClient.legalTargets = {}
ChessClient.state = nil
ChessClient.lastMove = nil
ChessClient.checkSquare = nil
ChessClient.myColor = "white"
ChessClient.opponentName = ""
ChessClient.tcLabel = ""
ChessClient.unlimited = false
ChessClient.resultPanel = nil
ChessClient.promotionFrame = nil

-- -----------------------------------------------------------------------------
-- Геометрия доски
-- -----------------------------------------------------------------------------

function ChessClient.displaySquare(f, r)
	if ChessClient.myColor == "white" then
		return Chess.sq(f + 1, 8 - r)
	else
		return Chess.sq(8 - f, r + 1)
	end
end

-- -----------------------------------------------------------------------------
-- Отрисовка
-- -----------------------------------------------------------------------------

function ChessClient.PaintSquare(panel, w, h)
	local sq = panel.square
	local f = Chess.fileOf(sq)
	local r = Chess.rankOf(sq)
	local light = (f + r) % 2 == 0
	local bg = light and Color(240, 217, 181) or Color(181, 136, 99)

	if ChessClient.lastMove and (sq == ChessClient.lastMove.from or sq == ChessClient.lastMove.to) then
		bg = light and Color(205, 210, 106) or Color(150, 155, 60)
	end
	if ChessClient.selectedSquare == sq then
		bg = Color(110, 180, 110)
	end

	surface.SetDrawColor(bg)
	surface.DrawRect(0, 0, w, h)

	-- фигура (с контрастной обводкой)
	local piece = ChessClient.squarePieces[sq]
	if piece and piece ~= "." then
		local isWhite = Chess.isWhitePiece(piece)
		local col = isWhite and Color(255, 255, 255) or Color(20, 20, 20)
		local shadow = isWhite and Color(20, 20, 20, 220) or Color(255, 255, 255, 210)
		local tx, ty = w / 2, h / 2
		draw.SimpleText(piece:upper(), "ChessPieceFont", tx + 1, ty + 2, shadow, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		draw.SimpleText(piece:upper(), "ChessPieceFont", tx, ty + 1, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end

	-- координата в углу клетки
	local coord = string.char(96 + f) .. tostring(r)
	draw.SimpleText(coord, "DermaDefault", 3, h - 3, Color(95, 65, 35), TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)

	if ChessClient.checkSquare == sq then
		surface.SetDrawColor(Color(220, 50, 50, 130))
		surface.DrawRect(0, 0, w, h)
	end

	if ChessClient.state then
		for _, m in ipairs(ChessClient.legalTargets) do
			if m.to == sq then
				if ChessClient.state.board:sub(sq, sq) ~= "." then
					surface.SetDrawColor(Color(40, 140, 40, 230))
					surface.DrawRect(1, 1, w - 2, 3)
					surface.DrawRect(1, h - 4, w - 2, 3)
					surface.DrawRect(1, 1, 3, h - 2)
					surface.DrawRect(w - 4, 1, 3, h - 2)
				else
					surface.SetDrawColor(Color(40, 140, 40, 200))
					surface.DrawRect(w / 2 - 7, h / 2 - 7, 14, 14)
				end
				break
			end
		end
	end
end

function ChessClient.RefreshBoard()
	local st = ChessClient.state
	if not st then return end

	ChessClient.squarePieces = {}
	for sq = 1, 64 do
		ChessClient.squarePieces[sq] = st.board:sub(sq, sq)
	end

	ChessClient.checkSquare = nil
	if st.check then
		local kingChar = st.turn == "white" and "K" or "k"
		for sq = 1, 64 do
			if st.board:sub(sq, sq) == kingChar then
				ChessClient.checkSquare = sq
				break
			end
		end
	end
end

function ChessClient.RefreshMoveList(history)
	local list = ChessClient.moveList
	if not IsValid(list) then return end
	list:Clear()
	local moveNum = 1
	for i = 1, #history, 2 do
		list:AddLine(tostring(moveNum), history[i], history[i + 1] or "")
		moveNum = moveNum + 1
	end
end

-- -----------------------------------------------------------------------------
-- Часы
-- -----------------------------------------------------------------------------

function ChessClient.FormatClock(ms)
	ms = math.max(0, math.floor(ms))
	local total = ms / 1000
	if total < 10 then
		return string.format("%.1f", total)
	end
	local m = math.floor(total / 60)
	local s = math.floor(total % 60)
	return string.format("%d:%02d", m, s)
end

function ChessClient.UpdateClocks(white, black)
	if ChessClient.unlimited then
		if IsValid(ChessClient.myClock) then ChessClient.myClock:SetText("∞") end
		if IsValid(ChessClient.oppClock) then ChessClient.oppClock:SetText("∞") end
		return
	end
	local my = ChessClient.myColor == "white" and white or black
	local opp = ChessClient.myColor == "white" and black or white
	if IsValid(ChessClient.myClock) then ChessClient.myClock:SetText(ChessClient.FormatClock(my)) end
	if IsValid(ChessClient.oppClock) then ChessClient.oppClock:SetText(ChessClient.FormatClock(opp)) end
end

-- -----------------------------------------------------------------------------
-- Построение окна доски
-- -----------------------------------------------------------------------------

function ChessClient.OpenBoard()
	if not ChessClient.game then return end
	if IsValid(ChessClient.boardFrame) then
		ChessClient.boardFrame:Remove()
	end
	if IsValid(ChessClient.resultPanel) then
		ChessClient.resultPanel:Remove()
	end

	local game = ChessClient.game
	ChessClient.myColor = game.color
	ChessClient.opponentName = game.opponent
	ChessClient.tcLabel = game.tcLabel
	ChessClient.unlimited = game.unlimited
	ChessClient.selectedSquare = nil
	ChessClient.legalTargets = {}

	local frame = vgui.Create("DFrame")
	frame:SetSize(860, 560)
	frame:Center()
	frame:SetTitle("Шахматы — вы за " .. (ChessClient.myColor == "white" and "белых" or "чёрных")
		.. " против " .. ChessClient.opponentName)
	frame:SetVisible(true)
	frame:SetDraggable(true)
	frame:ShowCloseButton(true)
	frame:MakePopup()
	ChessClient.boardFrame = frame

	-- доска
	local boardPanel = vgui.Create("DPanel", frame)
	boardPanel:SetPos(10, 30)
	boardPanel:SetSize(480, 480)
	ChessClient.boardPanel = boardPanel

	ChessClient.squarePanels = {}
	ChessClient.squarePieces = {}
	for r = 0, 7 do
		for f = 0, 7 do
			local sq = ChessClient.displaySquare(f, r)
			local panel = vgui.Create("DPanel", boardPanel)
			panel:SetPos(f * 60, r * 60)
			panel:SetSize(60, 60)
			panel.square = sq
			panel.Paint = function(self, w, h)
				ChessClient.PaintSquare(self, w, h)
			end
			panel.OnMouseReleased = function(self, mousecode)
				if mousecode == MOUSE_LEFT then
					ChessClient.OnSquareClick(self.square)
				end
			end
			ChessClient.squarePanels[sq] = panel
		end
	end

	-- правая панель
	local oppName = vgui.Create("DLabel", frame)
	oppName:SetPos(500, 30)
	oppName:SetSize(350, 20)
	oppName:SetText("Соперник: " .. ChessClient.opponentName)
	oppName:SetFont("DermaDefaultBold")

	local oppClock = vgui.Create("DLabel", frame)
	oppClock:SetPos(500, 52)
	oppClock:SetSize(350, 30)
	oppClock:SetFont("DermaLarge")
	oppClock:SetContentAlignment(5)
	oppClock:SetText("...")
	ChessClient.oppClock = oppClock

	local status = vgui.Create("DLabel", frame)
	status:SetPos(500, 86)
	status:SetSize(350, 20)
	status:SetText("")
	ChessClient.statusLabel = status

	local moveList = vgui.Create("DListView", frame)
	moveList:SetPos(500, 110)
	moveList:SetSize(350, 300)
	moveList:AddColumn("#")
	moveList:AddColumn("Белые")
	moveList:AddColumn("Чёрные")
	ChessClient.moveList = moveList

	local myClock = vgui.Create("DLabel", frame)
	myClock:SetPos(500, 418)
	myClock:SetSize(350, 30)
	myClock:SetFont("DermaLarge")
	myClock:SetContentAlignment(5)
	myClock:SetText("...")
	ChessClient.myClock = myClock

	local info = vgui.Create("DLabel", frame)
	info:SetPos(500, 450)
	info:SetSize(350, 20)
	info:SetText("Время: " .. ChessClient.tcLabel)
	info:SetContentAlignment(5)

	local resign = vgui.Create("DButton", frame)
	resign:SetPos(500, 478)
	resign:SetSize(170, 34)
	resign:SetText("Сдаться")
	resign.DoClick = function()
		Derma_Query("Вы уверены, что хотите сдаться?", "Шахматы",
			"Да", function()
				net.Start("ChessResign")
				net.WriteUInt(ChessClient.game.id, 16)
				net.SendToServer()
			end,
			"Нет")
	end

	local close = vgui.Create("DButton", frame)
	close:SetPos(680, 478)
	close:SetSize(170, 34)
	close:SetText("Закрыть")
	close.DoClick = function()
		frame:Remove()
	end

	ChessClient.RefreshBoard()

	-- попросить у сервера актуальное состояние (например, при повторном открытии)
	if game.status == "active" then
		net.Start("ChessSync")
		net.WriteUInt(game.id, 16)
		net.SendToServer()
	else
		ChessClient.ShowResult()
	end
end

-- -----------------------------------------------------------------------------
-- Ходы
-- -----------------------------------------------------------------------------

function ChessClient.OnSquareClick(sq)
	local st = ChessClient.state
	if not st then return end
	if not ChessClient.game or ChessClient.game.status ~= "active" then return end
	if st.turn ~= ChessClient.myColor then return end

	-- попытка сделать ход выбранной фигурой
	if ChessClient.selectedSquare then
		for _, m in ipairs(ChessClient.legalTargets) do
			if m.to == sq then
				if m.promotion then
					ChessClient.OpenPromotion(m)
				else
					ChessClient.SendMove(m)
				end
				return
			end
		end
	end

	-- выбор фигуры
	local piece = st.board:sub(sq, sq)
	local pieceColor = nil
	if piece ~= "." then
		pieceColor = Chess.isWhitePiece(piece) and "white" or "black"
	end

	if pieceColor == ChessClient.myColor then
		ChessClient.selectedSquare = sq
		local eng = Chess.new()
		eng:applyState(st)
		local legal = eng:legalMoves(ChessClient.myColor)
		ChessClient.legalTargets = {}
		for _, m in ipairs(legal) do
			if m.from == sq then
				ChessClient.legalTargets[#ChessClient.legalTargets + 1] = m
			end
		end
	else
		ChessClient.selectedSquare = nil
		ChessClient.legalTargets = {}
	end
end

function ChessClient.SendMove(m)
	if not ChessClient.game then return end
	net.Start("ChessMove")
	net.WriteUInt(ChessClient.game.id, 16)
	net.WriteUInt(m.from, 8)
	net.WriteUInt(m.to, 8)
	net.WriteString(m.promotion or "")
	net.SendToServer()
	ChessClient.selectedSquare = nil
	ChessClient.legalTargets = {}
end

function ChessClient.OpenPromotion(m)
	if IsValid(ChessClient.promotionFrame) then
		ChessClient.promotionFrame:Remove()
	end

	local frame = vgui.Create("DFrame")
	frame:SetSize(300, 110)
	frame:Center()
	frame:SetTitle("Превращение пешки")
	frame:MakePopup()
	ChessClient.promotionFrame = frame

	local pieces = { "Q", "R", "B", "N" }
	for i, p in ipairs(pieces) do
		local btn = vgui.Create("DButton", frame)
		btn:SetPos(10 + (i - 1) * 70, 40)
		btn:SetSize(62, 50)
		btn:SetFont("DermaLarge")
		btn:SetText(p)
		btn.DoClick = function()
			m.promotion = (ChessClient.myColor == "white") and p or p:lower()
			ChessClient.SendMove(m)
			frame:Remove()
		end
	end
end

-- -----------------------------------------------------------------------------
-- Итог
-- -----------------------------------------------------------------------------

function ChessClient.reasonText(reason)
	local t = {
		checkmate = "Мат",
		stalemate = "Пат",
		fifty = "Правило 50 ходов",
		threefold = "Троекратное повторение",
		material = "Недостаточно материала",
		time = "Флаг упал",
		resign = "Соперник сдался",
		disconnect = "Соперник отключился",
	}
	return t[reason] or reason or ""
end

function ChessClient.ShowResult()
	if not ChessClient.game then return end
	if IsValid(ChessClient.resultPanel) then
		ChessClient.resultPanel:Remove()
	end

	local game = ChessClient.game
	local frame = vgui.Create("DFrame")
	frame:SetSize(400, 230)
	frame:Center()
	frame:SetTitle("Партия окончена")
	frame:SetVisible(true)
	frame:MakePopup()
	ChessClient.resultPanel = frame

	local myName = LocalPlayer():Name()
	local text
	if not game.winnerName or game.winnerName == "" then
		text = "Ничья"
	elseif game.winnerName == myName then
		text = "Вы победили!"
	else
		text = "Вы проиграли"
	end

	local lbl = vgui.Create("DLabel", frame)
	lbl:SetPos(10, 36)
	lbl:SetSize(380, 80)
	lbl:SetText(text .. "\n" .. ChessClient.reasonText(game.reason))
	lbl:SetContentAlignment(5)
	lbl:SetWrap(true)
	lbl:SetFont("DermaLarge")

	local rematch = vgui.Create("DButton", frame)
	rematch:SetPos(30, 140)
	rematch:SetSize(160, 44)
	rematch:SetText("Реванш")
	rematch.DoClick = function()
		net.Start("ChessRematch")
		net.WriteUInt(game.id, 16)
		net.SendToServer()
		rematch:SetText("Отправлено")
		rematch:SetDisabled(true)
	end

	local close = vgui.Create("DButton", frame)
	close:SetPos(210, 140)
	close:SetSize(160, 44)
	close:SetText("Закрыть")
	close.DoClick = function()
		frame:Remove()
		if IsValid(ChessClient.boardFrame) then ChessClient.boardFrame:Remove() end
		ChessClient.game = nil
		ChessClient.state = nil
	end
end

-- -----------------------------------------------------------------------------
-- Сетевые сообщения
-- -----------------------------------------------------------------------------

net.Receive("ChessStart", function()
	local id = net.ReadUInt(16)
	local color = net.ReadString()
	local opponent = net.ReadString()
	local tcLabel = net.ReadString()
	local whiteTime = net.ReadUInt(32)
	local blackTime = net.ReadUInt(32)
	local inc = net.ReadUInt(32)

	ChessClient.game = {
		id = id,
		color = color,
		opponent = opponent,
		tcLabel = tcLabel,
		unlimited = (whiteTime == 0 and blackTime == 0),
		status = "active",
	}

	ChessClient.OpenBoard()
	ChessClient.UpdateClocks(whiteTime, blackTime)

	if IsValid(ChessClient.menu) then ChessClient.menu:Remove() end
	if IsValid(ChessClient.invite) then ChessClient.invite:Remove() end
end)

net.Receive("ChessState", function()
	if not ChessClient.game then return end
	local id = net.ReadUInt(16)
	if ChessClient.game.id ~= id then return end

	local board = net.ReadString()
	local turn = net.ReadString()
	local castling = net.ReadString()
	local ep = net.ReadUInt(8)
	local halfmove = net.ReadUInt(16)
	local fullmove = net.ReadUInt(16)
	local lastFrom = net.ReadUInt(8)
	local lastTo = net.ReadUInt(8)
	local whiteTime = net.ReadUInt(32)
	local blackTime = net.ReadUInt(32)
	local check = net.ReadBool()
	local count = net.ReadUInt(16)

	local history = {}
	for i = 1, count do
		history[i] = net.ReadString()
	end

	ChessClient.state = {
		board = board,
		turn = turn,
		castling = castling,
		ep = ep,
		halfmove = halfmove,
		fullmove = fullmove,
		check = check,
	}
	ChessClient.lastMove = (lastFrom > 0 and lastTo > 0) and { from = lastFrom, to = lastTo } or nil
	ChessClient.selectedSquare = nil
	ChessClient.legalTargets = {}

	ChessClient.UpdateClocks(whiteTime, blackTime)
	ChessClient.RefreshBoard()
	ChessClient.RefreshMoveList(history)

	if IsValid(ChessClient.statusLabel) then
		if ChessClient.game.status == "ended" then
			ChessClient.statusLabel:SetText("Партия окончена")
		else
			ChessClient.statusLabel:SetText(turn == ChessClient.myColor and "Ваш ход" or "Ход соперника")
		end
	end
end)

net.Receive("ChessTime", function()
	if not ChessClient.game then return end
	local id = net.ReadUInt(16)
	if ChessClient.game.id ~= id then return end
	local white = net.ReadUInt(32)
	local black = net.ReadUInt(32)
	ChessClient.UpdateClocks(white, black)
end)

net.Receive("ChessEnd", function()
	if not ChessClient.game then return end
	local id = net.ReadUInt(16)
	if ChessClient.game.id ~= id then return end
	local winnerName = net.ReadString()
	local reason = net.ReadString()

	ChessClient.game.status = "ended"
	ChessClient.game.winnerName = winnerName
	ChessClient.game.reason = reason

	ChessClient.ShowResult()
end)
