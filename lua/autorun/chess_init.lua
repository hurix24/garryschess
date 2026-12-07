--[[
	GarryChess — точка входа аддона

	Структура аддона:
	  lua/autorun/chess_init.lua   — этот файл (конфиг, сетевые сообщения, подключение частей)
	  lua/chess/sh_engine.lua      — шахматный движок (общий, клиент + сервер)
	  lua/chess/sv_chess.lua       — серверная логика (вызовы, партии, часы)
	  lua/chess/cl_menu.lua        — клиентское меню вызова и приглашения
	  lua/chess/cl_board.lua       — клиентская доска, ходы, часы

	Клавиша по умолчанию: F6 (команда chess_menu), бинд меняется в консоли:
	  bind <клавиша> chess_menu
]]

-- -----------------------------------------------------------------------------
-- Контроли времени: все популярные режимы
-- base — базовое время в секундах, inc — добавление за ход в миллисекундах
-- base = 0 означает "без времени" (неограниченно)
-- -----------------------------------------------------------------------------

ChessTimeControls = ChessTimeControls or {}

local function addCategory(category, presets)
	ChessTimeControls[#ChessTimeControls + 1] = { category = category, presets = presets }
end

addCategory("Пуля", {
	{ label = "1 + 0", base = 60,   inc = 0 },
	{ label = "1 + 1", base = 60,   inc = 1000 },
	{ label = "2 + 0", base = 120,  inc = 0 },
	{ label = "2 + 1", base = 120,  inc = 1000 },
})

addCategory("Блиц", {
	{ label = "3 + 0",  base = 180,  inc = 0 },
	{ label = "3 + 2",  base = 180,  inc = 2000 },
	{ label = "5 + 0",  base = 300,  inc = 0 },
	{ label = "5 + 3",  base = 300,  inc = 3000 },
	{ label = "10 + 0", base = 600,  inc = 0 },
})

addCategory("Рапид", {
	{ label = "15 + 10", base = 900,  inc = 10000 },
	{ label = "25 + 10", base = 1500, inc = 10000 },
	{ label = "30 + 0",  base = 1800, inc = 0 },
})

addCategory("Классика", {
	{ label = "60 + 0",   base = 3600,  inc = 0 },
	{ label = "90 + 30",  base = 5400,  inc = 30000 },
	{ label = "120 + 15", base = 7200,  inc = 15000 },
	{ label = "180 + 30", base = 10800, inc = 30000 },
})

addCategory("Без времени", {
	{ label = "Неограниченно", base = 0, inc = 0 },
})

-- Плоский список для меню
ChessTimePresets = {}
for _, cat in ipairs(ChessTimeControls) do
	for _, p in ipairs(cat.presets) do
		ChessTimePresets[#ChessTimePresets + 1] = {
			label = cat.category .. ": " .. p.label,
			base = p.base,
			inc = p.inc,
		}
	end
end

-- -----------------------------------------------------------------------------
-- Сетевые сообщения
-- -----------------------------------------------------------------------------

util.AddNetworkString("ChessNearby")
util.AddNetworkString("ChessChallenge")
util.AddNetworkString("ChessAccept")
util.AddNetworkString("ChessDecline")
util.AddNetworkString("ChessNotify")
util.AddNetworkString("ChessStart")
util.AddNetworkString("ChessState")
util.AddNetworkString("ChessSync")
util.AddNetworkString("ChessMove")
util.AddNetworkString("ChessResign")
util.AddNetworkString("ChessEnd")
util.AddNetworkString("ChessTime")
util.AddNetworkString("ChessRematch")

-- -----------------------------------------------------------------------------
-- Подключение частей аддона
-- -----------------------------------------------------------------------------

if SERVER then
	AddCSLuaFile("chess/sh_engine.lua")
	AddCSLuaFile("chess/cl_menu.lua")
	AddCSLuaFile("chess/cl_board.lua")
	include("chess/sh_engine.lua")
	include("chess/sv_chess.lua")
else
	include("chess/sh_engine.lua")
	include("chess/cl_menu.lua")
	include("chess/cl_board.lua")
end
