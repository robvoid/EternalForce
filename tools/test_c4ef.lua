-- 永恒原力 · M_C4EF.lua 离线单测（不需要游戏）
--
-- 用桩顶替 EEex API，加载真实的 lua/M_C4EF.lua，断言：
--   1. 光剑表 32 条、宗派名合法、按 prof 精确匹配
--   2. 老档（c4EF_CurrentKit 缺失）也能靠 Kit(Myself,xxx) 探到宗派并把剑发回来
--   3. 探针结论优先于 c4EF_CurrentKit 变量
--   4. 非队友 / 非本宗派：不该动手的情况
--   5. 增量：已同步时不动；NeedSync=1 强制重来
--   6. 剑丢了自动补回（「不可丢弃」提示）；错误专攻/错误宗派提示
--   7. 换宗派不报「错误宗派」；非光剑宗派带剑会被收走
--   8. load 回调接线（光剑 + 剑式菜单 + HLA 对账）
--   9. 剑式切换菜单：等级 → 菜单型，已对就不再发；西斯清空
--  10. HLA 对账：登记/补发/错宗派不处理/706 光环
--
-- 两个运行时都要 0 failure：
--   C:\tools\lua-5.2.4_Win64_bin\lua52.exe  <本文件>
--   scripts\luajit-host\bin\Debug\net9.0\luajit-host.exe <本文件>

local here = (debug.getinfo(1, "S").source or ""):gsub("^@", "")
local dir = here:match("^(.*)[/\\][^/\\]*$") or "."
local MOD_LUA = dir .. "/../c4EternalForce/lua/M_C4EF.lua"

local fails = 0
local function ok(cond, msg)
	if cond then
		print("  ok   " .. msg)
	else
		fails = fails + 1
		print("  FAIL " .. msg)
	end
end

--------------------------------------------------
-- 桩
--------------------------------------------------

local calls = {}    -- applyEffect
local msgs = {}     -- DisplayTextRef
local casts = {}    -- ReallyForceSpellRES
local loadedCb = nil

EEex_Active = true

local function NewSprite(opts)
	opts = opts or {}
	return {
		kit = opts.kit,
		slot = opts.slot,
		level = opts.level,
		aura = opts.aura,
		vars = opts.vars or {},
		items = opts.items or {},
		known = opts.known or {},
	}
end

EEex_Sprite_GetCharacterIndex = function(sp) return sp.slot end

EEex_Sprite_GetLocalInt = function(sp, k)
	local v = sp.vars[k]
	if v == nil then return 0 end
	return v
end

EEex_Sprite_SetLocalInt = function(sp, k, v) sp.vars[k] = v end

EEex_Sprite_GetUUID = function(sp) return 0x11 end

