-- Sorcerer Bloodline v0.1.
--
-- Reads the bloodline a sorcerer chose (the sheet's special ability entry "<Name> (Bloodline)",
-- copied from the module's bloodline record) and parses its description:
--   "Sorcerous Gifts"  cantrip: <name>; 1st: <name>; ... 9th: <name>
--   "Bloodline Spells" initial: <name>; advanced: <name>; greater: <name>
-- (same layout in the paid Player Core 2 module and the free ORC module; checked on all 18
-- bloodlines). The automation string of the entry names the spell classes it creates:
--   [SPELLCLASS add spontaneous|<spell class>|...] and [SPELLCLASS add focus|<focus class>|...].
--
-- The parsed list is stored on the character (charsheet.<id>.sb_bloodline: name, spellclass,
-- focusclass, entries.<id> = kind, rank, tier, name, order, edited) and shown in the Bloodline
-- window, where the names can be edited. Entries the character can't have yet are greyed out:
-- spells above the highest slot rank of the spell class, and the advanced / greater bloodline
-- spells without the Advanced Bloodline / Greater Bloodline feat.
--
-- On the Actions tab, spells of the spell class and the focus class whose name matches an entry
-- are drawn in dark red (a hook control merged into spell_header) and listed first in their rank
-- (onSortCompare on spell_level's spell list). Heightened Cast copies
-- ("<name> (Rank N)") match too. Heightened Cast's window colours bloodline spells the same way
-- when this extension is loaded (it checks for SorcererBloodline). No ruleset function is wrapped.
--
-- Opt-in per character, off by default: sb_enabled = 1 (set by /sb on or by opening the
-- window on one's own character) and the character has sb_bloodline. /sb off sets
-- sb_enabled = 0: the data stays, but the character then gets no button, no dark red, no sort
-- change and no automatic adds.

local SLASH = "sb";
local COLOR = "FF8B0000";
local RANK_KEYS = { "1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th" };
local FOCUS_TIERS = { "initial", "advanced", "greater" };
local FOCUS_FEAT = { advanced = "advanced bloodline", greater = "greater bloodline" };

--
-- Helpers
--

local function trim(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"));
end

local function say(s)
	ChatManager.SystemMessage("Bloodline: " .. s);
end

-- Lower case, without leading marks ("*", "~", "(B)", "(S)") and trailing brackets: "(Rank N)", "(S)", or
-- a remark of the module ("Dragon Form (...)"). "(AE)" stays: that copy is temporary and doesn't
-- replace the gift.
local function normName(s)
	s = string.lower(trim(s));
	local nPrev = -1;
	while nPrev ~= #s do
		nPrev = #s;
		s = string.gsub(s, "^[%s%*~]+", "");
		s = string.gsub(s, "^%b()%s*", "");
	end
	local n = 1;
	while n > 0 and not string.find(s, "%(ae%)$") do
		s, n = string.gsub(s, "%s*%b()$", "");
	end
	return trim(s);
end

-- "glutton's jaws" -> "Glutton's Jaws", "wall of fire" -> "Wall of Fire"
local SMALL_WORDS = { ["of"] = true, ["the"] = true, ["and"] = true, ["a"] = true, ["an"] = true,
	["to"] = true, ["in"] = true, ["on"] = true, ["for"] = true, ["with"] = true };
local function titleCase(s)
	local bFirst = true;
	return (string.gsub(trim(s), "(%a)([%w']*)", function(a, b)
		local sWord = a .. b;
		if not bFirst and SMALL_WORDS[string.lower(sWord)] then
			return string.lower(sWord);
		end
		bFirst = false;
		return string.upper(a) .. b;
	end));
end

local function charAbove(node)
	while node do
		if string.match(DB.getPath(node), "^charsheet%.[^%.]+$") then
			return node;
		end
		node = DB.getParent(node);
	end
	return nil;
end

-- Path of the character's on/off field, for sheet controls that follow on|off live.
function enabledPath(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar and (DB.getPath(nodeChar) .. ".sb_enabled") or nil;
end

-- entry -> spells -> levelN -> levels (or hc_levels) -> class
local function classOf(nodeSpell)
	local node = nodeSpell;
	for _ = 1, 4 do
		node = node and DB.getParent(node);
	end
	return node;
end

local function isSpellEntry(nodeSpell)
	return nodeSpell ~= nil and string.match(DB.getPath(nodeSpell),
		"^charsheet%.[^%.]+%.spellset%.[^%.]+%.[%w_]*levels%.level%d+%.spells%.[^%.]+$") ~= nil;
end

--
-- Parsing
--

-- Parses a bloodline description (formatted text with tags). Returns a table with the keys
-- cantrip, 1st..9th, initial, advanced, greater (only those found), all names in lower case.
function parseBloodlineText(sText)
	local t = {};
	sText = string.gsub(sText or "", "\r?\n", " ");
	for sLabel, sRest in string.gmatch(sText, "<b>%s*(.-)%s*</b>(.-)</p>") do
		local sL = string.lower(sLabel);
		if string.find(sL, "^sorcerous gifts") or string.find(sL, "^granted spells") or string.find(sL, "^bloodline spells") then
			sRest = string.gsub(sRest, "<[^>]+>", "");
			for sPart in string.gmatch(sRest .. ";", "([^;]*);") do
				local sKey, sName = string.match(sPart, "^%s*([%w]+)%s*:%s*(.-)%s*$");
				if sKey and sName ~= "" then
					t[string.lower(sKey)] = string.lower(sName);
				end
			end
		end
	end
	return t;
end

-- The spell class and the focus class the bloodline creates (from its automation string).
function parseClasses(sAutomation)
	local sSpell = string.match(sAutomation or "", "%[SPELLCLASS add spontaneous|([^|%]]+)");
	local sFocus = string.match(sAutomation or "", "%[SPELLCLASS add focus|([^|%]]+)");
	return trim(sSpell or "Sorcerer"), trim(sFocus or "Bloodline");
end

-- The bloodline entry on a character sheet, or nil.
function findBloodlineEntry(nodeChar)
	for _, v in pairs(DB.getChildList(nodeChar, "specialabilitylist")) do
		local sName = DB.getValue(v, "name", "");
		if DB.getValue(v, "subcategory", "") == "Bloodline" or string.match(sName, "%(Bloodline%)%s*$") then
			if string.match(sName, "%(Bloodline%)%s*$") or string.find(DB.getValue(v, "text", ""), "Sorcerous Gifts", 1, true) then
				return v;
			end
		end
	end
	return nil;
end

local function bloodlineName(nodeEntry)
	return trim(string.gsub(DB.getValue(nodeEntry, "name", ""), "%s*%(Bloodline%)%s*$", ""));
end

--
-- Stored list
--

local function dataNode(nodeChar)
	return DB.getChild(nodeChar, "sb_bloodline");
end

-- (Re)reads the bloodline entry into charsheet.<id>.sb_bloodline, replacing the list.
-- Returns the data node, or nil and a message.
function importBloodline(nodeChar)
	if not nodeChar then
		return nil, "no character.";
	end
	if not Session.IsHost and not DB.isOwner(nodeChar) then
		return nil, "that is not your character.";
	end
	local nodeEntry = findBloodlineEntry(nodeChar);
	if not nodeEntry then
		return nil, DB.getValue(nodeChar, "name", "?") .. " has no bloodline entry (a special ability named '<Name> (Bloodline)').";
	end
	local t = parseBloodlineText(DB.getValue(nodeEntry, "text", ""));
	local sSpellClass, sFocusClass = parseClasses(DB.getValue(nodeEntry, "automation", ""));
	local nodeData = DB.createChild(nodeChar, "sb_bloodline");
	DB.setValue(nodeData, "name", "string", bloodlineName(nodeEntry));
	DB.setValue(nodeData, "spellclass", "string", sSpellClass);
	DB.setValue(nodeData, "focusclass", "string", sFocusClass);
	if DB.getValue(nodeData, "autoadd", nil) == nil then
		DB.setValue(nodeData, "autoadd", "number", 1);
	end
	local nodeList = DB.createChild(nodeData, "entries");
	-- A spell added before stays marked as added: one the player deleted doesn't come back.
	local tAdded = {};
	local function rowKey(sKind, nRank, sTier, sName)
		return sKind .. "|" .. nRank .. "|" .. (sTier or "") .. "|" .. normName(sName);
	end
	for _, v in pairs(DB.getChildList(nodeList)) do
		if DB.getValue(v, "added", 0) == 1 then
			tAdded[rowKey(DB.getValue(v, "kind", ""), DB.getValue(v, "rank", 0), DB.getValue(v, "tier", ""), DB.getValue(v, "name", ""))] = true;
		end
		DB.deleteNode(v);
	end
	local nOrder, nFound = 0, 0;
	local function add(sKind, nRank, sTier, sName)
		nOrder = nOrder + 1;
		local nodeRow = DB.createChild(nodeList);
		DB.setValue(nodeRow, "kind", "string", sKind);
		DB.setValue(nodeRow, "rank", "number", nRank);
		DB.setValue(nodeRow, "tier", "string", sTier or "");
		DB.setValue(nodeRow, "name", "string", sName and titleCase(sName) or "");
		DB.setValue(nodeRow, "order", "number", nOrder);
		DB.setValue(nodeRow, "edited", "number", 0);
		DB.setValue(nodeRow, "added", "number", (sName and tAdded[rowKey(sKind, nRank, sTier, sName)]) and 1 or 0);
		if sName then
			nFound = nFound + 1;
		end
	end
	add("cantrip", 0, nil, t["cantrip"]);
	for n, sKey in ipairs(RANK_KEYS) do
		add("spell", n, nil, t[sKey]);
	end
	for _, sTier in ipairs(FOCUS_TIERS) do
		add("focus", 0, sTier, t[sTier]);
	end
	refreshNames(DB.getPath(nodeChar));
	if nFound < 13 then
		return nodeData, "read " .. nFound .. " of 13 spells from the " .. bloodlineName(nodeEntry)
			.. " description; fill in the empty rows in the window.";
	end
	return nodeData, "read all 13 spells of the " .. bloodlineName(nodeEntry) .. " bloodline.";
end

local function ensureData(nodeChar)
	local nodeData = dataNode(nodeChar);
	if nodeData and #DB.getChildList(nodeData, "entries") > 0 then
		return nodeData;
	end
	return importBloodline(nodeChar);
end

-- Whether the extension is on for a character (or any node on its sheet): it has bloodline data
-- and was switched on (sb_enabled = 1; characters from before sb_enabled existed need /sb on).
function isEnabled(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar ~= nil and dataNode(nodeChar) ~= nil and DB.getValue(nodeChar, "sb_enabled", 0) == 1;
end

local OFF_MSG = "Sorcerer Bloodline is off for this character; /sb on switches it on.";

-- Switches a character on or off; returns a message. Off keeps the bloodline list and every
-- spell already on the sheet; it only stops showing, colouring, sorting and adding.
function setEnabled(nodeChar, bOn)
	if not nodeChar then
		return "no character.";
	end
	if not Session.IsHost and not DB.isOwner(nodeChar) then
		return "you can only switch your own character.";
	end
	local sName = DB.getValue(nodeChar, "name", "?");
	if bOn then
		local nodeData, sMsg = ensureData(nodeChar);
		if not nodeData then
			return sMsg;
		end
		DB.setValue(nodeChar, "sb_enabled", "number", 1);
		refreshNames(DB.getPath(nodeChar));
		return "Sorcerer Bloodline is on for " .. sName .. ": Bloodline button in the sorcerer spell class header, bloodline spells in dark red."
			.. missingText(nodeChar, nodeData);
	end
	DB.setValue(nodeChar, "sb_enabled", "number", 0);
	refreshNames(DB.getPath(nodeChar));
	local nodeData = dataNode(nodeChar);
	if nodeData and Interface.findWindow then
		local w = Interface.findWindow("sorcerer_bloodline", DB.getPath(nodeData));
		if w then
			w.close();
		end
	end
	return "Sorcerer Bloodline is off for " .. sName .. ": no button, no dark red names, no bloodline-first order and no automatic adds."
		.. " Your bloodline list and the spells already on the sheet stay; /sb on brings everything back.";
end

local function findClass(nodeChar, sLabel)
	sLabel = string.lower(trim(sLabel));
	for _, v in pairs(DB.getChildList(nodeChar, "spellset")) do
		if string.lower(trim(DB.getValue(v, "label", ""))) == sLabel then
			return v;
		end
	end
	return nil;
end

local function hasFeat(nodeChar, sFeat)
	for _, v in pairs(DB.getChildList(nodeChar, "featlist")) do
		if string.lower(trim(DB.getValue(v, "name", ""))) == sFeat then
			return true;
		end
	end
	return false;
end

local function availableSlots(nodeClass, nRank)
	local n = DB.getValue(nodeClass, "availablelevel" .. nRank, 0);
	local nMod = DB.getValue(nodeClass, "slotstatmod", 0);
	if nMod > 0 and n > 0 then
		n = n + nMod;
	end
	return n;
end

-- Whether Sorcerer is one of the character's classes (else the bloodline comes from the
-- Sorcerer Dedication archetype).
local function isSorcerer(nodeChar)
	for _, v in pairs(DB.getChildList(nodeChar, "classes")) do
		if string.lower(trim(DB.getValue(v, "name", ""))) == "sorcerer" then
			return true;
		end
	end
	return false;
end

-- Whether the bloodline comes from the Sorcerer Dedication. That grants no sorcerous gifts (cantrip and
-- one spell per rank): the player chooses the spells for the archetype's slots.
local function isArchetype(nodeChar)
	return #DB.getChildList(nodeChar, "classes") > 0 and not isSorcerer(nodeChar);
end

-- Whether the character can have this entry yet, and why not.
local function availability(nodeChar, nodeData, nodeRow)
	local sKind = DB.getValue(nodeRow, "kind", "");
	if (sKind == "cantrip" or sKind == "spell") and isArchetype(nodeChar) then
		return false, "not granted by Sorcerer Dedication; you may choose it";
	end
	if sKind == "spell" then
		local nRank = DB.getValue(nodeRow, "rank", 0);
		local nodeClass = findClass(nodeChar, DB.getValue(nodeData, "spellclass", ""));
		if nodeClass then
			if availableSlots(nodeClass, nRank) > 0 then
				return true, "";
			end
			return false, "no rank-" .. nRank .. " slots yet";
		end
		-- No spell class on the sheet: sorcerers get rank N spells at level 2N-1.
		if DB.getValue(nodeChar, "level", 0) >= 2 * nRank - 1 then
			return true, "";
		end
		return false, "needs level " .. (2 * nRank - 1);
	elseif sKind == "focus" then
		local sTier = DB.getValue(nodeRow, "tier", "");
		local sFeat = FOCUS_FEAT[sTier];
		-- Archetype (Sorcerer Dedication): the initial bloodline spell comes with a feat too.
		if sTier == "initial" and not isSorcerer(nodeChar) then
			sFeat = "basic bloodline spell";
		end
		if sFeat and not hasFeat(nodeChar, sFeat) then
			return false, "needs the " .. titleCase(sFeat) .. " feat";
		end
	end
	return true, "";
end

-- Whether a row's spell is in the class's lists. A gift of rank N must be in the rank-N list: the same
-- spell learned at another rank doesn't replace it, nor does a heightened copy (hc_copy).
local function onSheet(nodeClass, nodeRow)
	local sNorm = normName(DB.getValue(nodeRow, "name", ""));
	local nRank = (DB.getValue(nodeRow, "kind", "") == "spell") and DB.getValue(nodeRow, "rank", 0) or nil;
	for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
		if not nRank or DB.getName(nodeLevel) == "level" .. nRank then
			for _, v in pairs(DB.getChildList(nodeLevel, "spells")) do
				if DB.getValue(v, "hc_copy", 0) ~= 1 and normName(DB.getValue(v, "name", "")) == sNorm then
					return true;
				end
			end
		end
	end
	return false;
end

-- For /sb on: the available bloodline spells that aren't on the sheet and were never added.
function missingText(nodeChar, nodeData)
	local aMissing = {};
	for _, nodeRow in pairs(DB.getChildList(nodeData, "entries")) do
		local sName = trim(DB.getValue(nodeRow, "name", ""));
		local sClass = DB.getValue(nodeData, (DB.getValue(nodeRow, "kind", "") == "focus") and "focusclass" or "spellclass", "");
		local nodeClass = findClass(nodeChar, sClass);
		if sName ~= "" and nodeClass and DB.getValue(nodeRow, "added", 0) == 0 and not onSheet(nodeClass, nodeRow)
				and (availability(nodeChar, nodeData, nodeRow)) then
			table.insert(aMissing, sName);
		end
	end
	if #aMissing == 0 then
		return "";
	end
	return " Not on the sheet yet: " .. table.concat(aMissing, ", ") .. "; /sb (the window) or /sb sync adds them.";
end

local function rankLabel(nodeRow)
	local sKind = DB.getValue(nodeRow, "kind", "");
	if sKind == "cantrip" then
		return "Cantrip";
	elseif sKind == "focus" then
		return "Focus";
	end
	return "Rank " .. DB.getValue(nodeRow, "rank", 0);
end

local function kindLabel(nodeRow)
	local sKind = DB.getValue(nodeRow, "kind", "");
	if sKind == "focus" then
		return titleCase(DB.getValue(nodeRow, "tier", ""));
	elseif sKind == "cantrip" then
		return "Gift";
	end
	return "Gift";
end

--
-- Window (sorcerer_bloodline.xml). Global functions, called as SorcererBloodline.x.
--

-- Opens the window for a character (or any node on its sheet); reads the bloodline first if
-- nothing is stored yet.
function openWindow(nodeAny)
	local nodeChar = charAbove(nodeAny);
	if not nodeChar then
		say("open it from a spell class header of a character sheet, or select your character first.");
		return nil;
	end
	-- Switched off with /sb off: stays off (nothing written, no window).
	if DB.getValue(nodeChar, "sb_enabled", -1) == 0 then
		say(OFF_MSG);
		return nil;
	end
	local nodeData, sMsg = ensureData(nodeChar);
	if not nodeData then
		say(sMsg);
		return nil;
	end
	-- Opening the window on one's own character switches on a character that never chose.
	if DB.getValue(nodeChar, "sb_enabled", 0) ~= 1 and (Session.IsHost or DB.isOwner(nodeChar)) then
		say(setEnabled(nodeChar, true));
	end
	if isEnabled(nodeChar) and DB.getValue(nodeData, "autoadd", 1) == 1 then
		local sSync = syncAndReport(nodeChar, true);
		if sSync ~= "" then
			sMsg = sSync;
		end
	end
	local w = Interface.openWindow("sorcerer_bloodline", DB.getPath(nodeData));
	if w and sMsg and w.setStatus then
		w.setStatus(sMsg);
	end
	return w;
end

-- What a row of the window shows: rank label, kind label, available, reason, on the sheet.
function getRowInfo(nodeRow)
	local nodeData = DB.getChild(nodeRow, "...");
	local nodeChar = nodeData and DB.getParent(nodeData);
	if not nodeChar then
		return nil;
	end
	local bAvail, sReason = availability(nodeChar, nodeData, nodeRow);
	local sClass = (DB.getValue(nodeRow, "kind", "") == "focus") and DB.getValue(nodeData, "focusclass", "") or DB.getValue(nodeData, "spellclass", "");
	local nodeClass = findClass(nodeChar, sClass);
	local sNorm = normName(DB.getValue(nodeRow, "name", ""));
	local sStatus = sReason;
	if bAvail then
		if sNorm == "" then
			sStatus = "empty";
		elseif nodeClass and onSheet(nodeClass, nodeRow) then
			sStatus = "on sheet";
		elseif DB.getValue(nodeRow, "addfail", 0) == 1 then
			sStatus = "not found in the loaded modules; add it by hand";
		else
			sStatus = "not on sheet (" .. sClass .. ")";
		end
	end
	return {
		sRank = rankLabel(nodeRow),
		sKind = kindLabel(nodeRow),
		bAvailable = bAvail,
		sStatus = sStatus,
	};
end

-- Header line of the window.
function getHeader(nodeData)
	local nodeChar = DB.getParent(nodeData);
	local nodeClass = findClass(nodeChar, DB.getValue(nodeData, "spellclass", ""));
	local nTop = 0;
	if nodeClass then
		for n = 1, 10 do
			if availableSlots(nodeClass, n) > 0 then
				nTop = n;
			end
		end
	end
	local s = DB.getValue(nodeChar, "name", "") .. ", level " .. DB.getValue(nodeChar, "level", 0) .. ": "
		.. DB.getValue(nodeData, "name", "") .. " bloodline";
	if nodeClass then
		s = s .. "; " .. DB.getValue(nodeClass, "label", "") .. " slots up to rank " .. nTop;
	end
	return s;
end

-- A name was edited in the window. The name field's onValueChanged also fires on machines that
-- only view the row (a replicated edit), so only the owner or the host writes.
function onRowEdited(nodeRow)
	if nodeRow then
		if Session.IsHost or DB.isOwner(nodeRow) then
			DB.setValue(nodeRow, "edited", "number", 1);
			DB.setValue(nodeRow, "added", "number", 0);
			DB.setValue(nodeRow, "addfail", "number", 0);
		end
		local nodeChar = DB.getChild(nodeRow, "....");
		if nodeChar then
			refreshNames(DB.getPath(nodeChar));
		end
	end
end

-- A spell name without leading marks ("(B)", "(S)", "*", "~") and a trailing "(Rank N)",
-- case kept: "(B) Haste (Rank 5)" -> "Haste".
local function cleanSpellName(s)
	s = trim(s);
	local nPrev = -1;
	while nPrev ~= #s do
		nPrev = #s;
		s = string.gsub(s, "^[%s%*~]+", "");
		s = string.gsub(s, "^%(%a%)%s*", "");
	end
	s = string.gsub(s, "%s*%([Rr]ank %d+%)$", "");
	return trim(s);
end

-- The spell node of a drag: a link from the spell library ("shortcut") or a spell row dragged
-- from a character sheet ("spellmove"). Returns the node, or nil.
local function droppedSpell(draginfo)
	if not draginfo then
		return nil;
	end
	if draginfo.isType("spellmove") then
		return draginfo.getDatabaseNode();
	end
	if draginfo.isType("shortcut") then
		local sClass, sRecord = draginfo.getShortcutData();
		local node = DB.findNode(sRecord or "");
		if node and (string.find(string.lower(sClass or ""), "spell", 1, true)
				or DB.getValue(node, "spelltype", nil) ~= nil or isSpellEntry(node)) then
			return node;
		end
	end
	return nil;
end

-- Window: a spell dropped on a row sets the row's name to that spell's (clean) name.
-- Returns success and a message for the window.
function setRowFromDrop(nodeRow, draginfo)
	if not nodeRow then
		return false;
	end
	if not Session.IsHost and not DB.isOwner(nodeRow) then
		return false, "That is not your character.";
	end
	local nodeSpell = droppedSpell(draginfo);
	if not nodeSpell then
		return false, "Drop a spell here: from the spell library, or a spell row from your character sheet.";
	end
	local sName = cleanSpellName(DB.getValue(nodeSpell, "name", ""));
	if sName == "" then
		return false, "That spell has no name.";
	end
	DB.setValue(nodeRow, "name", "string", sName);
	onRowEdited(nodeRow);
	local sMsg = rankLabel(nodeRow) .. " set to " .. sName .. ".";
	local bFocus = (DB.getValue(nodeRow, "kind", "") == "focus");
	local bFocusSpell = string.upper(DB.getValue(nodeSpell, "spelltype", "")) == "FOCUS";
	if bFocus and not bFocusSpell and DB.getValue(nodeSpell, "spelltype", "") ~= "" then
		sMsg = sMsg .. " Note: this row is a focus spell row, and " .. sName .. " is not a focus spell.";
	elseif not bFocus and bFocusSpell then
		sMsg = sMsg .. " Note: " .. sName .. " is a focus spell; this row is for a sorcerous gift.";
	end
	return true, sMsg;
end

function hasEdits(nodeData)
	for _, v in pairs(DB.getChildList(nodeData, "entries")) do
		if DB.getValue(v, "edited", 0) == 1 then
			return true;
		end
	end
	return false;
end

function reimport(nodeData)
	local _, sMsg = importBloodline(DB.getParent(nodeData));
	return sMsg;
end

--
-- Dark red names on the Actions tab
--

-- Names (normalised) of the stored bloodline spells of a character, by class:
-- { [spellclass lower] = { names }, [focusclass lower] = { names } }.
local function bloodlineNames(nodeChar)
	local nodeData = dataNode(nodeChar);
	if not nodeData then
		return nil;
	end
	local sSpell = string.lower(DB.getValue(nodeData, "spellclass", ""));
	local sFocus = string.lower(DB.getValue(nodeData, "focusclass", ""));
	local t = { [sSpell] = {}, [sFocus] = {} };
	for _, v in pairs(DB.getChildList(nodeData, "entries")) do
		local sNorm = normName(DB.getValue(v, "name", ""));
		if sNorm ~= "" then
			local sClass = (DB.getValue(v, "kind", "") == "focus") and sFocus or sSpell;
			t[sClass][sNorm] = true;
		end
	end
	return t;
end

-- Whether a spell entry (or Heightened Cast copy) is one of its character's bloodline spells.
function isBloodlineSpell(nodeSpell)
	if not isSpellEntry(nodeSpell) then
		return false;
	end
	local nodeChar = charAbove(nodeSpell);
	if not nodeChar or DB.getValue(nodeChar, "sb_enabled", 0) ~= 1 then
		return false;
	end
	local t = bloodlineNames(nodeChar);
	if not t then
		return false;
	end
	local tClass = t[string.lower(trim(DB.getValue(classOf(nodeSpell), "label", "")))];
	return tClass ~= nil and tClass[normName(DB.getValue(nodeSpell, "name", ""))] == true;
end

function isBloodlineSpellPath(sPath)
	return isBloodlineSpell(DB.findNode(sPath or ""));
end

-- Plain table (FG scripts have no setmetatable); entries are removed in unregisterHook (row onClose).
local tColored = {};

-- Colours a name control: dark red for a bloodline spell, default otherwise.
function colorName(ctrl, nodeSpell)
	if not ctrl then
		return;
	end
	-- Only names this extension coloured are reset, so another extension's colour stays.
	if isBloodlineSpell(nodeSpell) then
		ctrl.setColor(COLOR);
		tColored[ctrl] = true;
	elseif tColored[ctrl] then
		ctrl.setColor(nil);
		tColored[ctrl] = nil;
	end
end

-- Registered name controls (spell_header hooks), so edits in the window recolour open sheets.
local tHooks = {};

function registerHook(ctrl, nodeSpell)
	if ctrl and nodeSpell then
		tHooks[ctrl] = DB.getPath(nodeSpell);
	end
end

function unregisterHook(ctrl)
	tHooks[ctrl] = nil;
	tColored[ctrl] = nil;
end

-- The rank's spell list (windowlist) of a spell_header name control:
-- name -> spell_header -> header subwindow -> spell_item -> spells list.
local function listOf(ctrl)
	local ok, wl = pcall(function() return ctrl.window.parentcontrol.window.windowlist; end);
	return ok and wl or nil;
end

-- Re-sorts the rank list that holds a name control (after a rename or a list edit).
function resortList(ctrl)
	local wl = listOf(ctrl);
	if wl and wl.applySort then
		wl.applySort();
	end
end

-- Recolours the open name controls of a character (sCharPath nil: all) and re-sorts their lists.
function refreshNames(sCharPath)
	local tLists = {};
	for ctrl, sPath in pairs(tHooks) do
		if not sCharPath or string.sub(sPath, 1, #sCharPath + 1) == sCharPath .. "." then
			colorName(ctrl, DB.findNode(sPath));
			local wl = listOf(ctrl);
			if wl then
				tLists[wl] = true;
			end
		end
	end
	for wl, _ in pairs(tLists) do
		if wl.applySort then
			wl.applySort();
		end
	end
end

-- Sort order of a rank's spell list (spell_level "spells"): bloodline spells first, then the
-- others; alphabetical within each group, ignoring case and leading marks. FG's onSortCompare is reversed
-- compared to table.sort: true means w1 goes after w2.
-- Characters that don't use this extension (and NPCs) get a plain compare of the names, like the
-- ruleset's own "sortby name". Not nil: what FG does then isn't documented, and the ruleset's
-- comments suggest order by node name, which would unsort everybody's lists.
local function plainCompare(n1, n2)
	if not n1 or not n2 then
		return nil;
	end
	local r1, r2 = DB.getValue(n1, "name", ""), DB.getValue(n2, "name", "");
	local s1, s2 = string.lower(r1), string.lower(r2);
	if s1 ~= s2 then
		return s1 > s2;
	end
	if r1 ~= r2 then
		return r1 > r2;
	end
	return DB.getName(n1) > DB.getName(n2);
end

function sortCompare(w1, w2)
	local n1, n2 = w1.getDatabaseNode(), w2.getDatabaseNode();
	local nodeChar = n1 and charAbove(n1);
	if not nodeChar or not isEnabled(nodeChar) then
		return plainCompare(n1, n2);
	end
	local b1, b2 = isBloodlineSpell(n1), isBloodlineSpell(n2);
	if b1 ~= b2 then
		return b2;
	end
	-- Names without leading marks ("(B)", "(S)", "*"), so marked spells don't jump ahead.
	local s1, s2 = normName(DB.getValue(n1, "name", "")), normName(DB.getValue(n2, "name", ""));
	if s1 ~= s2 then
		return s1 > s2;
	end
	s1, s2 = string.lower(DB.getValue(n1, "name", "")), string.lower(DB.getValue(n2, "name", ""));
	if s1 ~= s2 then
		return s1 > s2;
	end
	return DB.getName(n1) > DB.getName(n2);
end

--
-- Adding bloodline spells when they become available
--
-- Each row gets an automation string in the ruleset's own format, e.g.
-- [SPELL add Haste|Sorcerer|3] or [SPELL add Ancestral Memories|Bloodline|1], and the ruleset's
-- automation runs it (AutomationManager.processAutomation -> CharManager.addSpellToClass: finds
-- the spell in the loaded modules, copies it, parses its actions). That function doesn't check
-- for duplicates, so rows whose spell is already in the class are only marked. A row is added
-- once (added = 1): a spell the player deletes later is not added again. Triggers (host only):
-- a new slot rank in any spell class, a feat name (Advanced / Greater Bloodline), the window,
-- /sb sync. sb_bloodline.autoadd = 0 turns the automatic part off.

local function automationFor(nodeData, nodeRow)
	-- Without the module's remark in brackets: the ruleset would write it into the new entry's name.
	local sName = trim((string.gsub(DB.getValue(nodeRow, "name", ""), "%s*%b()%s*$", "")));
	if sName == "" or string.find(sName, "[%[%]|]") then
		return nil;
	end
	local sKind = DB.getValue(nodeRow, "kind", "");
	if sKind == "focus" then
		return "[SPELL add " .. sName .. "|" .. DB.getValue(nodeData, "focusclass", "") .. "|1]";
	end
	return "[SPELL add " .. sName .. "|" .. DB.getValue(nodeData, "spellclass", "") .. "|" .. DB.getValue(nodeRow, "rank", 0) .. "]";
end

local bSyncing = false;

-- Adds the available bloodline spells that aren't on the sheet yet. Returns the names added and
-- the names not found (spell record missing in the loaded modules).
-- bFromTrigger: called by a level-up / feat trigger. Then the cantrip, the rank-1 spell and the
-- initial bloodline spell are left out: the ruleset's own bloodline automation adds those when
-- the bloodline is chosen, and both adding them would make duplicates. With the Sorcerer Dedication
-- the initial spell comes later, with the Basic Bloodline Spell feat: that one is added here.
local function grantedByRuleset(nodeChar, nodeRow)
	local sKind = DB.getValue(nodeRow, "kind", "");
	return sKind == "cantrip" or (sKind == "spell" and DB.getValue(nodeRow, "rank", 0) == 1)
		or (sKind == "focus" and DB.getValue(nodeRow, "tier", "") == "initial" and isSorcerer(nodeChar));
end

local function syncRows(nodeChar, nodeData, bFromTrigger, aAdded, aFailed)
	for _, nodeRow in ipairs(DB.getChildList(nodeData, "entries")) do
		if DB.getValue(nodeRow, "added", 0) == 0 and DB.getValue(nodeRow, "addfail", 0) == 0
				and not (bFromTrigger and grantedByRuleset(nodeChar, nodeRow)) then
			local sName = trim(DB.getValue(nodeRow, "name", ""));
			local bAvail = availability(nodeChar, nodeData, nodeRow);
			if sName ~= "" and bAvail then
				local sClass = (DB.getValue(nodeRow, "kind", "") == "focus") and DB.getValue(nodeData, "focusclass", "") or DB.getValue(nodeData, "spellclass", "");
				local nodeClass = findClass(nodeChar, sClass);
				if nodeClass and onSheet(nodeClass, nodeRow) then
					DB.setValue(nodeRow, "added", "number", 1);
				elseif nodeClass then
					local sAuto = automationFor(nodeData, nodeRow);
					if sAuto then
						DB.setValue(nodeRow, "automation", "string", sAuto);
						local sResult = AutomationManager.processAutomation(nodeChar, nodeRow, "bloodline");
						if sResult == "yes" and onSheet(nodeClass, nodeRow) then
							DB.setValue(nodeRow, "added", "number", 1);
							table.insert(aAdded, sName .. " (" .. rankLabel(nodeRow) .. ", " .. sClass .. ")");
						else
							-- Only the GM's machine remembers this: a player's may just lack the module.
							if Session.IsHost then
								DB.setValue(nodeRow, "addfail", "number", 1);
							end
							table.insert(aFailed, sName);
						end
					end
				end
			end
		end
	end
end

function syncCharacter(nodeChar, bFromTrigger)
	local aAdded, aFailed = {}, {};
	if bSyncing or not nodeChar or (not Session.IsHost and not DB.isOwner(nodeChar)) then
		return aAdded, aFailed;
	end
	local nodeData = dataNode(nodeChar);
	if not nodeData or not isEnabled(nodeChar) or not (AutomationManager and AutomationManager.processAutomation) then
		return aAdded, aFailed;
	end
	-- Protected, so an error can't leave bSyncing set (that would switch auto-add off until reload).
	bSyncing = true;
	local bOk, sErr = pcall(syncRows, nodeChar, nodeData, bFromTrigger, aAdded, aFailed);
	bSyncing = false;
	if not bOk and Debug then
		Debug.console("Sorcerer Bloodline: error while adding spells: " .. tostring(sErr));
	end
	refreshNames(DB.getPath(nodeChar));
	return aAdded, aFailed;
end

-- Runs a sync and reports it in chat (and returns the text for the window). Global: openWindow,
-- above, calls it.
function syncAndReport(nodeChar, bQuiet, bFromTrigger)
	local aAdded, aFailed = syncCharacter(nodeChar, bFromTrigger);
	local aOut = {};
	if #aAdded > 0 then
		table.insert(aOut, "added to " .. DB.getValue(nodeChar, "name", "?") .. ": " .. table.concat(aAdded, ", ") .. ".");
	end
	if #aFailed > 0 then
		table.insert(aOut, "not found in the loaded modules (add by hand or fix the name in the window): " .. table.concat(aFailed, ", ") .. ".");
	end
	local sMsg = table.concat(aOut, " ");
	if sMsg ~= "" then
		say(sMsg);
	elseif not bQuiet then
		sMsg = "nothing to add: every available bloodline spell is on the sheet.";
		say(sMsg);
	end
	return sMsg;
end

-- Window button.
function syncFromWindow(nodeData)
	local nodeChar = nodeData and DB.getParent(nodeData);
	if not nodeChar then
		return "";
	end
	if not Session.IsHost and not DB.isOwner(nodeChar) then
		return "That is not your character.";
	end
	if not isEnabled(nodeChar) then
		return OFF_MSG;
	end
	-- Rows that failed before get another try (modules may have been loaded since).
	for _, v in pairs(DB.getChildList(nodeData, "entries")) do
		DB.setValue(v, "addfail", "number", 0);
	end
	return syncAndReport(nodeChar, false);
end

-- Database triggers (host): something on a character changed that can make spells available.
-- Only for characters whose player switched the extension on (opened the Bloodline window or
-- used /sb: that creates sb_bloodline); every other character is left alone.
local function onTrigger(node)
	local nodeChar = charAbove(node);
	if not nodeChar or bSyncing then
		return;
	end
	local nodeData = dataNode(nodeChar);
	if nodeData and isEnabled(nodeChar) and DB.getValue(nodeData, "autoadd", 1) == 1 then
		syncAndReport(nodeChar, true, true);
	end
end

local function onFeatName(node)
	local sName = string.lower(trim(DB.getValue(node) or ""));
	if sName == FOCUS_FEAT.advanced or sName == FOCUS_FEAT.greater or sName == "basic bloodline spell" then
		onTrigger(node);
	end
end

--
-- Chat commands
--

local function getCharacter()
	if not Session.IsHost then
		local sId = User.getCurrentIdentity();
		if (sId or "") ~= "" then
			return DB.findNode("charsheet." .. sId);
		end
		return nil;
	end
	local nodeCT = CombatManager.getActiveCT();
	if nodeCT then
		local rActor = ActorManager.resolveActor(nodeCT);
		local nodeActive = rActor and ActorManager.isPC(rActor) and ActorManager.getCreatureNode(rActor) or nil;
		-- A combat tracker entry can outlive its character (deleted and imported again): skip it then.
		if nodeActive and DB.findNode(DB.getPath(nodeActive)) then
			return nodeActive;
		end
	end
	-- Host without an active PC: the one character with a bloodline.
	local nodeFound = nil;
	for _, v in pairs(DB.getChildList("charsheet")) do
		if findBloodlineEntry(v) then
			if nodeFound then
				return nil;
			end
			nodeFound = v;
		end
	end
	return nodeFound;
end

-- Removes the "(B)" mark from the names of bloodline spells (other marks stay).
local function cmdStrip(nodeChar)
	local nodeData = ensureData(nodeChar);
	if not nodeData then
		say("no bloodline on " .. DB.getValue(nodeChar, "name", "?") .. ".");
		return;
	end
	local n = 0;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			for _, v in pairs(DB.getChildList(nodeLevel, "spells")) do
				local sName = DB.getValue(v, "name", "");
				if isBloodlineSpell(v) then
					local sNew = trim(string.gsub(sName, "^([%s%*~]*)%([Bb]%)%s*", "%1"));
					if sNew ~= sName then
						DB.setValue(v, "name", "string", sNew);
						n = n + 1;
					end
				end
			end
		end
	end
	refreshNames(DB.getPath(nodeChar));
	say("removed (B) from " .. n .. " spell names on " .. DB.getValue(nodeChar, "name", "?") .. "; bloodline spells are shown in dark red instead.");
end

local HELP = {
	"Sorcerer Bloodline: your bloodline's spells, in dark red at the top of each rank, added at level up. Off by default. Commands:",
	"/sb  open the Bloodline window; this switches the extension on for your character (afterwards also the button in the sorcerer spell class header). Characters that never used it are not changed.",
	"/sb on | off  switch the extension on or off for your own character (off: no button, no dark red names, no bloodline-first order, no automatic adds; the list and the spells on the sheet stay). Other characters are never changed.",
	"/sb import  read the bloodline description again (replaces the list, edits included)",
	"/sb strip  remove the old (B) mark from bloodline spell names",
	"/sb sync  add every available bloodline spell that isn't on the sheet yet (once switched on, also by itself at level up and when you take Advanced / Greater Bloodline)",
};

function onSlashCommand(_, sParams)
	local sCmd = string.lower(trim(sParams));
	if sCmd == "help" then
		for _, s in ipairs(HELP) do
			say(s);
		end
		return;
	end
	local nodeChar = getCharacter();
	if not nodeChar then
		say(Session.IsHost and "GM: make the PC the active combatant." or "select your character (chat identity) first.");
		return;
	end
	if sCmd == "on" or sCmd == "off" then
		say(setEnabled(nodeChar, sCmd == "on"));
		return;
	end
	if sCmd ~= "" and sCmd ~= "import" and sCmd ~= "strip" and sCmd ~= "sync" then
		say("unknown command; /sb help");
		return;
	end
	-- import, strip and sync only for characters that are switched on (/sb or /sb on).
	if sCmd ~= "" and not isEnabled(nodeChar) then
		say(OFF_MSG);
		return;
	end
	if sCmd == "" then
		openWindow(nodeChar);
	elseif sCmd == "import" then
		local _, sMsg = importBloodline(nodeChar);
		say(sMsg);
	elseif sCmd == "strip" then
		cmdStrip(nodeChar);
	elseif sCmd == "sync" then
		if not dataNode(nodeChar) then
			local nodeData, sMsg = importBloodline(nodeChar);
			if not nodeData then
				say(sMsg);
				return;
			end
		end
		for _, v in pairs(DB.getChildList(nodeChar, "sb_bloodline.entries")) do
			DB.setValue(v, "addfail", "number", 0);
		end
		syncAndReport(nodeChar, false);
	else
		say("unknown command; /sb help");
	end
end

-- Whether the Bloodline button shows in a spell class header: the spell class or focus class
-- of the character's bloodline.
function showButton(nodeClass)
	if not nodeClass or not string.match(DB.getPath(nodeClass), "^charsheet%.") then
		return false;
	end
	local nodeChar = charAbove(nodeClass);
	-- Only after the player switched the extension on (/sb creates sb_bloodline).
	if not nodeChar or not isEnabled(nodeChar) then
		return false;
	end
	local nodeEntry = findBloodlineEntry(nodeChar);
	if not nodeEntry then
		return false;
	end
	local sSpell, sFocus = parseClasses(DB.getValue(nodeEntry, "automation", ""));
	local sLabel = string.lower(trim(DB.getValue(nodeClass, "label", "")));
	return sLabel == string.lower(sSpell) or sLabel == string.lower(sFocus);
end

function onInit()
	Comm.registerSlashHandler(SLASH, onSlashCommand, "[on | off | import | strip | sync | help]");
	if Session.IsHost then
		for n = 1, 10 do
			DB.addHandler("charsheet.*.spellset.*.availablelevel" .. n, "onUpdate", onTrigger);
		end
		DB.addHandler("charsheet.*.featlist.*.name", "onUpdate", onFeatName);
	end
end
