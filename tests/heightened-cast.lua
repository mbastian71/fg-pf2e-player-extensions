-- Plain-Lua check of extensions/heightened-cast/scripts/heightened_cast.lua with a stub DB
-- and tiny stand-ins for the ruleset functions it wraps (not the ruleset code).
-- Usage: lua tests/heightened-cast.lua extensions/heightened-cast/scripts/heightened_cast.lua
local nFail = 0;
local function check(b, s) if b then print("ok   " .. s) else nFail = nFail + 1; print("FAIL " .. s) end end

-- Stub DB. FG relative paths: n leading dots = up n-1 levels.
local root = { name = "", kids = {}, order = {} };
local function newChild(p, n) local c = { name = n, kids = {}, order = {}, parent = p }; p.kids[n] = c; table.insert(p.order, n); return c; end
local function walk(node, sPath, bCreate)
	if node == nil then return nil end
	local sDots, sRest = string.match(sPath, "^(%.*)(.*)$");
	if #sDots > 1 then for _ = 1, #sDots - 1 do node = node.parent; if not node then return nil end end end
	if #sDots == 0 and node == nil then node = root end
	for sPart in string.gmatch(sRest, "[^%.]+") do
		local c = node.kids[sPart];
		if not c then if not bCreate then return nil end c = newChild(node, sPart) end
		node = c;
	end
	return node;
end
local function abs(sPath) return walk(root, sPath, false) end
local nIds = 0;
DB = {
	getChild = function(n, p) if type(n) == "string" then return abs(n) end return walk(n, p or "", false) end,
	findNode = function(p) return abs(p) end,
	getValue = function(n, p, d) if type(n) == "string" then n = abs(n); if type(p) ~= "string" then d = p; p = "" end end
		local c = walk(n, p or "", false); if c and c.value ~= nil then return c.value end return d end,
	setValue = function(n, p, t, v) walk(n, p, true).value = v end,
	getChildList = function(n, p) if type(n) == "string" then n = abs(n) else n = walk(n, p or "", false) end
		local a = {}; if n then for _, k in ipairs(n.order) do table.insert(a, n.kids[k]) end end return a end,
	getName = function(n) return n.name end,
	getType = function(n) return n.value ~= nil and "string" or "node" end,
	getPath = function(n) local a = {}; while n and n.parent do table.insert(a, 1, n.name); n = n.parent end return table.concat(a, ".") end,
	createChild = function(n, s) if s then return n.kids[s] or newChild(n, s) end nIds = nIds + 1; return newChild(n, string.format("id-9%04d", nIds)) end,
	getParent = function(n) return n and n.parent end,
	deleteNode = function(n) local p = n.parent; p.kids[n.name] = nil
		for i, k in ipairs(p.order) do if k == n.name then table.remove(p.order, i) break end end end,
	isOwner = function() return true end,
};
local function deepCopy(src, dst) dst.value = src.value
	for _, k in ipairs(src.order) do deepCopy(src.kids[k], dst.kids[k] or newChild(dst, k)) end end
DB.copyNode = function(src, dst) deepCopy(src, dst) end
local function set(sPath, v) walk(root, sPath, true).value = v end

-- Character: spontaneous Sorcerer with Force Barrage at rank 1 (1d4+1 force x oddsl) and an [SL] effect; a prepared Wizard.
local C = "charsheet.id-00001";
local S = C .. ".spellset.id-00001";
set(C .. ".name", "Alice");
set(S .. ".label", "Sorcerer"); set(S .. ".castertype", "spontaneous");
for r = 0, 10 do set(S .. ".levels.level" .. r .. ".level", r) end
set(S .. ".availablelevel8", 5);
local FB = S .. ".levels.level1.spells.id-00001";
set(FB .. ".name", "*(S) (B) Force Barrage"); set(FB .. ".level", 1);
set(FB .. ".actions.id-00001.type", "damage");
set(FB .. ".actions.id-00001.damagelist.id-00001.dice", { "d4" });
set(FB .. ".actions.id-00001.damagelist.id-00001.dicestat", "oddsl");
set(FB .. ".actions.id-00001.damagelist.id-00001.bonus", 1);
set(FB .. ".actions.id-00001.damagelist.id-00001.stat", "oddsl");
set(FB .. ".actions.id-00001.damagelist.id-00001.type", "force");
set(FB .. ".actions.id-00002.type", "effect");
set(FB .. ".actions.id-00002.label", "Test; TEMPHP: [SL]");
local FB3 = S .. ".levels.level3.spells.id-00001";   -- an old duplicate, must not be picked
set(FB3 .. ".name", "(S) Force Barrage"); set(FB3 .. ".level", 1);
local W = C .. ".spellset.id-00002";
set(W .. ".label", "Wizard Spellcasting"); set(W .. ".castertype", "");
set(W .. ".levels.level1.level", 1); set(W .. ".levels.level5.level", 5); set(W .. ".availablelevel5", 2);
set(W .. ".levels.level1.spells.id-00001.name", "Force Barrage"); set(W .. ".levels.level1.spells.id-00001.level", 1);

-- Ruleset stand-ins. Internal calls go through the table, as FG's script environment does.
SpellManager = {};
function SpellManager.getActionMod(rActor, nodeAction, sStat, nStatMax)
	local n = DB.getValue(nodeAction, ".....level", 1);
	if sStat == "oddsl" then n = math.floor((n + 1.5) / 2) elseif sStat == "evensl" then n = math.floor((n + 0.5) / 2) elseif sStat ~= "sl" then n = 0 end
	return n;
end
function SpellManager.getActionDamage(rActor, nodeAction)
	local a = {};
	for _, v in ipairs(DB.getChildList(nodeAction, "damagelist")) do
		local d = {}; local m = math.max(SpellManager.getActionMod(rActor, nodeAction, DB.getValue(v, "dicestat", ""), 0), 1);
		for _ = 1, m do for _, x in ipairs(DB.getValue(v, "dice", {})) do table.insert(d, x) end end
		local mod = DB.getValue(v, "bonus", 0); local st = DB.getValue(v, "stat", "");
		if st ~= "" then mod = mod + SpellManager.getActionMod(rActor, nodeAction, st, 0) end
		table.insert(a, { dice = d, modifier = mod, dmgtype = DB.getValue(v, "type", "") });
	end
	return a;
end
function SpellManager.getActionHeal() return {} end
function SpellManager.getSpellAction(rActor, nodeAction) return { label = DB.getValue(nodeAction, "...name", ""), type = DB.getValue(nodeAction, "type", "") } end
function SpellManager.resetSpells(nodeCaster)
	for _, c in ipairs(DB.getChildList(nodeCaster, "spellset")) do for _, l in ipairs(DB.getChildList(c, "levels")) do
		for _, s in ipairs(DB.getChildList(l, "spells")) do DB.setValue(s, "cast", "number", 0) end end end
