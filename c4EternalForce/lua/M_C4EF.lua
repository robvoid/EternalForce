-- 永恒原力：光剑/宗派状态同步（EEex 实现）
-- 取代 lib/sabre_check.baf 那 32×5 = 160 条轮询块。
-- 语法约束：必须同时能在 Lua 5.2.4 与 LuaJIT 2.1(5.1) 下运行 —— 不用 goto / 整除 / 位运算 / table.unpack。

-- 没有用 InfinityLoader.exe 启动时 EEex 不活动，直接退出
if EEex_Active == false then return end

-- 调试开关（发布默认关）：消息栏 + 控制台打 [C4EF] 面包屑
C4EF_DEBUG = true

function C4EF_Dbg(msg)
	if not C4EF_DEBUG then return end
	local line = "[C4EF] " .. tostring(msg)
	if Infinity_DisplayString then pcall(Infinity_DisplayString, line) end
	pcall(print, line)
end

-- 宗派顺序必须与 lib/sabre_checks.tph 里
--   ACTION_FOR_EACH kit0 IN JediA JediB JediC JediD SithA SithB
-- 完全一致（标识法术 c4efId1..6 按这个顺序生成）
C4EF_KITS = { "JediA", "JediB", "JediC", "JediD", "SithA", "SithB" }

-- 与 lib/_always.tph 的 sabre_check 数组一一对应：{ 武器, 宗派1, 宗派2, 专攻值 }
C4EF_SABRES = {
	{ "c4efJW4A", "JediB", "JediB", 11 },
	{ "c4efJW4B", "JediB", "JediB", 12 },
	{ "c4efJW4C", "JediB", "JediB", 13 },
	{ "c4efJW4D", "JediB", "JediB", 13 },
	{ "c4efSW4A", "SithA", "SithA", 11 },
	{ "c4efSW4B", "SithA", "SithA", 12 },
	{ "c4efSW4C", "SithA", "SithA", 13 },
	{ "c4efSW4D", "SithA", "SithA", 13 },
	{ "c4efJW1A", "JediB", "JediB", 1 },
	{ "c4efJW1B", "JediB", "JediB", 2 },
	{ "c4efJW1C", "JediB", "JediB", 3 },
	{ "c4efJW1D", "JediB", "JediB", 3 },
	{ "c4efJW2A", "JediC", "JediD", 1 },
	{ "c4efJW2B", "JediC", "JediD", 2 },
	{ "c4efJW2C", "JediC", "JediD", 3 },
	{ "c4efJW2D", "JediC", "JediD", 3 },
	{ "c4efJW3A", "JediC", "JediD", 11 },
	{ "c4efJW3B", "JediC", "JediD", 12 },
	{ "c4efJW3C", "JediC", "JediD", 13 },
	{ "c4efJW3D", "JediC", "JediD", 13 },
	{ "c4efSW1A", "SithA", "SithA", 1 },
	{ "c4efSW1B", "SithA", "SithA", 2 },
	{ "c4efSW1C", "SithA", "SithA", 3 },
	{ "c4efSW1D", "SithA", "SithA", 3 },
	{ "c4efSW2A", "SithB", "SithB", 1 },
	{ "c4efSW2B", "SithB", "SithB", 2 },
	{ "c4efSW2C", "SithB", "SithB", 3 },
	{ "c4efSW2D", "SithB", "SithB", 3 },
	{ "c4efSW3A", "SithB", "SithB", 11 },
	{ "c4efSW3B", "SithB", "SithB", 12 },
	{ "c4efSW3C", "SithB", "SithB", 13 },
	{ "c4efSW3D", "SithB", "SithB", 13 },
}

local function Apply(sp, opcode, res)
	if not sp then return false end
	local args = {
		effectID = opcode,
		targetType = 1,
		res = res,
		-- 122（Create Inventory Item）自带一条按 duration 计时的 123 移除效果；
		-- 默认 durationType=0/duration=0 会让物品生成后立刻被删（看着像"没发"），
		-- 这里统一用永久（1），和原版 give 法术的 timing=1 一致。
		durationType = 1,
	}
	if opcode == 122 then
		args.effectAmount = 1   -- Charges：0 可能表示不生成
	end
	local ok = pcall(EEex_GameObject_ApplyEffect, sp, args)
	if not ok then
		C4EF_Dbg("apply " .. tostring(opcode) .. " " .. tostring(res) .. " failed")
	end
	return ok
