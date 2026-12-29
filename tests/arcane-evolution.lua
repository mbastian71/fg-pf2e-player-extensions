-- Plain-Lua check of extensions/arcane-evolution/scripts/arcane_evolution.lua with a stub DB and
-- tiny stand-ins for the ruleset functions it calls (not the ruleset code). Invented data only.
-- Usage: lua tests/arcane-evolution.lua extensions/arcane-evolution/scripts/arcane_evolution.lua
local nFail, nOk = 0, 0;
local function check(b, s) if b then nOk = nOk + 1; print("ok   " .. s) else nFail = nFail + 1; print("FAIL " .. s) end end

-- Stub DB. FG relative paths: n leading dots = up n-1 levels.
local root = { name = "", kids = {}, order = {} };
local function newChild(p, n) local c = { name = n, kids = {}, order = {}, parent = p }; p.kids[n] = c; table.insert(p.order, n); return c; end
local function walk(node, sPath, bCreate)
	if node == nil then return nil end
	local sDots, sRest = string.match(sPath, "^(%.*)(.*)$");
	if #sDots > 1 then for _ = 1, #sDots - 1 do node = node.parent; if not node then return nil end end end
	for sPart in string.gmatch(sRest, "[^%.]+") do
		local c = node.kids[sPart];
		if not c then if not bCreate then return nil end c = newChild(node, sPart) end
		node = c;
	end
	return node;
end
local function abs(sPath) return walk(root, sPath, false) end
local nIds = 0;
local bOwner = true;
DB = {
	getChild = function(n, p) if type(n) == "string" then n = abs(n) end return walk(n, p or "", false) end,
	findNode = function(p) if p == "" then return nil end return abs(p) end,
	getValue = function(n, p, d, d2) if type(n) == "string" then n = abs(n); if type(p) ~= "string" then d2 = d; d = p; p = "" end end
		local c = walk(n, p or "", false)
		if c and c.value ~= nil then if type(c.value) == "table" and c.value.ref then return c.value.class, c.value.ref end return c.value end
		if d2 ~= nil then return d, d2 end return d end,
	setValue = function(n, p, t, v, v2) if t == "windowreference" then v = { class = v, ref = v2 } end walk(n, p, true).value = v end,
	getChildList = function(n, p) if type(n) == "string" then n = abs(n) else n = walk(n, p or "", false) end
		local a = {}; if n then for _, k in ipairs(n.order) do table.insert(a, n.kids[k]) end end return a end,
	getName = function(n) return n and n.name end,
	getPath = function(n) local a = {}; while n and n.parent do table.insert(a, 1, n.name); n = n.parent end return table.concat(a, ".") end,
	createChild = function(n, s) if s then return n.kids[s] or newChild(n, s) end nIds = nIds + 1; return newChild(n, string.format("id-9%04d", nIds)) end,
	getParent = function(n) return n and n.parent end,
	deleteNode = function(n) local p = n.parent; p.kids[n.name] = nil
		for i, k in ipairs(p.order) do if k == n.name then table.remove(p.order, i) break end end end,
	isOwner = function() return bOwner end,
};
local function deepCopy(src, dst) dst.value = src.value
	for _, k in ipairs(src.order) do deepCopy(src.kids[k], dst.kids[k] or newChild(dst, k)) end end
DB.copyNode = function(src, dst) deepCopy(src, dst) end
local function set(sPath, v) walk(root, sPath, true).value = v end
local function count(sPath) return #DB.getChildList(sPath) end

-- Invented character: a sorcerer repertoire, a wizard spellbook, a Halcyon class, a bard class, a focus class.
local C = "charsheet.id-00001";
set(C .. ".name", "Testa");
set(C .. ".featlist.id-00001.name", "Arcane Evolution");
local function class(id, label, ctype, trad, slots)
	local p = C .. ".spellset." .. id;
	set(p .. ".label", label); set(p .. ".castertype", ctype); set(p .. ".tradition", trad);
	for r = 0, 10 do set(p .. ".levels.level" .. r .. ".level", r) end
	for r, n in pairs(slots) do set(p .. ".availablelevel" .. r, n) end
	return p;