EEex_Sprite_DisplayTextRef = function(sp, strref)
	msgs[#msgs + 1] = strref
end

-- 安装期生成的 strref 表（真实环境里由 C4EFStr.lua 提供）
C4EF_MSG = nil
Infinity_DoFile = function(name)
	if name == "C4EFStr" then
		C4EF_MSG = { jedi = { 11, 12, 13, 14 }, sith = { 21, 22, 23, 24 } }
	end
end

EEex_Action_ExecuteResponseStringOnAIBaseInstantly = function(str, sp)
	local res = str:match('^ReallyForceSpellRES%("([^"]+)",Myself%)$')
	casts[#casts + 1] = res or str
	return true
end

-- 只认模块里用到的几种触发器
EEex_Trigger_EvalConditionalStringAsAIBase = function(cond, sp)
	local kit = cond:match("^Kit%(Myself,(%w+)%)$")
	if kit then return kit == sp.kit end

	local lv = cond:match("^LevelLT%(Myself,(%d+)%)$")
	if lv then return (sp.level or 1) < tonumber(lv) end

	local item = cond:match('^HasItem%("([^"]+)",Myself%)$')
	if item then
		for i = 1, #sp.items do
			if sp.items[i] == item then return true end
		end
		return false
	end

	local known = cond:match('^HaveKnownSpellRES%("([^"]+)"%)$')
	if known then
		for i = 1, #sp.known do
			if sp.known[i] == known then return true end
		end
		return false
	end

	if cond == "CheckStat(Myself,1,AURACLEANSING)" then return sp.aura == true end

	return false
end

EEex_GameObject_ApplyEffect = function(sp, args)
	calls[#calls + 1] = { op = args.effectID, res = args.res }
	return true
end

EEex_Sprite_AddLoadedListener = function(cb) loadedCb = cb end

Infinity_DisplayString = function() end

--------------------------------------------------
-- 载入真实模块
--------------------------------------------------

dofile(MOD_LUA)
C4EF_DEBUG = false   -- 模块里默认开着面包屑；单测静音

local function CountOp(op)
	local n = 0
	for i = 1, #calls do
		if calls[i].op == op then n = n + 1 end
	end
	return n
end

local function Given()
	local out = {}
	for i = 1, #calls do
		if calls[i].op == 122 then out[#out + 1] = calls[i].res end
	end
	table.sort(out)
	return out
end

local function Joined(t)
	return table.concat(t, ",")
end

local function Msgs()
	local out = {}
	for i = 1, #msgs do out[i] = tostring(msgs[i]) end
	return table.concat(out, ",")
end

local function Casts()
	return table.concat(casts, ",")
end

local function Reset()
	calls = {}
	msgs = {}
	casts = {}
end

--------------------------------------------------
-- 1. 光剑表自身
--------------------------------------------------

print("[1] 光剑表")
ok(#C4EF_SABRES == 32, "32 条光剑（" .. tostring(#C4EF_SABRES) .. "）")

local kitSet = {}
for i = 1, #C4EF_KITS do kitSet[C4EF_KITS[i]] = true end

local allKitOk = true
for i = 1, #C4EF_SABRES do
	local r = C4EF_SABRES[i]
	if not kitSet[r[2]] or not kitSet[r[3]] then allKitOk = false end
	if type(r[4]) ~= "number" or r[4] == 0 then allKitOk = false end
end
ok(allKitOk, "每条的 kit1/kit2 都在 C4EF_KITS 里、prof 非 0")

ok(#C4EF_Targets("JediB", 1) == 1 and C4EF_Targets("JediB", 1)[1] == "c4efJW1A",
	"JediB prof=1 -> 只发 c4efJW1A")
ok(#C4EF_Targets("JediB", 3) == 2, "JediB prof=3 -> C/D 两把（" ..
	tostring(#C4EF_Targets("JediB", 3)) .. "）")
ok(#C4EF_Targets("JediC", 11) == 1 and C4EF_Targets("JediC", 11)[1] == "c4efJW3A",
	"JediC prof=11 -> 只发 c4efJW3A")
ok(#C4EF_Targets("SithB", 13) == 2, "SithB prof=13 -> SW3C/SW3D 两把")
ok(#C4EF_Targets("JediA", 1) == 0, "学徒没有光剑（0 把）")
ok(#C4EF_Targets("JediB", 0) == 0, "prof=0 时不发剑")

--------------------------------------------------
-- 2. 老档：没有 c4EF_CurrentKit 也能自愈
--------------------------------------------------

print("[2] 老档自愈（c4EF_CurrentKit 缺失）")
Reset()
local sp = NewSprite({
	kit = "JediB", slot = 2, level = 5,
	vars = { ["c4EF_Weapon_Proficiency"] = 1 },   -- 老档：没有 CurrentKit / SaberKit
})
C4EFSYNC(nil, sp)

ok(sp.vars["c4EF_CurrentKit"] == 2, "CurrentKit 被补成 2（JediB）")
ok(sp.vars["c4EF_SaberKit"] == 2, "SaberKit=2")
ok(sp.vars["c4EF_SaberProf"] == 1, "SaberProf=1")
ok(CountOp(112) == 32 and CountOp(123) == 32,
	"剥 32 把（112=" .. CountOp(112) .. " 123=" .. CountOp(123) .. "）")
ok(Joined(Given()) == "c4efJW1A", "发回 c4efJW1A（" .. Joined(Given()) .. "）")
ok(Msgs() == "11", "首次同步给「获得」提示（" .. Msgs() .. "）")

--------------------------------------------------
-- 3. 探针优先于过期变量
--------------------------------------------------

print("[3] 探针优先于过期变量")
Reset()
local sp2 = NewSprite({
	kit = "JediC", slot = 3, level = 13,
	vars = { ["c4EF_CurrentKit"] = 5, ["c4EF_Weapon_Proficiency"] = 11 },  -- 变量谎称 SithA
})
C4EFSYNC(nil, sp2)
ok(sp2.vars["c4EF_CurrentKit"] == 3, "按真实 kit 改写成 3（不是 5）")
ok(Joined(Given()) == "c4efJW3A", "按 JediC+11 发 c4efJW3A（" .. Joined(Given()) .. "）")

--------------------------------------------------
-- 4. 非队友 / 非本宗派
--------------------------------------------------

print("[4] 不该动手的情况")
Reset()
local npc = NewSprite({ kit = "JediB", slot = -1, vars = { ["c4EF_Weapon_Proficiency"] = 1 } })
ok(C4EF_SyncSprite(npc) == false, "非队友返回 false")
ok(#calls == 0 and #msgs == 0, "非队友没有 applyEffect / 提示")

Reset()
local civ = NewSprite({ kit = nil, slot = 1, vars = { ["c4EF_Weapon_Proficiency"] = 1 } })
ok(C4EF_SyncSprite(civ) == false, "不是光剑宗派、也没带剑 -> false")
ok(#calls == 0, "没有 applyEffect")

--------------------------------------------------
-- 5. 增量：已同步不重复剥发；NeedSync 强制重来
--------------------------------------------------

print("[5] 增量与 NeedSync")
Reset()
local sp3 = NewSprite({
	kit = "JediB", slot = 1, level = 3,
	items = { "c4efJW1C", "c4efJW1D" },
	known = { "c4efJj20" },
	vars = {
		["c4EF_Weapon_Proficiency"] = 3,
		["c4EF_CurrentKit"] = 2,
		["c4EF_SaberKit"] = 2,
		["c4EF_SaberProf"] = 3,
		["c4EF_NeedSync"] = 0,
	},
})
ok(C4EF_SyncSprite(sp3) == true, "已同步的队友返回 true")
ok(#calls == 0 and #msgs == 0, "已同步时不剥不发、不提示")

sp3.vars["c4EF_NeedSync"] = 1
ok(C4EF_SyncSprite(sp3) == true, "NeedSync=1 时仍返回 true")
ok(CountOp(112) == 32, "NeedSync 触发一次完整剥离")
ok(sp3.vars["c4EF_NeedSync"] == 0, "NeedSync 被清 0")
ok(Joined(Given()) == "c4efJW1C,c4efJW1D", "按 prof=3 发 C/D（" .. Joined(Given()) .. "）")
ok(#msgs == 0, "剑没丢、也没拿错，所以不提示（" .. Msgs() .. "）")

--------------------------------------------------
-- 6. 丢了自动补回 + 拿错的提示
--------------------------------------------------

print("[6] 丢失补回 / 错误专攻 / 错误宗派")

-- 6a. 同宗派同专攻，剑被人拿走了 -> 补回 + 「不可丢弃」
Reset()
local drop = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = {},
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
ok(C4EF_SyncSprite(drop) == true, "剑丢了要判成需要修复")
ok(CountOp(122) == 1, "补回 1 把")
ok(Msgs() == "12", "给「不可丢弃」提示（" .. Msgs() .. "）")

-- 6b. 同宗派换专攻：旧剑收走 + 「错误专攻」，新剑发出
Reset()
local respec = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = { "c4efJW1C", "c4efJW1D", "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 3, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 3 },
})
C4EF_SyncSprite(respec)
ok(Joined(Given()) == "c4efJW1C,c4efJW1D", "改成 C/D（" .. Joined(Given()) .. "）")
ok(Msgs() == "13", "给「错误专攻」提示（" .. Msgs() .. "）")

-- 6c. 宗派对但拿了敌对宗派的剑 -> 「错误宗派」
Reset()
local stray = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = { "c4efJW1A", "c4efSW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
C4EF_SyncSprite(stray)
ok(Msgs() == "14", "给「错误宗派」提示（" .. Msgs() .. "）")
ok(Joined(Given()) == "c4efJW1A", "自己的剑保留（" .. Joined(Given()) .. "）")

--------------------------------------------------
-- 7. 换宗派 / 非光剑宗派带剑
--------------------------------------------------

print("[7] 换宗派不误报；非光剑宗派收剑")

Reset()
local sw = NewSprite({
	kit = "JediC", slot = 1, level = 13, items = { "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
C4EF_SyncSprite(sw)
ok(Joined(Given()) == "c4efJW2A", "换到 JediC 后发 JW2A（" .. Joined(Given()) .. "）")
ok(Msgs() == "11", "换宗派只报「获得」，不报错误宗派（" .. Msgs() .. "）")

Reset()
local noKit = NewSprite({
	kit = nil, slot = 1, level = 5, items = { "c4efSW1A" },
	vars = { ["c4EF_SaberKit"] = 2 },
})
ok(C4EF_SyncSprite(noKit) == true, "非光剑宗派带剑 -> 要动手")
ok(CountOp(112) == 32, "全部收走")
ok(noKit.vars["c4EF_SaberKit"] == 0, "SaberKit 归 0")
ok(Msgs() == "14", "绝地口径的「错误宗派」提示（" .. Msgs() .. "）")

Reset()
local noKitSith = NewSprite({
	kit = nil, slot = 1, level = 5, items = { "c4efSW1A" },
	vars = { ["c4EF_SaberKit"] = 5 },
})
C4EF_SyncSprite(noKitSith)
ok(Msgs() == "24", "西斯口径的提示按上一宗派选（" .. Msgs() .. "）")

--------------------------------------------------
-- 8. load 回调接线
--------------------------------------------------

print("[8] load 回调")
ok(type(loadedCb) == "function", "注册了 EEex_Sprite_AddLoadedListener")
Reset()
if loadedCb then loadedCb(npc) end
ok(#calls == 0 and #msgs == 0 and #casts == 0, "回调里非队友什么都不做")
Reset()
if loadedCb then loadedCb(sp3) end
ok(#calls == 0 and #casts == 0, "回调里已同步的队友也不动手")

--------------------------------------------------
-- 9. 剑式切换菜单
--------------------------------------------------

print("[9] 剑式切换菜单")

local function MenuCastFor(kit, level, known)
	Reset()
	local s = NewSprite({ kit = kit, slot = 1, level = level, known = known })
	C4EF_SyncStyleMenu(s)
	return Casts()
end

ok(MenuCastFor("JediA", 1) == "c4efJj1R", "JediA 1 级 -> 一型菜单")
ok(MenuCastFor("JediB", 2) == "c4efJj1R", "JediB 2 级 -> 一型菜单")
ok(MenuCastFor("JediB", 3) == "c4efJj2R", "JediB 3 级 -> 二型菜单")
ok(MenuCastFor("JediA", 8) == "c4efJj3R", "JediA 8 级 -> 三型菜单")
ok(MenuCastFor("JediB", 9) == "c4efJj4R", "JediB 9 级 -> 四型菜单")
ok(MenuCastFor("JediB", 13) == "c4efJj5R", "JediB 13 级 -> 五型菜单")
ok(MenuCastFor("JediB", 15) == "c4efJj6R", "JediB 15 级 -> 六型菜单")
ok(MenuCastFor("JediB", 30) == "c4efJj6R", "JediB 30 级仍是六型")
ok(MenuCastFor("JediC", 13) == "c4efJj7R", "JediC -> 七型菜单")
ok(MenuCastFor("JediD", 3) == "c4efJj7R", "JediD（低等级）也是七型菜单")
ok(MenuCastFor("JediB", 9, { "c4efJj40" }) == "", "菜单已经对了就不重复发")
ok(MenuCastFor("SithB", 20, { "c4efJj70" }) == "c4efJj0R", "西斯带着菜单 -> 清空")
ok(MenuCastFor("SithB", 20) == "", "西斯没有菜单 -> 什么都不做")
ok(MenuCastFor(nil, 9) == "", "不是剑式宗派 -> 不处理")

Reset()
ok(C4EF_SyncStyleMenu(NewSprite({ kit = "JediB", slot = -1, level = 9 })) == false,
	"非队友返回 false")
ok(#casts == 0, "非队友不施放")

--------------------------------------------------
-- 10. HLA 对账
--------------------------------------------------

print("[10] HLA 对账")

local function HLA(kit, known, vars, aura)
	Reset()
	local s = NewSprite({ kit = kit, slot = 1, level = 20, known = known, vars = vars or {}, aura = aura })
	C4EF_SyncHLA(s)
	return Casts()
end

ok(HLA("JediC", { "c4ef602" }) == "c4ef602Y", "大师学会 602 但没登记 -> 登记")
ok(HLA("JediC", {}, { ["c4EF_Learned_602"] = 1 }) == "c4ef602Z",
	"登记过但法术没了 -> 补发")
ok(HLA("JediC", { "c4ef602" }, { ["c4EF_Learned_602"] = 1 }) == "", "两样都对 -> 不动")
ok(HLA("JediC", { "c4ef606A" }) == "c4ef606Y", "606 的已知法术是 c4ef606A")
ok(HLA("JediC", { "c4ef707" }) == "", "绝地大师不处理 7xx")
ok(HLA("SithB", { "c4ef702" }) == "c4ef702Y", "西斯大君处理 7xx")
ok(HLA("SithB", { "c4ef602" }) == "", "西斯大君不处理 6xx")
ok(HLA("JediB", { "c4ef602" }) == "", "武士不处理 HLA")
ok(HLA("SithB", {}, { ["c4EF_Learned_706"] = 1 }, false) == "c4ef706Z",
	"登记过 706 但没有光环效果 -> 重新施放")
ok(HLA("SithB", {}, { ["c4EF_Learned_706"] = 1 }, true) == "",
	"光环效果还在 -> 不动 706")
ok(HLA("JediC", {}, { ["c4EF_Learned_706"] = 1 }, false) == "",
	"不是西斯大君 -> 不碰 706")

Reset()
ok(C4EF_SyncHLA(NewSprite({ kit = "SithB", slot = -1, known = { "c4ef702" } })) == false,
	"非队友返回 false")
ok(#casts == 0, "非队友不施放")

-- 换宗派的 402 回调必须顺手补 HLA（AddKit 会抹掉上一宗派的技能）
Reset()
local afterKit = NewSprite({
	kit = "JediD", slot = 1, level = 20, known = { "c4efJj70" },
	vars = { ["c4EF_Learned_604"] = 1 },
})
C4EFJJ(nil, afterKit)
ok(Casts() == "c4ef604Z", "换宗派后立刻补回被抹掉的 HLA（" .. Casts() .. "）")

--------------------------------------------------
-- 汇总
--------------------------------------------------

print("")
print(string.format("%d failure(s)", fails))
if fails > 0 then os.exit(1) end