end

-- 移除身上所有光剑（112 背包 + 123 已装备）
function C4EF_Strip(sp)
	for i = 1, #C4EF_SABRES do
		local w = C4EF_SABRES[i][1]
		Apply(sp, 112, w)
		Apply(sp, 123, w)
	end
end

-- 该宗派 + 专攻值对应的光剑（同档的 C/D 两把都会返回）
function C4EF_Targets(kitName, prof)
	local out = {}
	if not prof or prof == 0 then return out end
	for i = 1, #C4EF_SABRES do
		local r = C4EF_SABRES[i]
		if r[4] == prof and (r[2] == kitName or r[3] == kitName) then
			out[#out + 1] = r[1]
		end
	end
	return out
end

-- 读当前宗派：c4EF_CurrentKit 由宗派标识法术/转职动作写入，0 表示不是光剑宗派
local function KitOf(sp)
	local kits = C4EF_KITS
	if not kits or #kits == 0 then return nil end
	local idx = EEex_Sprite_GetLocalInt(sp, "c4EF_CurrentKit")
	if not idx or idx < 1 or idx > #kits then return nil end
	return idx, kits[idx]
end

-- 日志里用来区分是哪个角色（同一个坐标刷多条时能看出来是不是同一个 sprite）
local function Uid(sp)
	local ok, id = pcall(EEex_Sprite_GetUUID, sp)
	if ok and id then return tostring(id) end
	return "?"
end

-- 整套重来：剥光剑 → 按当前宗派/专攻发 → 记录状态 → 清掉 NeedSync
local function ForceSync(sp, kitIdx, kitName, prof)
	local weapons = C4EF_Targets(kitName, prof)
	C4EF_Strip(sp)
	for i = 1, #weapons do Apply(sp, 122, weapons[i]) end
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberKit", kitIdx)
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberProf", prof)
	EEex_Sprite_SetLocalInt(sp, "c4EF_NeedSync", 0)
	C4EF_Dbg("sync: " .. kitName .. " prof=" .. tostring(prof) .. " -> " .. table.concat(weapons, ",") ..
		" [uuid=" .. Uid(sp) .. "]")
end

-- 换图/读档：只在「宗派或专攻与上次记录不同」或 NeedSync=1 时动手，避免每次换图都卸武器
function C4EF_SyncSprite(sp)
	if not sp then return false end
	local kitIdx, kitName = KitOf(sp)
	if not kitIdx then return false end

	local prof = EEex_Sprite_GetLocalInt(sp, "c4EF_Weapon_Proficiency")
	if kitIdx ~= EEex_Sprite_GetLocalInt(sp, "c4EF_SaberKit")
		or prof ~= EEex_Sprite_GetLocalInt(sp, "c4EF_SaberProf")
		or EEex_Sprite_GetLocalInt(sp, "c4EF_NeedSync") == 1 then
		ForceSync(sp, kitIdx, kitName, prof)
	end
	return true
end

-- opcode 402 回调（函数名必须 ≤8 字符且全大写）
-- 挂在：宗派标识法术、专攻/精通法术、修复法术 c4efSabF —— 每次都是「有变化」的信号
function C4EFSYNC(op402, sprite)
	if not sprite then return end
	local kitIdx, kitName = KitOf(sprite)
	if not kitIdx then return end
	local prof = EEex_Sprite_GetLocalInt(sprite, "c4EF_Weapon_Proficiency")
	ForceSync(sprite, kitIdx, kitName, prof)
end

-- 换图/读档后校正一次
if EEex_Sprite_AddLoadedListener then
	pcall(EEex_Sprite_AddLoadedListener, function(sprite)
		if sprite then C4EF_SyncSprite(sprite) end
	end)
end