end
local nSpell = 0;
local function spell(p, nList, sName, nLevel, sTrad, extra)
	nSpell = nSpell + 1;
	local s = p .. ".levels.level" .. nList .. ".spells.id-" .. string.format("%05d", nSpell);
	set(s .. ".name", sName); if nLevel then set(s .. ".level", nLevel) end
	if sTrad then set(s .. ".traditions", sTrad) end
	for k, v in pairs(extra or {}) do set(s .. "." .. k, v) end
	return s;
end
local S = class("id-00001", "Sorcerer", "spontaneous", "arcane", { [0] = 5, [1] = 4, [2] = 4, [3] = 4, [4] = 4, [5] = 4, [6] = 4 });
local W = class("id-00002", "Wizard Spellcasting", "", "arcane", { [1] = 2, [2] = 2 });
local H = class("id-00003", "Halcyon Speaker", "spontaneous", "arcane", { [0] = 2, [1] = 2 });
local B = class("id-00004", "Bard Spellcasting", "spontaneous", "occult", { [0] = 2 });
local F = class("id-00005", "Bloodline", "points", "arcane", { [1] = 1 });

local sZap = spell(S, 0, "Zap Spark", 1, "arcane, primal", { spelltype = "cantrip", traits = "CANTRIP, ELECTRICITY" });
local sBolt1 = spell(S, 1, "(B) Glimmer Bolt", 1, "arcane, occult");
local sBolt3 = spell(S, 3, "Glimmer Bolt", 1, "arcane, occult");          -- same spell again at rank 3
local sWard = spell(S, 2, "Mirror Ward", 2, "arcane", { hc_signature = 1 }); -- already a signature
local sBlaze = spell(S, 3, "Blaze Wave", 3, "arcane, primal");
spell(W, 1, " Glimmer Bolt", 1, "arcane, occult");                         -- leading space, in repertoire too
local sMist = spell(W, 2, "Fog Veil", 2, "arcane, primal");
spell(W, 2, "Prayer Hum", 2, "divine, occult");                           -- not arcane, wizard class
spell(W, 2, "Homebrew Thing", nil, nil);                                  -- no record data
spell(W, 1, "Late Cantrip", 1, "arcane", { spelltype = "cantrip" });
local sHal = spell(H, 1, "Soft Mend", 1, "divine, primal");               -- halcyon: counts as the class's tradition
spell(H, 1, "Big Mend", 3, "divine");                                       -- halcyon spell above the halcyon slots
spell(H, 1, "Fog Veil", 2, "arcane, primal");                               -- also in the wizard book: no cap
spell(B, 0, "Song Tick", 1, "occult", { spelltype = "cantrip" });
spell(F, 1, "Ancestor Echo", 1, "arcane", { spelltype = "focus" });
spell(S, 4, "Glimmer Bolt (Rank 4)", 1, "arcane, occult", { hc_copy = 1 }); -- Heightened Cast copy: ignored
-- A spell record from a "module" (invented), for the book.
set("spell.id-00001.name", "Star Lattice"); set("spell.id-00001.level", 4); set("spell.id-00001.traditions", "arcane");
set("spell.id-00002.name", "Grove Song"); set("spell.id-00002.level", 1); set("spell.id-00002.traditions", "primal");

-- Another character that never switched the extension on.
local O = "charsheet.id-00002";
set(O .. ".name", "Other"); set(O .. ".spellset.id-00001.label", "Sorcerer");
set(O .. ".spellset.id-00001.castertype", "spontaneous"); set(O .. ".spellset.id-00001.tradition", "arcane");
local sOther = O .. ".spellset.id-00001.levels.level1.spells.id-00001";
set(sOther .. ".name", "Glimmer Bolt"); set(sOther .. ".cast", 1);
local function snapshot(sPath) local t = {}
	local function rec(n, p) t[p] = tostring(n.value); for _, k in ipairs(n.order) do rec(n.kids[k], p .. "." .. k) end end
	rec(abs(sPath), sPath); return t end