end
function SpellManager.updateSpellClassCounts(nodeClass)
	for _, l in ipairs(DB.getChildList(nodeClass, "levels")) do local t, tp = 0, 0
		for _, s in ipairs(DB.getChildList(l, "spells")) do t = t + DB.getValue(s, "cast", 0); tp = tp + DB.getValue(s, "prepared", 0) end
		DB.setValue(l, "totalcast", "number", t); DB.setValue(l, "totalprepared", "number", tp) end
end
function SpellManager.resetPrepared(nodeCaster)
	for _, c in ipairs(DB.getChildList(nodeCaster, "spellset")) do for _, l in ipairs(DB.getChildList(c, "levels")) do
		for _, s in ipairs(DB.getChildList(l, "spells")) do DB.setValue(s, "prepared", "number", 0) end end end
end
EffectManagerPFRPG2 = { evalAbilityHelper = function(rActor, s, nodeAction) return DB.getValue(nodeAction, ".....level", 1), "" end };

local aChat, aSys = {}, {};
ChatManager = { SystemMessage = function(s) table.insert(aSys, s) end, Message = function(s) table.insert(aChat, s) end };
ActorManager = { resolveActor = function(n) return { node = n } end, isPC = function() return true end, getCreatureNode = function(r) return r.node end };
Session = { IsHost = false };
User = { getCurrentIdentity = function() return "id-00001" end };
CombatManager = { getActiveCT = function() return nil end };
Debug = { console = print };
local sOpened;
Interface = { openWindow = function(s) sOpened = s end, findWindow = function() return nil end };
local fSlash;
Comm = { registerSlashHandler = function(_, f) fSlash = f end };

