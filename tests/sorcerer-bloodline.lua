-- Plain-Lua check of extensions/sorcerer-bloodline/scripts/sorcerer_bloodline.lua with a stub DB.
-- The bloodline text below is made up (same markup as the modules, invented spell names).
-- Usage: lua tests/sorcerer-bloodline.lua extensions/sorcerer-bloodline/scripts/sorcerer_bloodline.lua
local nFail = 0;
local function check(b, s) if b then print("ok   " .. s) else nFail = nFail + 1; print("FAIL " .. s) end end

aHandlers = {};
-- Stub DB (FG relative paths: n leading dots = up n-1 levels).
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
DB = {
	getChild = function(n, p) if type(n) == "string" then return abs(n) end return walk(n, p or "", false) end,
	findNode = function(p) return abs(p) end,
	getValue = function(n, p, d) if type(n) == "string" then n = abs(n) end
		local c = walk(n, p or "", false); if c and c.value ~= nil then return c.value end return d end,
	setValue = function(n, p, t, v) walk(n, p, true).value = v end,
	getChildList = function(n, p) if type(n) == "string" then n = abs(n) else n = walk(n, p or "", false) end
		local a = {}; if n then for _, k in ipairs(n.order) do table.insert(a, n.kids[k]) end end return a end,
	getName = function(n) return n.name end,
	getPath = function(n, sSub) local a = {}; while n and n.parent do table.insert(a, 1, n.name); n = n.parent end
		local s = table.concat(a, "."); if sSub then s = s .. "." .. sSub end return s end,
	createChild = function(n, s) if s then return n.kids[s] or newChild(n, s) end nIds = nIds + 1; return newChild(n, string.format("id-9%04d", nIds)) end,
	getParent = function(n) return n and n.parent end,
	deleteNode = function(n) local p = n.parent; p.kids[n.name] = nil
		for i, k in ipairs(p.order) do if k == n.name then table.remove(p.order, i) break end end end,
	isOwner = function() return true end,
	addHandler = function(sPath, sEvent, f) table.insert(aHandlers, { sPath, sEvent, f }) end,
	removeHandler = function() end,
};
local function set(sPath, v) walk(root, sPath, true).value = v end