local function same(a, b) for k, v in pairs(a) do if b[k] ~= v then return false end end for k in pairs(b) do if a[k] == nil then return false end end return true end
local tOtherBefore = snapshot(O);

-- Ruleset stand-ins.
local nAddSpell = 0;
SpellManager = {};
function SpellManager.resetSpells(nodeCaster, sExtra)
	SpellManager.lastExtra = sExtra;
	for _, c in ipairs(DB.getChildList(nodeCaster, "spellset")) do for _, l in ipairs(DB.getChildList(c, "levels")) do
		for _, s in ipairs(DB.getChildList(l, "spells")) do DB.setValue(s, "cast", "number", 0) end end end
end
function SpellManager.addSpell(nodeSource, nodeClass, nLevel)
	nAddSpell = nAddSpell + 1;
	local l = DB.getChild(nodeClass, "levels.level" .. nLevel .. ".spells");
	if not l then return nil end
	local n = DB.createChild(l); DB.copyNode(nodeSource, n); DB.setValue(n, "locked", "number", 1); return n;
end
local aSys = {};
ChatManager = { SystemMessage = function(s) table.insert(aSys, s) end, Message = function() error("no broadcast expected") end };
ActorManager = { resolveActor = function(n) return { node = n } end, isPC = function() return true end, getCreatureNode = function(r) return r.node end };
Session = { IsHost = false };
User = { getCurrentIdentity = function() return "id-00001" end };
CombatManager = { getActiveCT = function() return nil end };
Debug = { console = print };
local tWin = nil;
Interface = { openWindow = function(s) tWin = { name = s, setCharacter = function(p) tWin.char = p end }; return tWin end,
	findWindow = function() return nil end };