setmetatable, getmetatable, rawset, rawget = nil, nil, nil, nil; -- FG scripts lack these (console.log 2026-12-21)
dofile(arg[1]);
-- Leftovers of v0.1-v0.3 on the sheet: a marker and an override; the host cleans them on load.
set(S .. ".levels.level7.spells.id-00009.name", "~ Heightened slot (rank 7)");
set(S .. ".levels.level7.spells.id-00009.hc_marker", 1);
set(FB .. ".hc_rank", 8);
Session.IsHost = true; onInit(); Session.IsHost = false;
check(#DB.getChildList(S .. ".levels.level7.spells") == 1 and DB.getValue(FB .. ".hc_rank", 0) == 8 and DB.getValue(C .. ".hc_enabled", -1) == -1, "off by default: host load touches nothing");
set(C .. ".hc_enabled", 1);
onClose(); Session.IsHost = true; onInit(); Session.IsHost = false;
check(#DB.getChildList(S .. ".levels.level7.spells") == 0 and DB.getValue(FB .. ".hc_rank", 0) == 0, "switched on: host load removes old markers and overrides");
DB.deleteNode(DB.findNode(C .. ".hc_enabled"));
local function last() return aSys[#aSys] or "" end
local function copiesIn(sList) local a = {}; for _, x in ipairs(DB.getChildList(sList)) do if DB.getValue(x, "hc_copy", 0) == 1 then table.insert(a, x) end end return a end
local function dmgOf(sPath) local c = SpellManager.getActionDamage(nil, DB.findNode(sPath))[1]; return #c.dice, c.modifier end

local nD, nM = dmgOf(FB .. ".actions.id-00001"); check(nD == 1 and nM == 2, "original: 1d4+2 at rank 1");

-- Opt-in: nothing shows on a character that hasn't switched Heightened Cast on
check(not isEnabled(DB.findNode(C)) and not canBeSignature(DB.findNode(FB)) and not showButton(DB.findNode(S)), "not switched on: no checkbox, no header button");
fSlash("hc", "on");
check(isEnabled(DB.findNode(C)) and showButton(DB.findNode(S)) and string.find(last(), "reopen") == nil and string.find(last(), "arrow buttons", 1, true) ~= nil, "/hc on (live, no reopen hint): " .. last());
check(not showButton(DB.findNode(C .. ".spellset.nonexistent")), "showButton nil-safe");
fSlash("hc", "off");
check(not isEnabled(DB.findNode(C)) and DB.getValue(C .. ".hc_enabled", -1) == 0, "/hc off");
check(string.find(last(), "kept but hidden", 1, true) ~= nil and string.find(last(), "/hc on", 1, true) ~= nil and string.find(last(), "reopen") == nil, "/hc off says the data is kept and hidden: " .. last());
-- Switched off: commands, window preview and drop refuse, write nothing, and don't switch it on again
fSlash("hc", "8 force barrage");
check(string.find(last(), "is off for Alice", 1, true) ~= nil and DB.getChild(S .. ".hc_levels") == nil and not isEnabled(DB.findNode(C)), "off: cast refused, nothing written: " .. last());
fSlash("hc", "signatures");
check(DB.getValue(FB .. ".hc_signature", 0) == 0 and string.find(last(), "is off", 1, true) ~= nil and not isEnabled(DB.findNode(C)), "off: /hc signatures refused, not switched on");
fSlash("hc", "prepare 5 Force Barrage @wizard");
check(#DB.getChildList(W .. ".levels.level5.spells") == 0 and string.find(last(), "is off", 1, true) ~= nil, "off: prepare refused");
fSlash("hc", "siglimit 3 2"); check(string.find(last(), "is off", 1, true) ~= nil, "off: /hc siglimit refused");
check(getPreviewCopy(FB, 8) == nil and DB.getChild(S .. ".hc_levels") == nil, "off: window preview makes no copy");
check(castFromWindow(FB, 8) == false, "off: window cast refused");
sOpened = nil; fSlash("hc", ""); check(not isEnabled(DB.findNode(C)) and string.find(last(), "is off", 1, true) ~= nil and sOpened == nil, "off: /hc doesn't switch it on and opens no window");
fSlash("hc", "on");

-- Signature spells: refused until marked; /hc signatures marks the "(S)" entries
fSlash("hc", "8 force barrage");
check(string.find(last(), "not a signature spell") ~= nil and #copiesIn(S .. ".levels.level8.spells") == 0, "non-signature spontaneous spell refused: " .. last());
fSlash("hc", "signatures");
check(DB.getValue(FB .. ".hc_signature", 0) == 1 and DB.getValue(FB3 .. ".hc_signature", 0) == 1, "/hc signatures ticks both (S) entries: " .. last());
check(DB.getValue(FB .. ".name", "") == "*(B) Force Barrage" and DB.getValue(FB3 .. ".name", "") == "Force Barrage", "and removes (S) from the names, other marks stay");
check(DB.getValue(W .. ".levels.level1.spells.id-00001.hc_signature", 0) == 0, "prepared class entries are not marked");
fSlash("hc", "signatures"); check(string.find(last(), "no spontaneous spells with the %(S%) prefix") ~= nil, "second run: nothing left: " .. last());
local aSig = getSignatureSpells(C);
check(#aSig == 1 and aSig[1].sPath == FB and aSig[1].sClass == "Sorcerer" and aSig[1].nRank == 1, "signature list: Force Barrage once (lowest rank): " .. (aSig[1] and aSig[1].sName or "none"));
check(canBeSignature(DB.findNode(FB)) and not canBeSignature(DB.findNode(W .. ".levels.level1.spells.id-00001")), "checkbox only on spontaneous originals");
check(#getSignatureSpells("charsheet.nobody") == 0, "unknown character: empty list");

-- Chat: spontaneous cast: hidden copy at rank 8, slot counted by the rank counter
local L8 = S .. ".levels.level8";
fSlash("hc", "8 force barrage");
local c8 = copiesIn(S .. ".hc_levels.level8.spells")[1];
check(c8 ~= nil and #copiesIn(L8 .. ".spells") == 0, "/hc 8 creates a hidden copy, nothing in the sheet list: " .. last());
check(c8 and DB.getValue(c8, "name", "") == "*(B) Force Barrage (Rank 8)" and DB.getValue(c8, "hc_casts", 0) == 1
	and DB.getValue(c8, "hc_kind", "") == "window" and DB.getValue(c8, "hc_source", "") == FB, "copy: real name + (Rank 8), one cast, kind window, points to the original");
check(DB.getValue(L8 .. ".hc_cast", 0) == 1 and DB.getValue(L8 .. ".hc_castlog", "") == DB.getPath(c8), "rank counter 1, log holds the copy");
check(string.find(getHeightenedTooltip(DB.findNode(L8)), "Force Barrage (Rank 8)", 1, true) ~= nil, "header tooltip names the cast");
check(#copiesIn(S .. ".hc_levels.level3.spells") == 0 and DB.getValue(c8, "hc_source", "") == FB, "found the rank-1 original, not the old rank-3 duplicate");
nD, nM = dmgOf(DB.getPath(c8) .. ".actions.id-00001"); check(nD == 4 and nM == 5, "copy rolls rank 8 natively: 4d4+5");
nD = dmgOf(FB .. ".actions.id-00001"); check(nD == 1, "original unchanged");
check(EffectManagerPFRPG2.evalAbilityHelper(nil, "[SL]", DB.getChild(c8, "actions.id-00002")) == 8, "[SL] in the copy's effect = 8 (ruleset reads the list rank)");
check(string.find(last(), "4d4%+5 force") ~= nil and string.find(last(), "found in") ~= nil, "chat preview and class note: " .. last());
check(aChat[#aChat] == "*(B) Force Barrage [HEIGHTENED TO RANK 8]", "public announce");
check(DB.getValue(L8 .. ".totalcast", 0) == 1, "wrapper adds the counter to the ruleset's totalcast");
SpellManager.updateSpellClassCounts(DB.findNode(S)); check(DB.getValue(L8 .. ".totalcast", 0) == 1, "recount keeps it (no double count)");
for _ = 1, 4 do fSlash("hc", "8 Force Barrage") end
check(DB.getValue(c8, "hc_casts", 0) == 5 and DB.getValue(L8 .. ".hc_cast", 0) == 5 and #copiesIn(S .. ".hc_levels.level8.spells") == 1, "five casts: counter 5, same copy");
fSlash("hc", "8 Force Barrage");
check(string.find(last(), "already used") ~= nil and DB.getValue(L8 .. ".hc_cast", 0) == 5, "sixth refused: " .. last());
check(undoHeightenedCast(DB.findNode(L8)) and DB.getValue(L8 .. ".hc_cast", 0) == 4 and DB.getValue(L8 .. ".totalcast", 0) == 4
	and DB.getValue(c8, "hc_casts", 0) == 4, "header click undoes one");
fSlash("hc", "8 Force Barrage"); check(DB.getValue(L8 .. ".hc_cast", 0) == 5, "and the slot can be used again");
fSlash("hc", "1 Force Barrage"); check(string.find(last(), "already in the rank%-1") ~= nil, "own rank: cast it from the sheet");
fSlash("hc", "0 Force Barrage"); check(string.find(last(), "rank must be") ~= nil, "rank 0 refused");
fSlash("hc", "4 Force Barrage"); check(string.find(last(), "no rank%-4 slots") ~= nil, "rank without slots refused: " .. last());
fSlash("hc", "prepare 8 Force Barrage"); check(string.find(last(), "spontaneously") ~= nil, "prepare on a spontaneous class refused");

-- Chat: prepared class
fSlash("hc", "5 Force Barrage @wizard"); check(string.find(last(), "not prepared at rank 5") ~= nil, "prepared: cast before preparing refused: " .. last());
fSlash("hc", "prepare 5 Force Barrage @wizard");
local w5 = copiesIn(W .. ".levels.level5.spells")[1];
check(w5 and DB.getValue(w5, "prepared", 0) == 1 and DB.getValue(w5, "hc_kind", "") == "prepare", "/hc prepare creates a prepared copy: " .. last());
fSlash("hc", "prepare 5 Force Barrage @wizard"); check(DB.getValue(w5, "prepared", 0) == 2, "prepare again: count 2");
fSlash("hc", "prepare 5 Force Barrage @wizard"); check(string.find(last(), "already prepared") ~= nil, "third refused (2 slots)");
fSlash("hc", "5 Force Barrage @wizard"); check(DB.getValue(w5, "cast", 0) == 1, "cast ticks the prepared copy");
check(string.find(last(), "WARNING: none") ~= nil, "warns when actions don't scale (the Wizard entry has none)");
fSlash("hc", "5 Force Barrage @wizard"); fSlash("hc", "5 Force Barrage @wizard");
check(string.find(last(), "used up") ~= nil and DB.getValue(w5, "cast", 0) == 2, "third cast refused: used up");
fSlash("hc", "list"); check(string.find(last(), "prepared 2, cast 2") ~= nil, "list: " .. last());

-- Overnight rest: cast copies go, prepared copies stay while prepared
SpellManager.resetSpells(DB.findNode(C));
check(DB.getChild(S .. ".hc_levels") == nil and DB.getValue(L8 .. ".hc_cast", 0) == 0 and (DB.getValue(L8 .. ".hc_castlog") or "") == ""
	and DB.getValue(L8 .. ".totalcast", 0) == 0, "rest clears hidden copies and the counter");
check(#copiesIn(W .. ".levels.level5.spells") == 1 and DB.getValue(w5, "cast", 0) == 0, "rest keeps the prepared copy and resets its casts");
SpellManager.resetPrepared(DB.findNode(C));
check(#copiesIn(W .. ".levels.level5.spells") == 0, "reset prepared removes prepared copies");
fSlash("hc", "prepare 5 Force Barrage @wizard"); w5 = copiesIn(W .. ".levels.level5.spells")[1];
DB.setValue(w5, "prepared", "number", 0); SpellManager.resetSpells(DB.findNode(C));
check(#copiesIn(W .. ".levels.level5.spells") == 0, "rest removes a copy that is no longer prepared");

-- Window
fSlash("hc", ""); check(sOpened == "heightened_cast", "/hc opens the window");
local function drag(sType, node) return { isType = function(t) return t == sType end, getDatabaseNode = function() return node end,
	getShortcutData = function() return "spelldesc", node and DB.getPath(node) or "" end } end
local nodeFB = DB.findNode(FB);
check(getDroppedSpell(drag("spellmove", nodeFB)) == nodeFB, "window accepts a spell dragged from the sheet");
set("reference.spells.id-00001.name", "Fireball");
check(getDroppedSpell(drag("shortcut", DB.findNode("reference.spells.id-00001"))) == nil, "library spell refused");
local t = getSpellInfo(FB);
check(t.nBase == 1 and t.nListRank == 1 and t.bSpontaneous and t.sChar == "Alice", "info: rank 1 in the rank-1 list, spontaneous, Alice");
set(S .. ".availablelevel6", 1);
local bOk, sMsg = castFromWindow(FB, 6);
local c6 = copiesIn(S .. ".hc_levels.level6.spells")[1];
check(bOk and c6 and DB.getValue(S .. ".levels.level6.hc_cast", 0) == 1, "window cast: rank-6 slot spent: " .. sMsg);
check(string.find(sMsg, "^Rank%-6 slot spent") ~= nil, "window message: " .. sMsg);
-- window Undo button: takes back this spell's cast at this rank, slot free again
check(getWindowCastCount(FB, 6) == 1 and getWindowCastCount(FB, 5) == 0, "undo button: 1 cast at rank 6, none at 5");
bOk, sMsg = undoFromWindow(FB, 6);
check(bOk and DB.getValue(S .. ".levels.level6.hc_cast", 0) == 0 and DB.getValue(S .. ".levels.level6.hc_castlog", "") == ""
	and getWindowCastCount(FB, 6) == 0, "window undo frees the slot: " .. sMsg);
bOk, sMsg = undoFromWindow(FB, 6); check(not bOk and string.find(sMsg, "^Nothing to undo") ~= nil, "second undo: " .. sMsg);
bOk, sMsg = castFromWindow(FB, 6); check(bOk and DB.getValue(S .. ".levels.level6.hc_cast", 0) == 1, "cast again after undo: " .. sMsg);
check(getDroppedSpell(drag("spellmove", c6)) == nil, "a hidden copy is not a sheet entry");
check(not canBeSignature(c6), "no checkbox on a copy");
local wOpen = {}; wOpen.setCharacter = function(sPath) wOpen.sChar = sPath end;
Interface.openWindow = function() return wOpen end;
openWindow(DB.findNode(S)); check(wOpen.sChar == C, "the class header button opens the window for its character");
bOk, sMsg = prepareFromWindow(W .. ".levels.level1.spells.id-00001", 5);
check(bOk and #copiesIn(W .. ".levels.level5.spells") == 1, "window prepare: " .. sMsg);
bOk, sMsg = castFromWindow(FB, 6); check(not bOk and string.find(sMsg, "^Not cast") ~= nil, "window message capitalised: " .. sMsg);

-- v0.6/0.7: chat cast opens the window; preview spends nothing; hidden copy reused
set(S .. ".levels.level7.spells.id-00010.name", "Alpha Spell"); set(S .. ".levels.level7.spells.id-00010.level", 7);
set(S .. ".availablelevel7", 2);
local aOpenedSpell = {};
wOpen.showSpell = function(sPath, nRank) aOpenedSpell = { sPath, nRank } end;
fSlash("hc", "7 Force Barrage");
local hid7 = copiesIn(S .. ".hc_levels.level7.spells")[1];
check(hid7 and DB.getValue(hid7, "hc_kind", "") == "window" and DB.getValue(hid7, "cast", 0) == 0, "hidden copy in hc_levels.level7: " .. last());
check(#copiesIn(S .. ".levels.level7.spells") == 0 and DB.getValue(S .. ".levels.level7.spells.id-00010.cast", 0) == 0, "no visible copy, no other spell ticked");
check(DB.getValue(S .. ".levels.level7.totalcast", 0) == 1, "ruleset total includes the counter");
nD, nM = dmgOf(DB.getPath(hid7) .. ".actions.id-00001"); check(nD == 4 and nM == 5, "hidden copy rolls at rank 7 (same depth as levels): 4d4+5");
check(aOpenedSpell[1] == FB and aOpenedSpell[2] == 7, "chat cast opens the window on the spell at rank 7");
local sP7, sSt7 = getPreviewCopy(FB, 7);
check(sP7 == DB.getPath(hid7) and string.find(sSt7, "Cast 1x") ~= nil, "preview at 7 shows the cast hidden copy: " .. sSt7);
local nTot8 = DB.getValue(S .. ".levels.level8.totalcast", 0);
local sP8, sSt8 = getPreviewCopy(FB, 8);
check(sP8 and string.find(sP8, "hc_levels.level8", 1, true) and string.find(sSt8, "PREVIEW: no slot spent") ~= nil, "preview at 8 makes a hidden copy, spends nothing: " .. sSt8);
check(DB.getValue(S .. ".levels.level8.totalcast", 0) == nTot8 and DB.getValue(S .. ".levels.level8.hc_cast", 0) == 0, "preview leaves slot counts alone");
nD, nM = dmgOf(sP8 .. ".actions.id-00001"); check(nD == 4 and nM == 5, "preview copy rolls at rank 8");
fSlash("hc", "7 Force Barrage");
check(#copiesIn(S .. ".hc_levels.level7.spells") == 1 and DB.getValue(S .. ".levels.level7.hc_cast", 0) == 2, "second cast reuses the hidden copy");
fSlash("hc", "7 Force Barrage"); check(string.find(last(), "already used") ~= nil, "third refused (2 slots)");
DB.setValue(DB.findNode(S .. ".levels.level7.spells.id-00010"), "cast", "number", 1); SpellManager.updateSpellClassCounts(DB.findNode(S));
check(DB.getValue(S .. ".levels.level7.totalcast", 0) == 3, "pip ticks and heightened casts add up");
fSlash("hc", "list");
check(string.find(last(), "rank 7 [Sorcerer] ^2: *(B) Force Barrage (Rank 7), *(B) Force Barrage (Rank 7)", 1, true) ~= nil
	and string.find(last(), "(Rank 5) [Wizard Spellcasting] prepared 1", 1, true) ~= nil, "/hc list shows rank counters and prepared copies: " .. last());
local aRows = getSignatureSpells(C);
local bSorted = true; for i = 2, #aRows do if aRows[i].nRank < aRows[i - 1].nRank then bSorted = false end end
check(bSorted, "list sorted by rank");
local bPrepRow = false; for _, r in ipairs(aRows) do if r.nPick == 5 and string.find(r.sClass, "Wizard", 1, true) then bPrepRow = true end end
check(bPrepRow, "prepared heightened copy listed with its rank preselected");
local nRest = { list = 0, ready = 0 };
Interface.findWindow = function() return { getCharacter = function() return C end,
	refreshList = function() nRest.list = nRest.list + 1 end, updateReady = function() nRest.ready = nRest.ready + 1 end } end;
SpellManager.resetSpells(DB.findNode(C));
check(DB.getChild(S .. ".hc_levels") == nil, "rest removes the hidden list");
check(nRest.list == 1 and nRest.ready == 1, "rest refreshes the open window's list and ready panel");
Interface.findWindow = function() return nil end;
check(select(2, getPreviewCopy(FB, 7)) == "PREVIEW: no slot spent. Press Cast to spend a rank-7 slot.", "after rest: a fresh preview, nothing cast");
local _, sStW = getPreviewCopy(W .. ".levels.level1.spells.id-00001", 5);
check(string.find(sStW, "Prepared 1x") ~= nil, "prepared class: preview shows the prepared copy: " .. sStW);

-- Review fixes
check(DB.getValue(c6, "hc_signature", 1) == 0, "copy does not inherit the signature tick");
local aR = getSpellInfo(FB).aRanks;
check(#aR == 3 and aR[1] == 6 and aR[2] == 7 and aR[3] == 8, "window ranks: only ranks with slots, not the entry's own list (6, 7, 8)");
set(W .. ".levels.level5.spells.id-00002.name", "Big Spell"); set(W .. ".levels.level5.spells.id-00002.level", 7);
local _, sErrBig = getDroppedSpell(drag("spellmove", DB.findNode(W .. ".levels.level5.spells.id-00002")));
check(sErrBig and string.find(sErrBig, "no slots at another rank") ~= nil, "spell above the highest slot rank refused at drop: " .. tostring(sErrBig));
set("npc.id-00001.spellset.id-00001.levels.level1.spells.id-00001.name", "Fear");
check(getDroppedSpell(drag("spellmove", DB.findNode("npc.id-00001.spellset.id-00001.levels.level1.spells.id-00001"))) == nil, "NPC spell refused at drop");
-- signature ticked on another entry of the same spell (rank-3 list) counts for the chat cast of the rank-1 entry
local H1, H3 = S .. ".levels.level1.spells.id-00002", S .. ".levels.level3.spells.id-00002";
set(H1 .. ".name", "Heal"); set(H1 .. ".level", 1); set(H3 .. ".name", "Heal"); set(H3 .. ".level", 1); set(H3 .. ".hc_signature", 1);
fSlash("hc", "8 Heal");
local h8;
for _, x in ipairs(copiesIn(S .. ".hc_levels.level8.spells")) do if DB.getValue(x, "hc_source", "") == H1 then h8 = x end end
check(h8 ~= nil, "chat cast allowed when another entry of the spell is ticked: " .. last());
-- a copy whose original path now holds a different spell is not reused, and not resolved on drag
set(H1 .. ".name", "Other Spell"); set(H1 .. ".hc_signature", 1);
local nBefore = #copiesIn(S .. ".hc_levels.level8.spells");
bOk = castFromWindow(H1, 8);
check(bOk and #copiesIn(S .. ".hc_levels.level8.spells") == nBefore + 1 and DB.getValue(h8, "hc_casts", 0) == 1,
	"stale copy not reused; a new hidden copy is made");
-- /hc signatures: (S) after another prefix; refreshes the open window of that character only
set(S .. ".levels.level1.spells.id-00003.name", "(B) (S) Shield"); set(S .. ".levels.level1.spells.id-00003.level", 1);
local nRefresh = 0;
Interface.findWindow = function() return { getCharacter = function() return C end, refreshList = function() nRefresh = nRefresh + 1 end } end;
fSlash("hc", "signatures");
check(DB.getValue(S .. ".levels.level1.spells.id-00003.hc_signature", 0) == 1 and nRefresh == 1, "/hc signatures: '(B) (S)' marked, window refreshed: " .. last());
check(DB.getValue(S .. ".levels.level1.spells.id-00003.name", "") == "(B) Shield", "'(B) (S) Shield' renamed to '(B) Shield'");
refreshWindow(DB.findNode(FB)); check(nRefresh == 2, "checkbox change refreshes the window of that character");
set("charsheet.id-00002.spellset.id-00001.levels.level1.spells.id-00001.name", "X");
refreshWindow(DB.findNode("charsheet.id-00002.spellset.id-00001.levels.level1.spells.id-00001")); check(nRefresh == 2, "other character: no refresh");
-- two classes with the same label are listed separately
local S2 = C .. ".spellset.id-00003";
set(S2 .. ".label", "Sorcerer"); set(S2 .. ".castertype", "spontaneous"); set(S2 .. ".availablelevel1", 1);
set(S2 .. ".levels.level1.level", 1); set(S2 .. ".levels.level1.spells.id-00001.name", "Force Barrage");
set(S2 .. ".levels.level1.spells.id-00001.level", 1); set(S2 .. ".levels.level1.spells.id-00001.hc_signature", 1);
local nFB = 0; for _, r in ipairs(getSignatureSpells(C)) do if r.sClass == "Sorcerer" and string.find(r.sName, "Force Barrage", 1, true) then nFB = nFB + 1 end end
check(nFB == 2, "same spell in two classes with the same label: two rows");
nFB = 0; for _, r in ipairs(getSignatureSpells(C, S2)) do nFB = nFB + 1; check(r.sClassPath == nil or r.sClassPath == S2, "class filter row") end
check(nFB == 1, "window opened from one class header lists only that class: " .. nFB);
check(string.find(getNoSpellsText(DB.findNode(W)), "prepare it", 1, true) ~= nil, "empty text for a prepared class");
-- Halcyon Speaker and innate classes: no button, no signature box, not listed, cast refused
local SH = C .. ".spellset.id-00004";
set(SH .. ".label", "Halcyon Speaker"); set(SH .. ".castertype", "spontaneous"); set(SH .. ".availablelevel1", 2); set(SH .. ".availablelevel2", 2);
set(SH .. ".levels.level1.level", 1); set(SH .. ".levels.level1.spells.id-00001.name", "Soft Mend");
set(SH .. ".levels.level1.spells.id-00001.level", 1); set(SH .. ".levels.level1.spells.id-00001.hc_signature", 1);
local SI = C .. ".spellset.id-00005";
set(SI .. ".label", "Occult Innate Spells"); set(SI .. ".castertype", ""); set(SI .. ".availablelevel2", 1);
check(not showButton(DB.findNode(SH)) and not showButton(DB.findNode(SI)) and showButton(DB.findNode(S)), "no button on Halcyon / innate classes");
check(not canBeSignature(DB.findNode(SH .. ".levels.level1.spells.id-00001")), "no signature box on a Halcyon spell");
local bHal = false; for _, r in ipairs(getSignatureSpells(C)) do if string.find(r.sName, "Soft Mend", 1, true) then bHal = true end end
check(not bHal, "Halcyon spell not listed even if ticked");
bOk, sMsg = castFromWindow(SH .. ".levels.level1.spells.id-00001", 2);
check(not bOk and string.find(sMsg or "", "no signature", 1, true) ~= nil, "Halcyon heightened cast refused: " .. tostring(sMsg));
set(SI .. ".label", "Oatia Skysage"); set(SI .. ".castertype", "spontaneous");
check(not showButton(DB.findNode(SI)), "no button on Oatia Skysage");
set(SI .. ".label", "Bard Spellcasting");
check(showButton(DB.findNode(SI)), "archetype Bard Spellcasting keeps the button");
-- Archetype signature total: Bard Dedication only -> 0; basic (level 6+) -> 1; + expert -> 2
set(SI .. ".availablelevel1", 1); set(SI .. ".availablelevel2", 1);
set(SI .. ".levels.level1.level", 1); set(SI .. ".levels.level2.level", 2);
local BA = SI .. ".levels.level1.spells.id-00001"; set(BA .. ".name", "Bard One"); set(BA .. ".level", 1);
local BB = SI .. ".levels.level2.spells.id-00001"; set(BB .. ".name", "Bard Two"); set(BB .. ".level", 2);
set(C .. ".featlist.id-00091.name", "Bard Dedication"); set(C .. ".level", 16);
check(getArchetypeSignatureTotal(DB.findNode(SI)) == 0, "Bard Dedication only: 0 signature spells");
toggleSignature(DB.findNode(BA), 1);
check(DB.getValue(BA .. ".hc_signature", 0) == 0 and string.find(last(), "no signature spells yet", 1, true) ~= nil, "tick refused without basic feat: " .. last());
set(C .. ".featlist.id-00092.name", "Basic Bard Spellcasting");
check(getArchetypeSignatureTotal(DB.findNode(SI)) == 1, "basic feat at level 16: 1");
toggleSignature(DB.findNode(BA), 1);
check(DB.getValue(BA .. ".hc_signature", 0) == 1, "first archetype signature ticked");
toggleSignature(DB.findNode(BB), 1);
check(DB.getValue(BB .. ".hc_signature", 0) == 0 and string.find(last(), "1 signature spell in total", 1, true) ~= nil, "second (other rank) refused: total 1: " .. last());
set(C .. ".featlist.id-00093.name", "Expert Bard Spellcasting");
toggleSignature(DB.findNode(BB), 1);
check(DB.getValue(BB .. ".hc_signature", 0) == 1, "expert feat: second allowed");
set(C .. ".level", 5); set(C .. ".featlist.id-00093.name", "x");
check(getArchetypeSignatureTotal(DB.findNode(SI)) == 0, "basic feat below level 6: 0");
set(C .. ".level", 16);
check(getArchetypeSignatureTotal(DB.findNode(S)) == nil, "class's own repertoire (Sorcerer): per rank");
fSlash("hc", "siglimit total 3 @bard");
check(getArchetypeSignatureTotal(DB.findNode(SI)) == 3, "/hc siglimit total 3 @bard overrides: " .. last());
set(SI .. ".hc_signaturetotal", 0);
for _, k in ipairs({ "id-00091", "id-00092", "id-00093" }) do DB.deleteNode(DB.findNode(C .. ".featlist." .. k)) end
DB.deleteNode(DB.findNode(SH)); DB.deleteNode(DB.findNode(SI));
-- clients can't cast on a sheet they don't own
DB.isOwner = function() return false end;
bOk, sMsg = castFromWindow(FB, 8); check(not bOk and string.find(sMsg, "not on your character") ~= nil, "client: not owner refused: " .. sMsg);
DB.isOwner = function() return true end;
-- host without an active PC: message without "that spell" for commands without a spell
Session.IsHost = true; fSlash("hc", "list"); Session.IsHost = false;
check(last() == "Heightened Cast: GM: make the PC the active combatant (several or no PCs have a spell class Heightened Cast works on).", "host message for /hc list: " .. last());

-- Ready panel: empty attack part of a cast row hidden, save button moved next to "Cast"
local function ctl(v) local c = { v = v, vis = true }; c.getValue = function() return c.v end; c.setVisible = function(b) c.vis = b end
	c.setAnchor = function(e, t, te, r, o) c.anchor = { e, t, te, r, o } end; return c end
local wRow = { attackview = ctl(""), attackbutton = ctl(), attackviewlabel = ctl(), saveview = ctl("Reflex (DC 25)"),
	savebutton = ctl(), saveviewlabel = ctl(), castlabel = ctl("Cast") };
compactActionRow(wRow);
check(not wRow.attackbutton.vis and not wRow.attackview.vis and wRow.savebutton.vis and wRow.savebutton.anchor[2] == "castlabel",
	"no attack: attack part hidden, save next to Cast");
wRow.attackview.v = "+15"; wRow.saveview.v = ""; compactActionRow(wRow);
check(wRow.attackview.vis and not wRow.saveview.vis and wRow.savebutton.anchor[2] == "attackview", "attack only: save part hidden, anchor restored");
compactActionRow({ damageview = ctl("6d6") }); check(true, "non-cast rows are left alone");
-- Signature limit: one per rank list by default, overrides per rank or class-wide
local SL = C .. ".spellset.id-00004";
set(SL .. ".label", "Oracle"); set(SL .. ".castertype", "spontaneous"); set(SL .. ".availablelevel3", 3);
set(SL .. ".levels.level3.level", 3);
local A3, B3 = SL .. ".levels.level3.spells.id-00001", SL .. ".levels.level3.spells.id-00002";
set(A3 .. ".name", "Fireball"); set(A3 .. ".level", 3); set(B3 .. ".name", "Slow"); set(B3 .. ".level", 3);
set(A3 .. ".hc_signature", 1);
check(checkSignatureLimit(DB.findNode(A3)) == true, "first signature in rank 3: allowed");
set(B3 .. ".hc_signature", 1);
local bLim, sLim = checkSignatureLimit(DB.findNode(B3));
check(bLim == false and string.find(sLim, "already has a signature spell (Fireball)", 1, true) and string.find(sLim, "/hc siglimit 3 2 @Oracle", 1, true),
	"second in rank 3 refused: " .. tostring(sLim));
setSignatureLimit(DB.findNode(SL), 3, 2);
check(getSignatureLimit(DB.findNode(SL), 3) == 2 and checkSignatureLimit(DB.findNode(B3)) == true, "per-rank override 2: allowed");
setSignatureLimit(DB.findNode(SL), 3, 0); setSignatureLimit(DB.findNode(SL), nil, 2);
check(getSignatureLimit(DB.findNode(SL), 3) == 2 and getSignatureLimit(DB.findNode(SL), 5) == 2, "class-wide override 2");
setSignatureLimit(DB.findNode(SL), nil, 0);
fSlash("hc", "siglimit 3 2 @oracle");
check(getSignatureLimit(DB.findNode(SL), 3) == 2 and string.find(last(), "rank 3: 2/2", 1, true) ~= nil, "/hc siglimit sets and shows: " .. last());
fSlash("hc", "siglimit 11 2 @oracle"); check(string.find(last(), "usage") ~= nil, "/hc siglimit bad rank: usage");
set(SL .. ".levels.level3.spells.id-00003.name", "Copy (Rank 3)"); set(SL .. ".levels.level3.spells.id-00003.hc_copy", 1);
set(SL .. ".levels.level3.spells.id-00003.hc_signature", 1);
check(checkSignatureLimit(DB.findNode(B3)) == true, "copies don't count toward the limit");
set(SL .. ".levels.level3.spells.id-00004.name", "Haste"); set(SL .. ".levels.level3.spells.id-00004.level", 3);
set(SL .. ".levels.level3.spells.id-00004.hc_signature", 1); set(SL .. ".levels.level3.spells.id-00004.ae_signature", 1);
check(checkSignatureLimit(DB.findNode(B3)) == true, "the Arcane Evolution pick doesn't count toward the limit");
set(SL .. ".levels.level3.spells.id-00005.name", "Slow (AE)"); set(SL .. ".levels.level3.spells.id-00005.level", 3);
set(SL .. ".levels.level3.spells.id-00005.ae_added", 1);
check(not canBeSignature(DB.findNode(SL .. ".levels.level3.spells.id-00005")), "no signature box on an Arcane Evolution addition");
fSlash("hc", "4 Nonexistent"); check(string.find(last(), "no spell matching") ~= nil, "unknown spell");
onClose();
check(SpellManager.resetSpells ~= nil, "onClose restores originals");

-- Off by default: a character with a ticked signature spell but no hc_enabled stays off at load
DB.deleteNode(DB.findNode(C .. ".hc_enabled"));
onClose(); Session.IsHost = true; onInit(); Session.IsHost = false;
check(not isEnabled(DB.findNode(C)), "host load doesn't switch on characters with old data");
set(C .. ".hc_enabled", 1);

-- toggleSignature: written only by the clicker, unticked again over the limit
setSignatureLimit(DB.findNode(SL), 3, 1); setSignatureLimit(DB.findNode(SL), nil, 0);
set(B3 .. ".hc_signature", 0);
toggleSignature(DB.findNode(B3), 1);
check(DB.getValue(B3 .. ".hc_signature", -1) == 0 and string.find(last(), "already has a signature spell", 1, true) ~= nil, "toggleSignature over the limit: unticked, told the clicker");
set(A3 .. ".hc_signature", 0);
toggleSignature(DB.findNode(B3), 1);
check(DB.getValue(B3 .. ".hc_signature", -1) == 1, "toggleSignature within the limit: ticked");
DB.isOwner = function() return false end;
toggleSignature(DB.findNode(B3), 0);
check(DB.getValue(B3 .. ".hc_signature", -1) == 1, "toggleSignature on a sheet the client doesn't own: no write");
DB.isOwner = function() return true end;

-- Opt-out (review 2026-12-21): /hc off hides and stops everything on that character, keeps the data
onInit(); -- a second onInit must not wrap our own wrappers
local nHC8 = DB.getValue(L8 .. ".hc_cast", 0);
fSlash("hc", "8 Force Barrage @sorcerer");
nHC8 = nHC8 + 1;
check(DB.getValue(L8 .. ".hc_cast", 0) == nHC8 and DB.getValue(L8 .. ".totalcast", 0) == nHC8, "on: heightened cast uses a slot: " .. last());
fSlash("hc", "prepare 5 Force Barrage @wizard"); w5 = copiesIn(W .. ".levels.level5.spells")[1];
check(w5 ~= nil, "on: prepared copy made");
local nChat = #aChat;
fSlash("hc", "off");
check(DB.getValue(L8 .. ".totalcast", 0) == 0 and DB.getValue(L8 .. ".hc_cast", 0) == nHC8, "off: slot counted as without the extension at once, counter kept");
SpellManager.updateSpellClassCounts(DB.findNode(S)); check(DB.getValue(L8 .. ".totalcast", 0) == 0, "off: recount ignores the counter");
check(not showButton(DB.findNode(S)) and not canBeSignature(DB.findNode(FB)) and DB.getValue(FB .. ".hc_signature", 0) == 1, "off: no button, no box, tick kept");
check(#getSignatureSpells(C) == 0, "off: window list empty");
check(not undoHeightenedCast(DB.findNode(L8)) and DB.getValue(L8 .. ".hc_cast", 0) == nHC8, "off: undo does nothing");
check(getDroppedSpell(drag("spellmove", DB.findNode(FB))) == nil, "off: drop refused");
local sFrame = "unset";
local nameCtl = { setFrame = function(f) sFrame = f end, isReadOnly = function() return false end };
shadeSignatureName(nameCtl, DB.findNode(FB)); check(sFrame == "fielddark", "off: shade of a ticked spell back to the ruleset's frame: " .. tostring(sFrame));
sFrame = "unset"; shadeSignatureName(nameCtl, DB.findNode(B3 .. "x")); check(sFrame == "unset", "nil spell: frame left alone");
toggleSignature(DB.findNode(B3), 0); check(DB.getValue(B3 .. ".hc_signature", -1) == 1, "off: toggleSignature writes nothing");
DB.setValue(w5, "prepared", "number", 1);
SpellManager.resetPrepared(DB.findNode(C));
check(#copiesIn(W .. ".levels.level5.spells") == 1, "off: reset prepared leaves the copy (the ruleset only unprepares it)");
set(S .. ".levels.level7.spells.id-00011.name", "~ Heightened slot (rank 7)"); set(S .. ".levels.level7.spells.id-00011.hc_marker", 1);
SpellManager.resetSpells(DB.findNode(C));
check(#copiesIn(W .. ".levels.level5.spells") == 1 and DB.getChild(S .. ".levels.level7.spells.id-00011") ~= nil, "off: rest leaves visible copies and old markers alone");
check(DB.getValue(L8 .. ".hc_cast", 0) == 0 and DB.getChild(S .. ".hc_levels") == nil, "off: rest still clears the day's hidden casts");
DB.deleteNode(DB.findNode(C .. ".hc_enabled")); set(C .. ".hc_enabled", 0);
Session.IsHost = true; onInit(); Session.IsHost = false;
check(not isEnabled(DB.findNode(C)) and DB.getChild(S .. ".levels.level7.spells.id-00011") ~= nil, "off: host load doesn't switch it on again (ticks exist) and leaves the sheet alone");
check(#aChat == nChat, "off: no chat broadcast");
fSlash("hc", "on");
check(isEnabled(DB.findNode(C)) and canBeSignature(DB.findNode(FB)) and #getSignatureSpells(C) > 0, "/hc on: everything back: " .. last());
DB.isOwner = function() return false end;
check(string.find(setEnabled(DB.findNode(C), false), "only switch your own", 1, true) ~= nil and isEnabled(DB.findNode(C)), "a client can't switch another player's character");
DB.isOwner = function() return true end;
check(HELP == nil, "HELP stays local");
fSlash("hc", "x"); check(string.find(last(), "usage: /hc <rank> <spell>", 1, true) ~= nil, "cast usage names the cast command: " .. last());
fSlash("hc", "prepare x"); check(string.find(last(), "usage: /hc prepare", 1, true) ~= nil, "prepare usage names the prepare command: " .. last());
check(enabledPath(DB.findNode(C)) == C .. ".hc_enabled" and enabledPath(nil) == nil, "enabledPath for live sheet controls");

-- An original corrected by hand after the preview made its copy
local D = "charsheet.id-00077"; local K = D .. ".spellset.id-00001";
set(D .. ".name", "Bob"); set(D .. ".hc_enabled", 1); set(D .. ".level", 17);
set(K .. ".label", "Sorcerer"); set(K .. ".castertype", "spontaneous");
set(D .. ".classes.id-00001.name", "Sorcerer");
for r = 0, 10 do set(K .. ".levels.level" .. r .. ".level", r); set(K .. ".availablelevel" .. r, 3) end
local Z = K .. ".levels.level1.spells.id-00001";
set(Z .. ".name", "Zip"); set(Z .. ".level", 1); set(Z .. ".hc_signature", 1);
set(Z .. ".actions.id-00001.type", "damage"); set(Z .. ".actions.id-00001.damagelist.id-00001.dice", { "d4" });
local sCopy = getPreviewCopy(Z, 5);
local function die(s) return DB.getValue(DB.findNode(s), "actions.id-00001.damagelist.id-00001.dice")[1] end
check(sCopy ~= nil and die(sCopy) == "d4", "preview copy made");
castFromWindow(Z, 5);
set(Z .. ".actions.id-00001.damagelist.id-00001.dice", { "d12" });
check(getPreviewCopy(Z, 5) == sCopy and die(sCopy) == "d12", "original corrected: the same copy follows");
check(getWindowCastCount(Z, 5) == 1, "... and keeps its cast count");
set(sCopy .. ".actions.id-00001.damagelist.id-00001.dice", { "d6" });
getPreviewCopy(Z, 5);
check(die(sCopy) == "d6", "original unchanged: an edit on the copy stays");
set(sCopy .. ".sf_sig", "rank fix"); set(Z .. ".actions.id-00001.damagelist.id-00001.dice", { "d10" });
getPreviewCopy(Z, 5);
check(die(sCopy) == "d6", "a copy corrected for its rank stays");
set(Z .. ".sf_sig", "fixed");
getPreviewCopy(Z, 5);
check(die(sCopy) == "d10" and DB.getValue(DB.findNode(sCopy), "sf_sig") == "fixed", "a corrected original replaces it, mark included");

-- 10th rank, apparition spells, Divine Font, siglimit total, over the limit
Session.IsHost = true;
local ok10, s10 = castFromWindow(Z, 10);
check(not ok10 and string.find(s10, "10th-rank slot", 1, true) ~= nil, "10th-rank slot refused: " .. tostring(s10));
local tInfo = getSpellInfo(Z);
check(tInfo.aRanks[#tInfo.aRanks] == 9, "window offers ranks up to 9");
set(K .. ".label", "Animist Apparition"); check(getSignatureLimit(DB.findNode(K), 3) > 20, "apparition spells: no limit");
set(K .. ".label", "Divine Font"); check(not isHeightenClass(DB.findNode(K)), "Divine Font: no heightening");
set(K .. ".label", "Sorcerer");
ActorManager = { resolveActor = function(n) return { node = n } end, isPC = function() return true end, getCreatureNode = function(r) return r.node end };
CombatManager = { getActiveCT = function() return DB.findNode(D) end };
fSlash("hc", "siglimit total 3");
check(string.find(last(), "not an archetype class", 1, true) ~= nil and DB.getValue(DB.findNode(K), "hc_signaturetotal") == nil, "siglimit total refused: " .. last());
check(getOverLimitText(D) == nil, "within the limit: no note");
set(K .. ".levels.level1.spells.id-00002.name", "Zap"); set(K .. ".levels.level1.spells.id-00002.hc_signature", 1);
check(string.find(getOverLimitText(D) or "", "rank 1 (2 of 1)", 1, true) ~= nil, "two ticks at rank 1: " .. tostring(getOverLimitText(D)));
set(Z .. ".ae_signature", 1); toggleSignature(DB.findNode(Z), 0);
check(DB.getValue(DB.findNode(Z), "ae_signature") == 0, "box clicked: no longer Arcane Evolution's pick");
set(Z .. ".hc_signature", 1);

-- A duplicated character: stored paths follow the new id
local E2 = "charsheet.id-00078";
deepCopy(DB.findNode(D), newChild(DB.findNode("charsheet"), "id-00078"));
check(getWindowCastCount(E2 .. string.sub(Z, #D + 1), 5) == 1, "duplicate: its own copy is found");
check(undoFromWindow(E2 .. string.sub(Z, #D + 1), 5) and DB.getValue(E2 .. ".spellset.id-00001.levels.level5.hc_castlog", "") == "" and getWindowCastCount(Z, 5) == 1, "duplicate: undo changes only itself");

-- /hc cleanup
fSlash("hc", "cleanup");
check(DB.findNode(K .. ".hc_levels") == nil and DB.getValue(DB.findNode(K), "levels.level5.hc_cast") == 0 and not isEnabled(DB.findNode(D)), "cleanup: " .. last());
check(DB.getValue(DB.findNode(Z), "hc_signature") == 1, "cleanup keeps the signature ticks");

print(nFail == 0 and "ALL OK" or (nFail .. " FAILED"));
os.exit(nFail == 0 and 0 or 1);
