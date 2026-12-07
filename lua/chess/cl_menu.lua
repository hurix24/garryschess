--[[
	GarryChess — клиент: меню вызова на партию и приглашения
]]

if not CLIENT then return end

ChessClient = ChessClient or {}

ChessClient.game = nil          -- активная партия (заполняется в cl_board)
ChessClient.nearby = {}         -- список игроков рядом
ChessClient.menu = nil
ChessClient.menuList = nil
ChessClient.invite = nil
ChessClient.statusLabel = nil
ChessClient.selectedIndex = nil
ChessClient.selectedPreset = nil
ChessClient.selectedSide = "white"

-- -----------------------------------------------------------------------------
-- Клавиша по умолчанию: F6 (один раз, чтобы не перебивать пользовательский бинд)
-- -----------------------------------------------------------------------------

hook.Add("Initialize", "ChessAutoBind", function()
	timer.Simple(0, function()
		if not file.Exists("chess/bound.txt", "DATA") then
			RunConsoleCommand("bind", "F6", "chess_menu")
			file.CreateDir("chess")
			file.Write("chess/bound.txt", "1")
			print("[GarryChess] Клавиша F6 забиндена на открытие меню. Изменить: bind <клавиша> chess_menu")
		end
	end)
end)

-- -----------------------------------------------------------------------------
-- Утилиты
-- -----------------------------------------------------------------------------

function ChessClient.FormatTime(base, inc)
	if base == 0 then return "Без времени" end
	local m = math.floor(base / 60)
	local s = base % 60
	local str = ""
	if m > 0 then str = m .. " мин " end
	if s > 0 or m == 0 then str = str .. s .. " сек" end
	if inc > 0 then str = str .. " +" .. (inc / 1000) .. " сек" end
	return str
end

function ChessClient.Notify(text)
	if IsValid(ChessClient.menu) and IsValid(ChessClient.statusLabel) then
		ChessClient.statusLabel:SetText(text)
	else
		chat.AddText(Color(255, 200, 80), "[GarryChess] ", color_white, text)
	end
end

-- -----------------------------------------------------------------------------
-- Меню вызова
-- -----------------------------------------------------------------------------

function ChessClient.RefreshMenuList()
	local list = ChessClient.menuList
	if not IsValid(list) then return end
	list:Clear()
	for _, v in ipairs(ChessClient.nearby) do
		local line = list:AddLine(v.name, tostring(v.dist) .. " ед.")
		line.playerIndex = v.index
	end
	-- ближайший игрок выбран по умолчанию
	local lines = list:GetLines()
	if #lines > 0 then
		list:SelectItem(lines[1])
		ChessClient.selectedIndex = lines[1].playerIndex
	end
end

function ChessClient.OpenMenu()
	if IsValid(ChessClient.menu) then
		ChessClient.menu:Remove()
	end

	ChessClient.nearby = {}
	ChessClient.selectedIndex = nil
	ChessClient.selectedPreset = ChessTimePresets[7] -- 5 + 0
	ChessClient.selectedSide = "white"

	local frame = vgui.Create("DFrame")
	frame:SetSize(470, 560)
	frame:Center()
	frame:SetTitle("Шахматы — вызов на партию")
	frame:SetVisible(true)
	frame:SetDraggable(true)
	frame:ShowCloseButton(true)
	frame:MakePopup()
	ChessClient.menu = frame

	local lblNear = vgui.Create("DLabel", frame)
	lblNear:SetPos(10, 32)
	lblNear:SetSize(450, 20)
	lblNear:SetText("Игроки рядом (радиус 400 ед.):")
	lblNear:SetFont("DermaDefault")

	local list = vgui.Create("DListView", frame)
	list:SetPos(10, 54)
	list:SetSize(450, 170)
	list:AddColumn("Игрок")
	list:AddColumn("Дистанция")
	list:SetMultiSelect(false)
	list.OnRowSelected = function(self, index, line)
		if line then
			ChessClient.selectedIndex = line.playerIndex
		end
	end
	ChessClient.menuList = list
	ChessClient.RefreshMenuList()

	local btnRefresh = vgui.Create("DButton", frame)
	btnRefresh:SetPos(10, 230)
	btnRefresh:SetSize(220, 26)
	btnRefresh:SetText("Обновить список")
	btnRefresh.DoClick = function()
		ChessClient.nearby = {}
		ChessClient.RefreshMenuList()
		net.Start("ChessNearby")
		net.SendToServer()
	end

	local lblTime = vgui.Create("DLabel", frame)
	lblTime:SetPos(10, 268)
	lblTime:SetSize(450, 20)
	lblTime:SetText("Контроль времени:")

	local tcCombo = vgui.Create("DComboBox", frame)
	tcCombo:SetPos(10, 290)
	tcCombo:SetSize(450, 24)
	for _, p in ipairs(ChessTimePresets) do
		tcCombo:AddChoice(p.label, p)
	end
	tcCombo:ChooseOptionID(7)
	tcCombo.OnSelect = function(self, index, value, data)
		ChessClient.selectedPreset = data
	end

	local lblSide = vgui.Create("DLabel", frame)
	lblSide:SetPos(10, 326)
	lblSide:SetSize(450, 20)
	lblSide:SetText("Вы играете за:")

	local sideCombo = vgui.Create("DComboBox", frame)
	sideCombo:SetPos(10, 348)
	sideCombo:SetSize(450, 24)
	sideCombo:AddChoice("Белые", "white")
	sideCombo:AddChoice("Чёрные", "black")
	sideCombo:AddChoice("Случайно", "random")
	sideCombo:ChooseOptionID(1)
	sideCombo.OnSelect = function(self, index, value, data)
		ChessClient.selectedSide = data
	end

	local btnChallenge = vgui.Create("DButton", frame)
	btnChallenge:SetPos(10, 392)
	btnChallenge:SetSize(450, 36)
	btnChallenge:SetText("Вызвать на партию")
	btnChallenge.DoClick = function()
		if not ChessClient.selectedIndex then
			ChessClient.statusLabel:SetText("Выберите соперника из списка.")
			return
		end
		if not ChessClient.selectedPreset then
			ChessClient.statusLabel:SetText("Выберите контроль времени.")
			return
		end
		net.Start("ChessChallenge")
		net.WriteUInt(ChessClient.selectedIndex, 16)
		net.WriteUInt(ChessClient.selectedPreset.base, 32)
		net.WriteUInt(ChessClient.selectedPreset.inc, 32)
		net.WriteString(ChessClient.selectedSide)
		net.SendToServer()
		ChessClient.statusLabel:SetText("Вызов отправлен...")
	end

	local status = vgui.Create("DLabel", frame)
	status:SetPos(10, 440)
	status:SetSize(450, 60)
	status:SetText("Подойдите к игроку и выберите его в списке.")
	status:SetWrap(true)
	status:SetContentAlignment(4)
	ChessClient.statusLabel = status

	local hint = vgui.Create("DLabel", frame)
	hint:SetPos(10, 510)
	hint:SetSize(450, 40)
	hint:SetText("Меню: F6  (изменить: bind <клавиша> chess_menu)\nЗакрыть окна: chess_close")
	hint:SetWrap(true)
	hint:SetContentAlignment(4)

	net.Start("ChessNearby")
	net.SendToServer()