local fSlash;
Comm = { registerSlashHandler = function(_, f) fSlash = f end };
local function last() return aSys[#aSys] or "" end

local fOrigReset = SpellManager.resetSpells;
setmetatable, getmetatable, rawset, rawget = nil, nil, nil, nil; -- FG scripts lack these (console.log 2026-12-21)
dofile(arg[1]);
onInit();
check(SpellManager.resetSpells == fOrigReset, "no ruleset function wrapped");

-- Opt-in
check(not isEnabled(DB.findNode(C)) and not showButton(DB.findNode(S)), "off by default: no button");
check(DB.getChild(C, "ae_pick") == nil and DB.getChild(C, "ae_enabled") == nil, "off by default: no nodes written");
fSlash("ae", "pick fog veil");
check(string.find(last(), "switch it on") ~= nil and DB.getChild(C, "ae_pick") == nil, "commands refused while off: " .. last());
-- GM without an active combatant: the single PC with the feat
Session.IsHost = true;
fSlash("ae", "on");
check(isEnabled(DB.findNode(C)) and not isEnabled(DB.findNode(O)), "GM /ae on without combatant finds the PC with the feat: " .. last());
check(string.find(last(), "button", 1, true) ~= nil and string.find(last(), "reopen") == nil, "/ae on: live, no reopen hint: " .. last());
fSlash("ae", "off");
Session.IsHost = false;
tWin = nil;
fSlash("ae", "");
check(not isEnabled(DB.findNode(C)) and string.find(last(), "is off for", 1, true) ~= nil and tWin == nil, "explicitly off: /ae doesn't switch it on and opens no window");
DB.deleteNode(DB.findNode(C .. ".ae_enabled"));
fSlash("ae", "");
check(isEnabled(DB.findNode(C)) and tWin and tWin.name == "arcane_evolution" and tWin.char == C, "/ae opens the window and switches on a character that never chose");
check(showButton(DB.findNode(S)) and not showButton(DB.findNode(W)) and not showButton(DB.findNode(H)), "button only on the repertoire");
check(not showButton(nil) and not showButton(DB.findNode(O .. ".spellset.id-00001")), "button nil-safe, other character none");
check(DB.getPath(getTargetClass(DB.findNode(C))) == S, "target: Sorcerer");

-- Pool
local function rowsByKey(bAll) local t = {}; for _, r in ipairs(getRows(C, "", bAll)) do t[r.sKey] = r end return t end
fSlash("ae", "others");
check(string.find(last(), "don't count", 1, true) ~= nil and rowsByKey(true)["fog veil"] == nil and rowsByKey(true)["soft mend"] == nil and rowsByKey(true)["glimmer bolt"].sSources == "Sorcerer",
	"by default only the repertoire and the book count");
bOwner = false; fSlash("ae", "others on"); check(DB.getValue(C .. ".ae_others", 0) == 0, "not owner: /ae others on refused"); bOwner = true;
fSlash("ae", "others on");
local R = rowsByKey(true);
check(R["glimmer bolt"] and R["glimmer bolt"].sMode == "signature" and R["glimmer bolt"].sEntryPath == sBolt1, "repertoire spell (B mark, two ranks): signature, lowest-rank entry");
check(R["glimmer bolt"].sSources == "Sorcerer, Wizard Spellcasting", "sources merged: " .. tostring(R["glimmer bolt"].sSources));
check(R["mirror ward"].sMode == nil and R["mirror ward"].sStatus == "already a signature spell", "already signature: not pickable");
check(R["zap spark"].sMode == nil, "repertoire cantrip: not pickable");
check(R["fog veil"].sMode == "add" and R["fog veil"].nBase == 2 and table.concat(R["fog veil"].aRanks, ",") == "2,3,4,5,6", "wizard spell: add at ranks 2-6");
check(R["soft mend"] and R["soft mend"].sMode == "add" and R["soft mend"].sSources == "Halcyon Speaker", "halcyon spell counts although its traditions lack arcane");
check(table.concat(R["soft mend"].aRanks, ",") == "1", "halcyon spell: only up to the highest halcyon rank (1): " .. table.concat(R["soft mend"].aRanks, ","));
check(R["big mend"] and R["big mend"].sMode == nil and string.find(R["big mend"].sStatus, "highest Halcyon rank", 1, true), "halcyon spell above that rank: not pickable: " .. tostring(R["big mend"] and R["big mend"].sStatus));
check(R["prayer hum"] and R["prayer hum"].sMode == nil and R["prayer hum"].bNotArcane, "non-arcane spell in the wizard class: shown greyed only");
check(R["homebrew thing"] and R["homebrew thing"].sMode == "add" and R["homebrew thing"].bCheck, "unknown traditions: pickable, marked check");
check(R["late cantrip"] and R["late cantrip"].sMode == "add" and R["late cantrip"].aRanks[1] == 0, "new cantrip: added at rank 0");
check(R["song tick"] == nil, "occult bard class not in the pool");
check(R["ancestor echo"] == nil, "focus spells not in the pool");
local nShown = #getRows(C, "", false);
check(nShown < #getRows(C, "", true) and rowsByKey(false)["prayer hum"] == nil, "default list hides unpickable rows");
check(#getRows(C, "fog", true) == 1, "search");

-- Pick: signature
local nodeC = DB.findNode(C);
check(string.find(pick(nodeC, "glimmer bolt"), "signature spell until") ~= nil, "pick a repertoire spell");
check(DB.getValue(sBolt1 .. ".ae_signature", 0) == 1 and DB.getValue(sBolt1 .. ".hc_signature", 0) == 0, "signature: ae mark, no hc mark without Heightened Cast");
check(rowsByKey(true)["glimmer bolt"].bPicked and string.find(getPickText(C), "signature") ~= nil, "window shows today's pick");

-- Re-pick replaces: add a wizard spell at rank 4
check(string.find(pick(nodeC, "Fog Veil", 4), "at rank 4") ~= nil, "pick a book spell at rank 4: " .. last());
check(DB.getValue(sBolt1 .. ".ae_signature", 0) == 0, "previous pick taken back");
local sEntry = DB.getValue(C .. ".ae_pick.entry", "");
check(string.match(sEntry, "^" .. S:gsub("%-", "%%-") .. "%.levels%.level4%.spells%.") ~= nil, "copy in Sorcerer rank 4");
check(DB.getValue(sEntry .. ".name", "") == "Fog Veil (AE)" and DB.getValue(sEntry .. ".ae_added", 0) == 1 and DB.getValue(sEntry .. ".level", 0) == 2, "copy named (AE), keeps base rank 2");
check(DB.getValue(sMist .. ".name", "") == "Fog Veil" and nAddSpell == 1, "original unchanged; ruleset addSpell used");
check(rowsByKey(true)["fog veil"].sMode == "add", "own copy is not counted as a repertoire entry");
check(string.find(pick(nodeC, "Fog Veil", 1), "no rank%-1 slots") ~= nil, "rank below the spell's rank refused");
check(string.find(pick(nodeC, "Fog Veil", 9), "no rank%-9") ~= nil, "rank without slots refused");
check(DB.findNode(sEntry) ~= nil, "refused pick leaves today's pick");
check(string.find(pick(nodeC, "Prayer Hum"), "not an arcane spell") ~= nil, "non-arcane refused");
check(string.find(pick(nodeC, "Nothing Here"), "not among") ~= nil, "unknown spell refused");

-- Heightened Cast present: signature pick also ticks hc_signature, and takes it back
HeightenedCast = { refreshWindow = function() end };
pick(nodeC, "blaze wave");
check(DB.findNode(sEntry) == nil, "re-pick deletes the added copy");
check(DB.getValue(sBlaze .. ".hc_signature", 0) == 1 and DB.getValue(C .. ".ae_pick.sethc", 0) == 1, "with Heightened Cast: hc_signature ticked");
fSlash("ae", "clear");
check(DB.getValue(sBlaze .. ".hc_signature", 0) == 0 and DB.getChild(C, "ae_pick") == nil and DB.getValue(C .. ".ae_last", "") == "Blaze Wave", "/ae clear takes it back");
-- A spell the player had ticked themselves stays ticked after the rest.
HeightenedCast = nil;

-- Book
check(string.find(addToBook(nodeC, "spelldesc", "spell.id-00001"), "added") ~= nil, "drop a record into the book");
check(string.find(addToBook(nodeC, "spelldesc", "spell.id-00001"), "already") ~= nil, "no duplicates in the book");
check(string.find(addToBook(nodeC, "spelldesc", "spell.id-00002"), "don't include arcane") ~= nil, "non-arcane record warned");
check(string.find(addToBook(nodeC, "spelldesc", "spell.nope"), "drop a spell") ~= nil, "missing record refused");
R = rowsByKey(true);
check(R["star lattice"] and R["star lattice"].bBook and R["star lattice"].sMode == "add" and R["star lattice"].aRanks[1] == 4, "book spell pickable from its rank");
fSlash("ae", "pick star lattice @6");
sEntry = DB.getValue(C .. ".ae_pick.entry", "");
check(DB.getValue(sEntry .. ".name", "") == "Star Lattice (AE)" and string.find(sEntry, "level6", 1, true) ~= nil, "/ae pick ... @6 adds the record at rank 6");
-- A book spell whose module isn't loaded: refused, the old pick stays
set(C .. ".ae_book.id-far.name", "Far Spell"); set(C .. ".ae_book.id-far.level", 1); set(C .. ".ae_book.id-far.link", { class = "spelldesc", ref = "spell.gone" });
check(string.find(pick(nodeC, "far spell"), "stays your pick", 1, true) ~= nil and DB.findNode(sEntry) ~= nil and DB.getValue(C .. ".ae_pick.entry", "") == sEntry, "record not loaded: the old pick stays");
fSlash("ae", "unlearn grove song");
check(rowsByKey(true)["grove song"] == nil, "/ae unlearn");

-- Overnight rest: the pick stays until the player picks another (user's choice), no chat
local nMsgs = #aSys;
set(S .. ".levels.level1.spells.id-00002.cast", 2);
SpellManager.resetSpells(nodeC, "extra-arg");
check(DB.findNode(sEntry) ~= nil and DB.getValue(C .. ".ae_pick.entry", "") == sEntry, "rest keeps the pick and its copy");
check(#aSys == nMsgs, "rest writes no chat");
pick(nodeC, "fog veil", 2);
check(DB.findNode(sEntry) == nil and DB.getValue(C .. ".ae_last", "") == "Star Lattice", "a new pick removes the old copy");
clearPick(nodeC);
SpellManager.resetSpells(DB.findNode(O));
tOtherBefore[O .. ".spellset.id-00001.levels.level1.spells.id-00001.cast"] = "0";   -- the ruleset's own reset
check(same(tOtherBefore, snapshot(O)), "other character: only the ruleset's reset, no ae nodes, after picks, book and rest");
SpellManager.resetSpells(nil);
check(true, "rest with nil caster does not throw");


-- Ownership: a player can't change someone else's character
bOwner = false;
check(string.find(pick(nodeC, "fog veil"), "not your character") ~= nil and DB.getChild(C, "ae_pick") == nil, "not owner: refused");
check(string.find(setEnabled(nodeC, false), "only switch it on or off on your own") ~= nil, "not owner: can't switch");
bOwner = true;

-- /ae off hides the button, keeps data; /ae target
fSlash("ae", "target Halcyon Speaker");
check(DB.getPath(getTargetClass(nodeC)) == H and showButton(DB.findNode(H)), "/ae target moves the repertoire");
fSlash("ae", "target");
check(DB.getPath(getTargetClass(nodeC)) == S, "/ae target (empty) back to automatic");
fSlash("ae", "target Wizard Spellcasting");
check(string.find(last(), "not a spontaneous") ~= nil, "prepared class refused as target");
fSlash("ae", "off");
check(not isEnabled(nodeC) and not showButton(DB.findNode(S)), "/ae off");
fSlash("ae", "help");
check(string.find(last(), "/ae") ~= nil, "help");

-- /ae off takes back the current pick, refuses picks and book drops; the book stays
check(string.find(pick(nodeC, "fog veil", 2), "switch it on") ~= nil and DB.getChild(C, "ae_pick") == nil, "off: pick refused");
check(string.find(addToBook(nodeC, "spelldesc", "spell.id-00002"), "switch it on") ~= nil, "off: book drop refused");
check(rowsByKey(true)["star lattice"] ~= nil, "off: the book stays");
fSlash("ae", "on");
pick(nodeC, "fog veil", 3);
sEntry = DB.getValue(C .. ".ae_pick.entry", "");
check(DB.findNode(sEntry) ~= nil, "on again: pick works");
fSlash("ae", "off");
check(DB.findNode(sEntry) == nil and DB.getChild(C, "ae_pick") == nil and string.find(last(), "taken back", 1, true) ~= nil, "/ae off deletes the added copy and says so: " .. last());
fSlash("ae", "on");
HeightenedCast = { refreshWindow = function() end };
pick(nodeC, "blaze wave");
check(DB.getValue(sBlaze .. ".hc_signature", 0) == 1 and DB.getValue(sBlaze .. ".ae_signature", 0) == 1, "signature pick with HC");
fSlash("ae", "off");
check(DB.getValue(sBlaze .. ".hc_signature", 0) == 0 and DB.getValue(sBlaze .. ".ae_signature", 0) == 0 and not isEnabled(nodeC), "/ae off removes the signature and HC marks it set");
HeightenedCast = nil;
fSlash("ae", "off");
check(string.find(last(), "taken back", 1, true) == nil and not isEnabled(nodeC), "/ae off with no pick: plain message");
Session.IsHost = true;
check(string.find(setEnabled(DB.findNode(O), false), "off") ~= nil and DB.getValue(O .. ".ae_enabled", -1) == 0, "/ae off on a character that never chose saves the off");
DB.deleteNode(DB.findNode(O .. ".ae_enabled"));
local tO = snapshot(O);
openWindow(DB.findNode(O));
check(not isEnabled(DB.findNode(O)) and same(tO, snapshot(O)), "GM opening the window on a PC without the feat does not switch it on");
openWindow(nodeC);
check(not isEnabled(nodeC), "GM opening the window on a PC switched off: stays off");
DB.deleteNode(DB.findNode(C .. ".ae_enabled"));
openWindow(nodeC);
check(isEnabled(nodeC), "GM opening the window on a PC with the feat that never chose switches it on");
Session.IsHost = false;
fSlash("ae", "off");

-- normName
check(normName("*(S) (B) Glimmer Bolt (Rank 4)") == "glimmer bolt" and normName("Fog Veil (AE)") == "fog veil", "normName strips marks");


check(enabledPath(DB.findNode(C)) == C .. ".ae_enabled" and enabledPath(nil) == nil, "enabledPath for live sheet controls");

-- The pick is found by its mark: moved to another rank, or on an imported character
Session.IsHost = true;
local M = "charsheet.id-00055"; local MS = M .. ".spellset.id-00001";
set(M .. ".name", "Bob"); set(M .. ".featlist.id-00001.name", "Arcane Evolution"); set(M .. ".ae_enabled", 1);
set(MS .. ".label", "Sorcerer"); set(MS .. ".castertype", "spontaneous"); set(MS .. ".tradition", "arcane");
for r = 0, 9 do set(MS .. ".levels.level" .. r .. ".level", r); set(MS .. ".availablelevel" .. r, 3); newChild(abs(MS .. ".levels.level" .. r), "spells") end
set(MS .. ".levels.level2.spells.id-00001.name", "Own Spell"); set(MS .. ".levels.level2.spells.id-00001.level", 2); set(MS .. ".levels.level2.spells.id-00001.traditions", "Arcane");
set("spelldesc.id-90001.name", "Glow"); set("spelldesc.id-90001.level", 1); set("spelldesc.id-90001.traditions", "Arcane");
local nodeM = DB.findNode(M);
local function added() local a = {}; for r = 0, 9 do for _, v in pairs(DB.getChildList(MS .. ".levels.level" .. r .. ".spells")) do if DB.getValue(v, "ae_added", 0) == 1 then table.insert(a, v) end end end return a end
addToBook(nodeM, "spelldesc", "spelldesc.id-90001");
pick(nodeM, "Glow", 3);
local nodeAE = added()[1];
check(nodeAE ~= nil, "picked for the move test");
check(string.find(addToBook(nodeM, "spell", DB.getPath(nodeAE)), "temporary copy", 1, true) ~= nil, "the (AE) copy is refused in the book");
local nodeMoved = DB.createChild(DB.findNode(MS .. ".levels.level5.spells"));
DB.copyNode(nodeAE, nodeMoved); DB.deleteNode(nodeAE); DB.setValue(nodeMoved, "cast", "number", 2);
check(string.find(getPickText(M), "at rank 5", 1, true) ~= nil, "window follows the move: " .. getPickText(M));
local sPick = pick(nodeM, "Own Spell");
check(#added() == 0 and string.find(sPick, "2 slots already cast", 1, true) ~= nil, "moved copy removed, freed slots named: " .. sPick);
local nodeOwn = DB.findNode(MS .. ".levels.level2.spells.id-00001");
check(DB.getValue(nodeOwn, "ae_signature") == 1, "signature pick set");
deepCopy(nodeM, newChild(DB.findNode("charsheet"), "id-00056"));
clearPick(DB.findNode("charsheet.id-00056"));
local nodeOwn2 = DB.findNode("charsheet.id-00056.spellset.id-00001.levels.level2.spells.id-00001");
check(DB.getValue(nodeOwn2, "ae_signature") == 0 and DB.getValue(nodeOwn2, "hc_signature", 0) == 0 and DB.getValue(nodeOwn, "ae_signature") == 1, "imported character: only its own mark is cleared");
DB.setValue(nodeOwn, "ae_signature", "number", 0);
check(string.find(getPickText(M), "changed by hand", 1, true) ~= nil, "mark gone: the window says so");
pick(nodeM, "Glow", 3); DB.deleteNode(added()[1]);
check(string.find(getPickText(M), "deleted from the sheet", 1, true) ~= nil, "copy deleted by hand: the window says so");
set("spelldesc.id-90001.name", "Other");
check(string.find(pick(nodeM, "Glow", 3), "now leads to Other", 1, true) ~= nil, "book link to another spell is refused");

print(string.format("%d ok, %d failed", nOk, nFail));
os.exit(nFail == 0 and 0 or 1);