local aSys = {};
ChatManager = { SystemMessage = function(s) table.insert(aSys, s) end };
Session = { IsHost = true };
User = { getCurrentIdentity = function() return "" end };
CombatManager = { getActiveCT = function() return nil end };
ActorManager = { resolveActor = function(n) return { node = n } end, isPC = function() return true end, getCreatureNode = function(r) return r.node end };
local sOpenedClass, sOpenedPath;
Interface = { openWindow = function(c, p) sOpenedClass, sOpenedPath = c, p; return nil end };
local fSlash;
Comm = { registerSlashHandler = function(_, f) fSlash = f end };
local function last() return aSys[#aSys] or "" end

setmetatable, getmetatable, rawset, rawget = nil, nil, nil, nil; -- FG scripts lack these (console.log 2026-12-21)
dofile(arg[1]);
onInit();

-- Parser on invented text with the modules' markup
local TEXT = "<p>Flavour.</p>\n<p>\n\t<b>Tradition </b>arcane; <b>Bloodline Skills </b>Arcana</p>\n<p>\n\t<b>Sorcerous Gifts </b>cantrip: spark; 1st: test bolt; 2nd: second spell; 3rd: third spell; 4th: fourth spell; "
	.. "5th: fifth spell; 6th: sixth spell; 7th: seventh spell; 8th: eighth spell; 9th: ninth spell</p>\n<p>\n\t<b>Bloodline Spells </b>initial: ward of kin; advanced: kin's reach; greater: kin storm</p>\n"
	.. "<p>\n\t<b>Blood MagicTest </b>Something happens.</p>";
local t = parseBloodlineText(TEXT);
check(t.cantrip == "spark" and t["1st"] == "test bolt" and t["9th"] == "ninth spell", "parser: cantrip, 1st and 9th");
check(t.initial == "ward of kin" and t.advanced == "kin's reach" and t.greater == "kin storm", "parser: initial, advanced, greater");
check(t.tradition == nil and t["blood magictest"] == nil, "parser ignores other bold labels");
local sS, sF = parseClasses("[SPELLCLASS add spontaneous|Sorcerer|arcane|charisma][SPELLCLASS add focus|Bloodline|arcane|charisma]");
check(sS == "Sorcerer" and sF == "Bloodline", "classes from automation");

-- Character: level 7 sorcerer, slots up to rank 4, bloodline entry, no bloodline feats
local C = "charsheet.id-00001";
set(C .. ".name", "Alice"); set(C .. ".level", 7); set(C .. ".classes.id-00001.name", "Sorcerer");
set(C .. ".specialabilitylist.id-00001.name", "Bloodlines");
set(C .. ".specialabilitylist.id-00002.name", "Test (Bloodline)");
set(C .. ".specialabilitylist.id-00002.subcategory", "Bloodline");
set(C .. ".specialabilitylist.id-00002.text", TEXT);
set(C .. ".specialabilitylist.id-00002.automation", "[SPELLCLASS add spontaneous|Sorcerer|arcane|charisma][SPELLCLASS add focus|Bloodline|arcane|charisma]");
local S, F = C .. ".spellset.id-00001", C .. ".spellset.id-00002";
set(S .. ".label", "Sorcerer"); set(S .. ".castertype", "spontaneous");
for r = 1, 4 do set(S .. ".availablelevel" .. r, 4) end
set(S .. ".levels.level1.spells.id-00001.name", "(B) Test Bolt");
set(S .. ".levels.level2.spells.id-00001.name", "Other Spell");
set(S .. ".levels.level0.spells.id-00001.name", "Spark");
set(F .. ".label", "Bloodline"); set(F .. ".castertype", "points");
set(F .. ".levels.level1.spells.id-00001.name", "Ward of Kin");
set(C .. ".spellset.id-00003.label", "Bard Spellcasting");
set(C .. ".spellset.id-00003.levels.level1.spells.id-00001.name", "Test Bolt");

check(findBloodlineEntry(DB.findNode(C)) == DB.findNode(C .. ".specialabilitylist.id-00002"), "finds the bloodline entry, not 'Bloodlines'");
check(not showButton(DB.findNode(S)) and not showButton(DB.findNode(F)), "no button before the player switched it on");
-- Host trigger for a character that never opened the window: nothing happens, nothing written
local function fire(sPattern, sPath)
	for _, h in ipairs(aHandlers) do
		if h[1] == sPattern and h[2] == "onUpdate" then h[3](DB.findNode(sPath)) end
	end
end
fire("charsheet.*.spellset.*.availablelevel4", S .. ".availablelevel4");
check(DB.findNode(C .. ".sb_bloodline") == nil, "level-up trigger on a character without opt-in: no data written");

-- Window opens (and imports first): this switches the extension on for the character
fSlash("sb", "");
check(showButton(DB.findNode(S)) and showButton(DB.findNode(F)) and not showButton(DB.findNode(C .. ".spellset.id-00003")), "after /sb: button on the spell and focus class only");
check(sOpenedClass == "sorcerer_bloodline" and sOpenedPath == C .. ".sb_bloodline", "/sb opens the window on sb_bloodline");
local aRows = DB.getChildList(C .. ".sb_bloodline.entries");
check(#aRows == 13, "13 rows: cantrip, 9 ranks, 3 focus");
check(DB.getValue(aRows[2], "name", "") == "Test Bolt" and DB.getValue(aRows[11], "name", "") == "Ward of Kin", "names in title case");
check(DB.getValue(C .. ".sb_bloodline.name", "") == "Test", "bloodline name without '(Bloodline)'");
local function info(i) return getRowInfo(aRows[i]) end
check(info(1).bAvailable and info(1).sRank == "Cantrip" and info(1).sStatus == "on sheet", "cantrip available, on sheet");
check(info(2).bAvailable and info(2).sStatus == "on sheet", "rank 1 on sheet despite the (B) mark");
check(info(3).bAvailable and string.find(info(3).sStatus, "not on sheet", 1, true), "rank 2 available, not on sheet");
check(not info(6).bAvailable and info(6).sStatus == "no rank-5 slots yet", "rank 5 greyed: no slots");
check(info(11).bAvailable and info(11).sRank == "Focus" and info(11).sKind == "Initial" and info(11).sStatus == "on sheet", "initial focus spell available, on sheet");
check(not info(12).bAvailable and info(12).sStatus == "needs the Advanced Bloodline feat", "advanced greyed without the feat");
set(C .. ".featlist.id-00001.name", "Advanced Bloodline");
check(info(12).bAvailable, "advanced available with the feat");
check(not info(13).bAvailable and info(13).sStatus == "needs the Greater Bloodline feat", "greater still greyed");
check(string.find(getHeader(DB.findNode(C .. ".sb_bloodline")), "slots up to rank 4", 1, true) ~= nil, "header: " .. getHeader(DB.findNode(C .. ".sb_bloodline")));

-- Dark red names
check(isBloodlineSpell(DB.findNode(S .. ".levels.level1.spells.id-00001")), "(B) Test Bolt in Sorcerer is a bloodline spell");
check(not isBloodlineSpell(DB.findNode(S .. ".levels.level2.spells.id-00001")), "Other Spell is not");
check(isBloodlineSpell(DB.findNode(F .. ".levels.level1.spells.id-00001")), "Ward of Kin in the focus class is");
check(not isBloodlineSpell(DB.findNode(C .. ".spellset.id-00003.levels.level1.spells.id-00001")), "same name in another class (Bard) is not");
set(S .. ".levels.level6.spells.id-00009.name", "Test Bolt (Rank 6)"); set(S .. ".levels.level6.spells.id-00009.hc_copy", 1);
check(isBloodlineSpell(DB.findNode(S .. ".levels.level6.spells.id-00009")), "Heightened Cast copy '(Rank 6)' is too");
set(S .. ".hc_levels.level6.spells.id-00009.name", "Test Bolt (Rank 6)");
check(isBloodlineSpellPath(S .. ".hc_levels.level6.spells.id-00009"), "hidden Heightened Cast copy is too");
local function ctl() local c = {}; c.setColor = function(x) c.color = x end; return c end
local c1, c2 = ctl(), ctl();
colorName(c1, DB.findNode(S .. ".levels.level1.spells.id-00001")); colorName(c2, DB.findNode(S .. ".levels.level2.spells.id-00001"));
check(c1.color == "FF8B0000" and c2.color == nil, "colorName: dark red / default");

-- Editing: rename an entry, the registered names recolour
registerHook(c2, DB.findNode(S .. ".levels.level2.spells.id-00001"));
DB.setValue(aRows[3], "name", "string", "Other Spell");
onRowEdited(aRows[3]);
check(c2.color == "FF8B0000" and DB.getValue(aRows[3], "edited", 0) == 1, "edit marks the row and recolours open sheets");
check(hasEdits(DB.findNode(C .. ".sb_bloodline")), "hasEdits");
reimport(DB.findNode(C .. ".sb_bloodline"));
check(not hasEdits(DB.findNode(C .. ".sb_bloodline")) and c2.color == nil, "read again: edits replaced, colour back to default");
unregisterHook(c2);

-- Sort: bloodline spells first, alphabetical in each group (FG: true = w1 after w2)
local function win(sPath) return { getDatabaseNode = function() return DB.findNode(sPath) end } end
aRows = DB.getChildList(C .. ".sb_bloodline.entries");   -- "Read again" above recreated the rows
local L1 = S .. ".levels.level1.spells.";
set(L1 .. "id-00002.name", "Alarm"); set(L1 .. "id-00003.name", "Zap");
DB.setValue(aRows[2], "name", "string", "Test Bolt");
local wTB, wAl, wZap = win(L1 .. "id-00001"), win(L1 .. "id-00002"), win(L1 .. "id-00003");
check(sortCompare(wAl, wTB) == true and sortCompare(wTB, wAl) == false, "bloodline Test Bolt before Alarm");
check(sortCompare(wZap, wAl) == true and sortCompare(wAl, wZap) == false, "non-bloodline: Alarm before Zap");
set(L1 .. "id-00004.name", "Another Bloodline"); DB.setValue(aRows[11], "kind", "string", "spell"); DB.setValue(aRows[11], "name", "string", "Another Bloodline");
local wAB = win(L1 .. "id-00004");
check(sortCompare(wTB, wAB) == true and sortCompare(wAB, wTB) == false, "two bloodline spells: alphabetical (Another before Test)");
local tList = { wZap, wTB, wAl, wAB };
table.sort(tList, function(a, b) return sortCompare(b, a); end);
local aNames = {}; for _, w in ipairs(tList) do table.insert(aNames, DB.getValue(w.getDatabaseNode(), "name", "")) end
check(table.concat(aNames, ",") == "Another Bloodline,(B) Test Bolt,Alarm,Zap", "full order: " .. table.concat(aNames, ","));
DB.setValue(aRows[11], "kind", "string", "focus"); DB.setValue(aRows[11], "name", "string", "Ward of Kin");

-- Characters without bloodline data: nil, so FG uses the ruleset's own sort
local O = "charsheet.id-00009.spellset.id-00001.levels.level1.spells.";
set(O .. "id-00001.name", "(S) Heal"); set(O .. "id-00002.name", "Bless");
check(sortCompare(win(O .. "id-00001"), win(O .. "id-00002")) ~= nil, "other character: plain name order, never nil");

-- /sb strip removes (B) from bloodline spells only
set(S .. ".levels.level2.spells.id-00002.name", "(B) Not Bloodline");
fSlash("sb", "strip");
check(DB.getValue(S .. ".levels.level1.spells.id-00001.name", "") == "Test Bolt" and DB.getValue(S .. ".levels.level2.spells.id-00002.name", "") == "(B) Not Bloodline",
	"strip: (B) removed from bloodline spells only: " .. last());

-- Auto-add through the ruleset's automation (stand-in: parses [SPELL add name|class|rank] and
-- creates the entry like CharManager.addSpellToClass; "Missing Spell" is not in any module)
local aAutoCalls = {};
AutomationManager = { processAutomation = function(nodeChar, nodeEntry, sReason)
	local sAuto = DB.getValue(nodeEntry, "automation", "");
	table.insert(aAutoCalls, sAuto);
	local sName, sClass, sRank = string.match(sAuto, "^%[SPELL add ([^|]+)|([^|]+)|(%d+)%]$");
	if not sName or sName == "Missing Spell" then return "unable" end
	for _, c in ipairs(DB.getChildList(nodeChar, "spellset")) do
		if DB.getValue(c, "label", "") == sClass then
			local nodeList = DB.createChild(DB.createChild(DB.createChild(DB.createChild(c, "levels"), "level" .. sRank), "spells"));
			DB.setValue(nodeList, "name", "string", sName);
			DB.setValue(nodeEntry, "automation_applied", "string", "+");
			return "yes";
		end
	end
	return "unable";
end };
set(C .. ".specialabilitylist.id-00002.text", TEXT);
importBloodline(DB.findNode(C));
local E = C .. ".sb_bloodline.entries";
local function row(i) return DB.getChildList(E)[i] end
check(DB.getValue(DB.findNode(C .. ".sb_bloodline"), "autoadd", 0) == 1, "autoadd on by default");
local aAdded, aFailed = syncCharacter(DB.findNode(C));
check(#aAdded == 4 and #aFailed == 0, "sync adds ranks 2-4 and the advanced focus spell (feat taken): " .. table.concat(aAdded, "; "));
check(aAutoCalls[1] == "[SPELL add Second Spell|Sorcerer|2]", "automation string in the ruleset's format: " .. tostring(aAutoCalls[1]));
local bFocusCall = false; for _, a in ipairs(aAutoCalls) do if a == "[SPELL add Kin's Reach|Bloodline|1]" then bFocusCall = true end end
check(bFocusCall, "focus spell goes to the focus class, rank 1");
check(DB.getValue(row(1), "added", 0) == 1 and DB.getValue(row(2), "added", 0) == 1, "spells already on the sheet are only marked (no duplicate)");
local nTB = 0; for _, v in ipairs(DB.getChildList(S .. ".levels.level1.spells")) do if string.find(DB.getValue(v, "name", ""), "Test Bolt") then nTB = nTB + 1 end end
check(nTB == 1, "no duplicate Test Bolt");
check(DB.getValue(row(6), "added", 0) == 0, "rank 5 (no slots) not added");
local nCalls = #aAutoCalls;
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 0 and #aAutoCalls == nCalls, "second sync: nothing to do");
-- player deletes an added spell: not added again
for _, v in ipairs(DB.getChildList(S .. ".levels.level2.spells")) do if DB.getValue(v, "name", "") == "Second Spell" then DB.deleteNode(v) end end
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 0, "a deleted bloodline spell is not added again");
-- level up: rank 5 slots appear -> trigger adds the rank 5 gift
set(S .. ".availablelevel5", 3);
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 1 and string.find(aAdded[1], "Fifth Spell", 1, true), "new slot rank: rank 5 gift added");
-- Greater Bloodline feat
set(C .. ".featlist.id-00002.name", "Greater Bloodline");
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 1 and string.find(aAdded[1], "Kin Storm", 1, true), "Greater Bloodline: greater focus spell added");
-- spell record missing: marked, reported, not retried until the button
set(S .. ".availablelevel6", 2); DB.setValue(row(7), "name", "string", "Missing Spell");
local _, aF = syncCharacter(DB.findNode(C));
check(#aF == 1 and DB.getValue(row(7), "addfail", 0) == 1, "missing spell reported once");
check(string.find(getRowInfo(row(7)).sStatus, "not found in the loaded modules", 1, true) ~= nil, "row status says not found");
nCalls = #aAutoCalls; syncCharacter(DB.findNode(C)); check(#aAutoCalls == nCalls, "not retried by itself");
DB.setValue(row(7), "name", "string", "Sixth Spell"); onRowEdited(row(7));
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 1, "after fixing the name it is added");
-- autoadd off: the trigger path does nothing (syncCharacter itself still works for the button)
DB.setValue(DB.findNode(C .. ".sb_bloodline"), "autoadd", "number", 0);
check(DB.getValue(DB.findNode(C .. ".sb_bloodline"), "autoadd", 1) == 0, "autoadd can be turned off");