end

-- -----------------------------------------------------------------------------
-- Приглашение
-- -----------------------------------------------------------------------------

function ChessClient.OpenInvite(id, from, base, inc, side)
	if IsValid(ChessClient.invite) then
		ChessClient.invite:Remove()
	end

	local sideText
	if side == "white" then
		sideText = "Вы будете играть белыми."
	elseif side == "black" then
		sideText = "Вы будете играть чёрными."
	else
		sideText = "Стороны будут разыграны случайно."
	end

	local frame = vgui.Create("DFrame")
	frame:SetSize(380, 210)
	frame:Center()
	frame:SetTitle("Шахматный вызов")
	frame:SetVisible(true)
	frame:SetDraggable(true)
	frame:ShowCloseButton(true)
	frame:MakePopup()
	ChessClient.invite = frame

	local lbl = vgui.Create("DLabel", frame)
	lbl:SetPos(10, 36)
	lbl:SetSize(360, 90)
	lbl:SetText(from .. " вызывает вас на партию!\nВремя: " .. ChessClient.FormatTime(base, inc) .. "\n" .. sideText)
	lbl:SetWrap(true)
	lbl:SetContentAlignment(4)

	local accept = vgui.Create("DButton", frame)
	accept:SetPos(40, 140)
	accept:SetSize(140, 42)
	accept:SetText("Принять")
	accept.DoClick = function()
		net.Start("ChessAccept")
		net.WriteUInt(id, 16)
		net.SendToServer()
		frame:Remove()
	end

	local decline = vgui.Create("DButton", frame)
	decline:SetPos(200, 140)
	decline:SetSize(140, 42)
	decline:SetText("Отклонить")
	decline.DoClick = function()
		net.Start("ChessDecline")
		net.WriteUInt(id, 16)
		net.SendToServer()
		frame:Remove()
	end
end

-- -----------------------------------------------------------------------------
-- Сетевые сообщения
-- -----------------------------------------------------------------------------

net.Receive("ChessNearby", function()
	local count = net.ReadUInt(16)
	ChessClient.nearby = {}
	for _ = 1, count do
		local index = net.ReadUInt(16)
		local name = net.ReadString()
		local dist = net.ReadUInt(16)
		ChessClient.nearby[#ChessClient.nearby + 1] = { index = index, name = name, dist = dist }
	end
	ChessClient.RefreshMenuList()
end)

net.Receive("ChessChallenge", function()
	local id = net.ReadUInt(16)
	local from = net.ReadString()
	local base = net.ReadUInt(32)
	local inc = net.ReadUInt(32)
	local side = net.ReadString()
	ChessClient.OpenInvite(id, from, base, inc, side)
end)

net.Receive("ChessNotify", function()
	ChessClient.Notify(net.ReadString())
end)

-- -----------------------------------------------------------------------------
-- Консольные команды
-- -----------------------------------------------------------------------------

concommand.Add("chess_menu", function()
	if ChessClient.game then
		ChessClient.OpenBoard()
	else
		ChessClient.OpenMenu()
	end
end)

concommand.Add("chess_close", function()
	if IsValid(ChessClient.menu) then ChessClient.menu:Remove() end
	if IsValid(ChessClient.invite) then ChessClient.invite:Remove() end
	if IsValid(ChessClient.boardFrame) then ChessClient.boardFrame:Remove() end
end)

concommand.Add("chess_help", function()
	print("=== GarryChess ===")
	print("  chess_menu — открыть меню вызова / доску активной партии")
	print("  chess_close — закрыть все окна мода")
	print("  bind F6 chess_menu — назначить клавишу меню")
end)
