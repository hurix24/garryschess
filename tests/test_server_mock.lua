-- Мок Garry's Mod API для headless-теста серверной логики (вертя в lupa)
SERVER = true
NOW = 0

function CurTime() return NOW end

players = {}

local function MakeVector(x, y, z)
	return {
		x = x, y = y, z = z,
		Distance = function(self, o)
			local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
			return math.sqrt(dx * dx + dy * dy + dz * dz)
		end,
	}
end

function MakePlayer(idx, name, x, y, z)
	local p = {
		entIndex = idx,
		name = name,
		pos = MakeVector(x or 0, y or 0, z or 0),
		alive = true,
		inbox = {},
	}
	function p:EntIndex() return self.entIndex end
	function p:Name() return self.name end
	function p:GetPos() return self.pos end
	function p:Alive() return self.alive end
	function p:IsPlayer() return true end
	function p:SteamID64() return "STEAM_" .. self.entIndex end
	players[idx] = p
	return p
end

player = {}
timer = {}
hook = {}

function Entity(idx) return players[idx] end
function player.GetAll() return players end
function IsValid(p) return p ~= nil and p.alive end

function tableCopy(t)
	local c = {}
	for k, v in pairs(t) do c[k] = v end
	return c
end

-- --- net ---
net = { strings = {}, callbacks = {} }

function net.AddNetworkString(name) net.strings[name] = true end
function net.Start(name) net.current = { name = name, data = {} } end
function net.WriteString(v) table.insert(net.current.data, { "s", v }) end
function net.WriteUInt(v) table.insert(net.current.data, { "u", v }) end
function net.WriteBool(v) table.insert(net.current.data, { "b", v and 1 or 0 }) end

function net.Send(target)
	local list
	if target ~= nil and target.entIndex ~= nil then
		list = { target }
	else
		list = target or {}
	end
	for _, p in ipairs(list) do
		if p then
			table.insert(p.inbox, { name = net.current.name, data = tableCopy(net.current.data) })
		end
	end
end

function net.SendToServer() end

function net.Receive(name, fn) net.callbacks[name] = fn end

function net.ReadString() net.readPos = net.readPos + 1; return net.readData[net.readPos][2] end
function net.ReadUInt() net.readPos = net.readPos + 1; return net.readData[net.readPos][2] end
function net.ReadBool() net.readPos = net.readPos + 1; return net.readData[net.readPos][2] == 1 end

function net.Deliver(p, msg)
	net.readData = msg.data
	net.readPos = 0
	local fn = net.callbacks[msg.name]
	if fn then
		fn(#msg.data, p)
		return true
	else
		print("  [mock] Нет обработчика для " .. tostring(msg.name))
		return false
	end
end

-- Клиент отправляет сообщение серверу
function ClientSend(p, name, build)
	net.Start(name)
	build()
	net.Deliver(p, { name = name, data = tableCopy(net.current.data) })
end

-- --- timer ---
timers = {}
function timer.Simple(delay, fn) table.insert(timers, { delay = delay, fn = fn }) end

-- --- hook ---
hooks = {}
function hook.Add(event, name, fn)
	hooks[event] = hooks[event] or {}
	hooks[event][name] = fn
end

function RunThink()
	local fn = hooks.Think and hooks.Think.ChessGameTick
	if fn then fn() end
end

function PrintInbox(p, label)
	print("  " .. label .. " очередь " .. p:Name() .. ":")
	for i, m in ipairs(p.inbox) do
		local parts = {}
		for _, d in ipairs(m.data) do parts[#parts + 1] = tostring(d[2]) end
		print("    [" .. i .. "] " .. m.name .. " -> " .. table.concat(parts, " | "))
	end
end