-- Trigger path skips the cantrip, rank-1 and initial focus rows (the ruleset grants those itself)
DB.setValue(DB.findNode(C .. ".sb_bloodline"), "autoadd", "number", 1);
for _, l in ipairs(DB.getChildList(S .. ".levels")) do
	for _, v in ipairs(DB.getChildList(l, "spells")) do if string.find(DB.getValue(v, "name", ""), "Test Bolt") then DB.deleteNode(v) end end
end
DB.setValue(row(2), "added", "number", 0);
nCalls = #aAutoCalls;
fire("charsheet.*.spellset.*.availablelevel4", S .. ".availablelevel4");
check(#aAutoCalls == nCalls and DB.getValue(row(2), "added", 0) == 0, "trigger doesn't add the rank-1 gift");
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded >= 1 and string.find(table.concat(aAdded, ";"), "Test Bolt", 1, true), "window / sync still adds it: " .. table.concat(aAdded, "; "));
-- an error inside the automation doesn't leave auto-add switched off
local fAuto = AutomationManager.processAutomation;
AutomationManager.processAutomation = function() error("boom") end;
DB.setValue(row(3), "added", "number", 0); set(S .. ".levels.level2.spells.id-00009.name", "x");
for _, v in ipairs(DB.getChildList(S .. ".levels.level2.spells")) do if DB.getValue(v, "name", "") == "Second Spell" then DB.deleteNode(v) end end
syncCharacter(DB.findNode(C));
AutomationManager.processAutomation = fAuto;
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 1, "after an automation error the next sync works");
-- Sorcerer Dedication (no Sorcerer class): initial bloodline spell needs Basic Bloodline Spell
DB.setValue(DB.findNode(C .. ".classes.id-00001"), "name", "string", "Wizard");
check(not getRowInfo(row(11)).bAvailable and string.find(getRowInfo(row(11)).sStatus, "Basic Bloodline Spell", 1, true), "dedication: initial focus needs the feat");
set(C .. ".featlist.id-00003.name", "Basic Bloodline Spell");
check(getRowInfo(row(11)).bAvailable, "dedication with the feat: available");
check(not getRowInfo(row(3)).bAvailable and string.find(getRowInfo(row(3)).sStatus, "may choose", 1, true) ~= nil, "dedication: gifts only listed");
for i = 1, 4 do DB.setValue(row(i), "added", "number", 0) end
for _, r in ipairs({ 2, 3 }) do for _, v in ipairs(DB.getChildList(S .. ".levels.level" .. r .. ".spells")) do DB.deleteNode(v) end end
nCalls = #aAutoCalls; syncCharacter(DB.findNode(C));
local bGift = false; for i = nCalls + 1, #aAutoCalls do bGift = bGift or string.find(aAutoCalls[i], "|Sorcerer|", 1, true) ~= nil end
check(not bGift, "dedication: no gift is added");
DB.setValue(DB.findNode(C .. ".classes.id-00001"), "name", "string", "Sorcerer");
-- A player's machine without the module: tried, but not remembered as missing
Session.IsHost = false; local fYes = AutomationManager.processAutomation; AutomationManager.processAutomation = function() return "unable" end
local _, aNo = syncCharacter(DB.findNode(C)); local nFailed = 0;
for i = 1, 13 do nFailed = nFailed + (row(i) and DB.getValue(row(i), "addfail", 0) or 0) end
check(#aNo > 0 and nFailed == 0, "player without the module: nothing blocks the GM's next try");
Session.IsHost = true; AutomationManager.processAutomation = fYes; syncCharacter(DB.findNode(C));

-- Opt-out: /sb off hides everything for this character, keeps the data; /sb on restores
local WK = F .. ".levels.level1.spells.id-00001";   -- Ward of Kin, the initial focus spell
local bClosed = false;
Interface.findWindow = function(c, p) if c == "sorcerer_bloodline" and p == C .. ".sb_bloodline" then return { close = function() bClosed = true end } end return nil end;
local c3 = ctl(); registerHook(c3, DB.findNode(WK)); colorName(c3, DB.findNode(WK));
check(c3.color == "FF8B0000" and isEnabled(DB.findNode(C)), "before off: on, Ward of Kin dark red");
DB.setValue(DB.findNode(C .. ".sb_bloodline"), "autoadd", "number", 1);
fSlash("sb", "off");
check(DB.getValue(DB.findNode(C), "sb_enabled", 1) == 0 and string.find(last(), "is off for Alice", 1, true) ~= nil and string.find(last(), "reopen") == nil, "/sb off (live, no reopen hint): " .. last());
check(not isEnabled(DB.findNode(C)) and not showButton(DB.findNode(S)) and not showButton(DB.findNode(F)), "off: no button");
check(c3.color == nil and not isBloodlineSpell(DB.findNode(WK)) and not isBloodlineSpellPath(WK), "off: dark red removed from open names, no bloodline spells (also for Heightened Cast)");
check(sortCompare(win(L1 .. "id-00002"), win(L1 .. "id-00003")) ~= nil, "off: plain name order, never nil");
check(bClosed, "off: open Bloodline window closed");
check(#DB.getChildList(C .. ".sb_bloodline.entries") == 13 and DB.getValue(C .. ".sb_bloodline.name", "") == "Test", "off: bloodline data kept");
set(S .. ".availablelevel7", 2); DB.setValue(row(8), "added", "number", 0); DB.setValue(row(8), "addfail", "number", 0);
nCalls = #aAutoCalls; local nSys = #aSys;
fire("charsheet.*.spellset.*.availablelevel7", S .. ".availablelevel7");
fire("charsheet.*.featlist.*.name", C .. ".featlist.id-00002.name");
check(#aAutoCalls == nCalls and #aSys == nSys, "off: level-up and feat triggers add nothing, no chat");
aAdded = syncCharacter(DB.findNode(C)); check(#aAdded == 0 and #aAutoCalls == nCalls, "off: syncCharacter adds nothing");
check(string.find(syncFromWindow(DB.findNode(C .. ".sb_bloodline")), "is off", 1, true) ~= nil and #aAutoCalls == nCalls, "off: window sync button refuses");
fSlash("sb", "sync"); check(#aAutoCalls == nCalls and string.find(last(), "is off", 1, true) ~= nil, "off: /sb sync refuses");
fSlash("sb", "strip"); check(string.find(last(), "is off", 1, true) ~= nil, "off: /sb strip refuses");
fSlash("sb", "import"); check(string.find(last(), "is off", 1, true) ~= nil and #DB.getChildList(C .. ".sb_bloodline.entries") == 13, "off: /sb import refuses");
-- someone else's character (client, not owner): refused, nothing changed
Session.IsHost = false; local fOwner = DB.isOwner; DB.isOwner = function() return false end;
check(string.find(setEnabled(DB.findNode(C), true), "your own character", 1, true) ~= nil and DB.getValue(DB.findNode(C), "sb_enabled", 1) == 0, "client can't switch another player's character");
local nE = DB.getValue(row(5), "edited", 0); DB.setValue(row(5), "edited", "number", 0);
onRowEdited(row(5)); check(DB.getValue(row(5), "edited", 0) == 0, "viewer (not owner): a replicated name change writes nothing");
DB.setValue(row(5), "edited", "number", nE);
check(syncFromWindow(DB.findNode(C .. ".sb_bloodline")) == "That is not your character.", "viewer: window sync refused");
Session.IsHost = true; DB.isOwner = fOwner;
fSlash("sb", "on");
check(DB.getValue(DB.findNode(C), "sb_enabled", 0) == 1 and isEnabled(DB.findNode(C)) and showButton(DB.findNode(S)), "/sb on: " .. last());
check(c3.color == "FF8B0000" and isBloodlineSpell(DB.findNode(WK)), "on: dark red back");
fSlash("sb", "off"); fSlash("sb", "");
check(not isEnabled(DB.findNode(C)) and string.find(last(), "is off", 1, true) ~= nil, "explicitly off: /sb doesn't switch it back on");
fSlash("sb", "on");
check(isEnabled(DB.findNode(C)), "/sb on switches it back on");
unregisterHook(c3);
-- /sb on for a character without a bloodline: message, nothing written
set("charsheet.id-00003.name", "Mira");
check(string.find(setEnabled(DB.findNode("charsheet.id-00003"), true), "no bloodline entry", 1, true) ~= nil
	and DB.findNode("charsheet.id-00003.sb_enabled") == nil and DB.findNode("charsheet.id-00003.sb_bloodline") == nil, "on without a bloodline: refused, nothing written");

-- Drop a spell on a row: library link or sheet row, name cleaned
local function drag(sType, node, sClass)
	return { isType = function(t) return t == sType end, getDatabaseNode = function() return node end,
		getShortcutData = function() return sClass or "spelldesc", node and DB.getPath(node) or "" end };
end
set("spell.id-00001.name", "Slow"); set("spell.id-00001.spelltype", "SPELL"); set("spell.id-00001.level", 3);
local bD, sD = setRowFromDrop(row(4), drag("shortcut", DB.findNode("spell.id-00001")));
check(bD and DB.getValue(row(4), "name", "") == "Slow" and DB.getValue(row(4), "edited", 0) == 1 and DB.getValue(row(4), "added", 1) == 0,
	"library drop sets the name, marks edited, resets added: " .. tostring(sD));
set(S .. ".levels.level5.spells.id-00007.name", "(B) Haste (Rank 5)");
bD = setRowFromDrop(row(4), drag("spellmove", DB.findNode(S .. ".levels.level5.spells.id-00007")));
check(bD and DB.getValue(row(4), "name", "") == "Haste", "sheet drop: '(B) Haste (Rank 5)' -> 'Haste'");
set("spell.id-00002.name", "Kin Shield"); set("spell.id-00002.spelltype", "FOCUS");
local _, sNote = setRowFromDrop(row(4), drag("shortcut", DB.findNode("spell.id-00002")));
check(string.find(sNote, "is a focus spell", 1, true) ~= nil, "focus spell on a gift row: note");
_, sNote = setRowFromDrop(row(11), drag("shortcut", DB.findNode("spell.id-00001")));
check(string.find(sNote, "not a focus spell", 1, true) ~= nil, "gift spell on a focus row: note");
set("item.id-00001.name", "Sword");
local bBad, sBad = setRowFromDrop(row(4), drag("shortcut", DB.findNode("item.id-00001"), "item"));
check(not bBad and string.find(sBad, "Drop a spell here", 1, true) and DB.getValue(row(4), "name", "") == "Kin Shield", "non-spell drop refused, row unchanged");

-- Incomplete text: message names how many were read
set(C .. ".specialabilitylist.id-00002.text", "<p><b>Sorcerous Gifts </b>cantrip: spark; 1st: test bolt</p>");
local _, sMsg = importBloodline(DB.findNode(C));
check(string.find(sMsg, "read 3 of 13", 1, true) == nil and string.find(sMsg, "read 2 of 13", 1, true) ~= nil, "partial read reported: " .. sMsg);
-- No bloodline: message
set("charsheet.id-00002.name", "Bob");
local nodeNone, sNone = importBloodline(DB.findNode("charsheet.id-00002"));
check(nodeNone == nil and string.find(sNone, "no bloodline entry", 1, true), "no bloodline: " .. sNone);

-- Off by default: bloodline data from an older version without sb_enabled is not enough
DB.deleteNode(DB.findNode(C .. ".sb_enabled"));
check(DB.findNode(C .. ".sb_bloodline") ~= nil and not isEnabled(DB.findNode(C)), "sb_bloodline without sb_enabled: off");

check(enabledPath(DB.findNode(C)) == C .. ".sb_enabled" and enabledPath(nil) == nil, "enabledPath for live sheet controls");

-- Remarks in brackets, gifts at another rank, deleted spells, the dedication's feat
local V = "charsheet.id-00066"; local VS = V .. ".spellset.id-00001"; local VF = V .. ".spellset.id-00002";
set(V .. ".name", "Eve"); set(V .. ".level", 13); set(V .. ".classes.id-00001.name", "Sorcerer");
set(VS .. ".label", "Sorcerer"); set(VF .. ".label", "Bloodline");
for r = 1, 7 do set(VS .. ".availablelevel" .. r, 3); set(VS .. ".levels.level" .. r .. ".level", r); newChild(DB.findNode(VS .. ".levels.level" .. r), "spells") end
set(V .. ".specialabilitylist.id-00001.name", "Test (Bloodline)"); set(V .. ".specialabilitylist.id-00001.subcategory", "Bloodline");
set(V .. ".specialabilitylist.id-00001.text", "<p><b>Sorcerous Gifts</b> 3rd: zip; 6th: wyrm shape (wyrm must match your patron)</p>");
set(VS .. ".levels.level6.spells.id-00001.name", "Wyrm Shape");
set(VS .. ".levels.level5.spells.id-00001.name", "Zip");
local tAuto = {};
AutomationManager = { processAutomation = function(nodeChar, nodeRow)
	local s = DB.getValue(nodeRow, "automation", ""); table.insert(tAuto, s);
	local sName, nRank = string.match(s, "add ([^|]+)|[^|]+|(%d+)");
	set(VS .. ".levels.level" .. nRank .. ".spells.id-77.name", sName); return "yes" end };
local sOn = setEnabled(DB.findNode(V), true);
check(string.find(sOn, "Not on the sheet yet: Zip;", 1, true) ~= nil, "/sb on names what is missing: " .. sOn);
syncAndReport(DB.findNode(V), true);
check(#tAuto == 1 and string.find(tAuto[1], "add Zip|Sorcerer|3", 1, true) ~= nil, "Zip known at rank 5: the rank-3 gift is added; no second Wyrm Shape");
check(isBloodlineSpell(DB.findNode(VS .. ".levels.level6.spells.id-00001")), "name without the remark is recognised");
DB.deleteNode(DB.findNode(VS .. ".levels.level6.spells.id-00001"));
DB.deleteNode(DB.findNode(VS .. ".levels.level3.spells.id-77"));
tAuto = {}; importBloodline(DB.findNode(V)); syncAndReport(DB.findNode(V), true);
check(#tAuto == 0, "read again: deleted spells don't come back");
for _, v in pairs(DB.getChildList(V .. ".sb_bloodline.entries")) do DB.setValue(v, "added", "number", 0) end
syncAndReport(DB.findNode(V), true);
local bWyrm = false; for _, s in ipairs(tAuto) do if string.find(s, "add Wyrm Shape|", 1, true) then bWyrm = true end end
check(bWyrm, "added without the remark in the name");
set(VS .. ".levels.level3.spells.id-90.name", "Moth (AE)");
set(VS .. ".levels.level3.spells.id-91.name", "alarm"); set(VS .. ".levels.level3.spells.id-92.name", "Bless");
setEnabled(DB.findNode(V), false);
check(sortCompare(win(VS .. ".levels.level3.spells.id-92"), win(VS .. ".levels.level3.spells.id-91")) == true, "off: alarm before Bless");

print(nFail == 0 and "ALL OK" or (nFail .. " FAILED"));
os.exit(nFail == 0 and 0 or 1);
