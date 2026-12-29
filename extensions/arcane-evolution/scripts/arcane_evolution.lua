-- Arcane Evolution v0.1.
--
-- The sorcerer feat (Remaster): during daily preparations pick one spell from a list of arcane
-- spells. If it is already in the repertoire it is a signature spell for the day; if not, it
-- joins the repertoire for the day at a rank the player chooses.
--
-- The window (/ae, or the button in the target spell class header) lists every arcane spell the
-- character has (the "pool"):
--   * the target class (the sorcerer repertoire): picking one makes it a signature spell today;
--   * the Arcane Evolution book on the character (ae_book): spell records dropped on the window
--     (the spells learned with Learn a Spell);
--   * only if switched on with /ae others on (ae_others = 1), a house rule: every other spell class
--     whose tradition is arcane (not focus classes): e.g. a wizard dedication's spellbook; a class labelled "Halcyon ..." counts whole, whatever each
--     spell's own traditions (halcyon spells come from all four lists but count as the class's
--     tradition), other classes only with spells that have "arcane" in their traditions (or none
--     recorded: shown as "check").
-- The house rule follows the pre-Remaster feat, where one spellbook held everything arcane.
-- Halcyon spells (no other non-repertoire source) only go up to the highest rank the character has
-- Halcyon slots for.
-- The pick is stored in ae_pick on the character. An added spell is a copy in the target
-- class, rank list N, named "<name> (AE)" (ae_added = 1). The pick stays across overnight rests
-- until the player picks another spell or takes it back (the user's choice: the rules let you
-- choose anew each day, keeping yesterday's spell is less bookkeeping). Then the copy is deleted and a
-- signature mark set by this extension is taken back.
--
-- Opt-in per character: ae_enabled = 1 (/ae on, or opening the window on one's own character).
-- Characters that never switched it on get no node, no button and no change. /ae off takes back the
-- current pick (deletes the copy, removes the signature mark), hides the button and refuses picks and
-- book drops; the book and /ae target stay for when it is switched on again.

local SLASH = "ae";
local SUFFIX = " (AE)";


--
-- Helpers
--

local function trim(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"));
end

local function say(s)
	ChatManager.SystemMessage("Arcane Evolution: " .. s);
end

-- Name for comparing: lower case, marks such as "*", "(S)", "(B)" in front and "(Rank N)",
-- "(AE)" at the end removed, spaces collapsed.
function normName(s)
	s = string.lower(trim(s));
	local sPrev = nil;
	while sPrev ~= s do
		sPrev = s;
		s = trim(string.gsub(s, "^%*+", ""));
		s = trim(string.gsub(s, "^%(%a%)", ""));
		s = trim(string.gsub(s, "%(rank %d+%)$", ""));
		s = trim(string.gsub(s, "%(ae%)$", ""));
	end
	return (string.gsub(s, "%s+", " "));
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
	return nodeChar and (DB.getPath(nodeChar) .. ".ae_enabled") or nil;
end

local function canEdit(node)
	return Session.IsHost or DB.isOwner(node);
end

local function hasTrait(s, sTrait)
	for sPart in string.gmatch(string.lower(s or ""), "[^,%s]+") do
		if sPart == sTrait then
			return true;
		end
	end
	return false;
end

local function hasHeightenedCast()
	return type(HeightenedCast) == "table";
end

local function refreshWindow(nodeChar)
	if not (Interface and Interface.findWindow) then
		return;
	end
	local w = Interface.findWindow("arcane_evolution", "");
	if w and w.getCharacter and w.refresh and (not nodeChar or w.getCharacter() == DB.getPath(nodeChar)) then
		w.refresh();
	end
	if hasHeightenedCast() and HeightenedCast.refreshWindow then
		pcall(HeightenedCast.refreshWindow, nodeChar);
	end
end

--
-- Opt-in
--

function isEnabled(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar ~= nil and DB.getValue(nodeChar, "ae_enabled", 0) == 1;
end

function setEnabled(nodeChar, bOn)
	if not nodeChar then
		return "no character.";
	end
	if not canEdit(nodeChar) then
		return "you can only switch it on or off on your own character.";
	end
	local sTaken = "";
	if not bOn then
		-- Off leaves a clean sheet: the current pick is taken back. ae_enabled = 0 is saved, so
		-- opening the window later doesn't switch it on (like /hc off, /sb off).
		local tPick = clearPick(nodeChar);
		if tPick then
			sTaken = " Today's pick (" .. tPick.sName .. ") was taken back.";
			if tPick.nFreed > 0 then
				sTaken = sTaken .. " " .. tPick.nFreed .. " slot(s) already cast with it today now show as free again.";
			end
		end
		DB.setValue(nodeChar, "ae_enabled", "number", 0);
	else
		DB.setValue(nodeChar, "ae_enabled", "number", 1);
	end
	refreshWindow(nodeChar);
	return "Arcane Evolution is " .. (bOn and "on" or "off") .. " for " .. DB.getValue(nodeChar, "name", "?")
		.. ": the spellbook button in the repertoire's header is " .. (bOn and "shown" or "hidden") .. "." .. sTaken;
end

function hasFeat(nodeChar)
	for _, v in pairs(DB.getChildList(nodeChar, "featlist")) do
		if normName(DB.getValue(v, "name", "")) == "arcane evolution" then
			return true;
		end
	end
	return false;
end

--
-- Spell classes
--

local function isPointsClass(nodeClass)
	return DB.getValue(nodeClass, "castertype", "") == "points";
end

local function isArcaneClass(nodeClass)
	return not isPointsClass(nodeClass) and hasTrait(DB.getValue(nodeClass, "tradition", ""), "arcane");
end

local function isHalcyonClass(nodeClass)
	return string.find(string.lower(DB.getValue(nodeClass, "label", "")), "halcyon", 1, true) ~= nil;
end

local function availableSlots(nodeClass, nRank)
	local nAvail = DB.getValue(nodeClass, "availablelevel" .. nRank, 0);
	local nStatMod = DB.getValue(nodeClass, "slotstatmod", 0);
	if nStatMod > 0 and nAvail > 0 then
		nAvail = nAvail + nStatMod;
	end
	return nAvail;
end

local function maxSlotRank(nodeClass)
	local n = 0;
	for nRank = 1, 10 do
		if availableSlots(nodeClass, nRank) > 0 then
			n = nRank;
		end
	end
	return n;
end

-- The repertoire the pick goes into: ae_target (a class node name) if set and still there, else
-- the spontaneous arcane class labelled "Sorcerer", else the first spontaneous arcane class that
-- is not a Halcyon class.
function getTargetClass(nodeChar)
	if not nodeChar then
		return nil;
	end
	local sTarget = DB.getValue(nodeChar, "ae_target", "");
	if sTarget ~= "" then
		local node = DB.getChild(nodeChar, "spellset." .. sTarget);
		if node then
			return node;
		end
	end
	local nodeFirst = nil;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if DB.getValue(nodeClass, "castertype", "") == "spontaneous" and isArcaneClass(nodeClass)
				and not isHalcyonClass(nodeClass) then
			if string.lower(trim(DB.getValue(nodeClass, "label", ""))) == "sorcerer" then
				return nodeClass;
			end
			nodeFirst = nodeFirst or nodeClass;
		end
	end
	return nodeFirst;
end

function showButton(nodeClass)
	if not nodeClass or not string.match(DB.getPath(nodeClass), "^charsheet%.") or not isEnabled(nodeClass) then
		return false;
	end
	local nodeTarget = getTargetClass(charAbove(nodeClass));
	return nodeTarget ~= nil and DB.getPath(nodeTarget) == DB.getPath(nodeClass);
end

--
-- Spell entries
--

local function isOwnEntry(nodeSpell)
	-- Copies made by this extension or by Heightened Cast, and old HC slot markers, are not spells
	-- of their own.
	return DB.getValue(nodeSpell, "ae_added", 0) ~= 1 and DB.getValue(nodeSpell, "hc_copy", 0) ~= 1
		and DB.getValue(nodeSpell, "hc_marker", 0) ~= 1;
end

local function isCantripNode(nodeSpell, nListRank)
	return string.lower(DB.getValue(nodeSpell, "spelltype", "")) == "cantrip"
		or hasTrait(DB.getValue(nodeSpell, "traits", ""), "cantrip") or nListRank == 0;
end

local function isFocusNode(nodeSpell)
	return string.lower(DB.getValue(nodeSpell, "spelltype", "")) == "focus"
		or hasTrait(DB.getValue(nodeSpell, "traits", ""), "focus");
end

-- Calls fn(nodeSpell, nListRank) for every spell entry of a class.
local function forEachEntry(nodeClass, fn)
	for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
		local nListRank = DB.getValue(nodeLevel, "level", tonumber(string.match(DB.getName(nodeLevel), "%d+") or "") or 0);
		for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
			fn(nodeSpell, nListRank);
		end
	end
end

--
-- The pool
--

-- Row fields: sKey (normalised name), sName, nBase (0 = cantrip), aSources (labels), sSourcePath
-- (the node to copy: a sheet entry or a spell record), sEntryPath (the original entry in the
-- target class, if in the repertoire), bBook (in the AE book), bCheck (traditions unknown),
-- bNotArcane (only in non-Halcyon classes whose traditions lack arcane), bSignature (already a
-- signature spell in the target class).
local function rowFor(t, sKey, sName)
	local r = t[sKey];
	if not r then
		r = { sKey = sKey, sName = trim(sName), nBase = nil, aSources = {}, tSources = {}, bNotArcane = true };
		t[sKey] = r;
	end
	return r;
end

local function addSource(r, sLabel)
	if not r.tSources[sLabel] then
		r.tSources[sLabel] = true;
		table.insert(r.aSources, sLabel);
	end
end

local function baseRankOf(nodeSpell, nListRank, bCantrip)
	if bCantrip then
		return 0;
	end
	local n = DB.getValue(nodeSpell, "level", 0);
	if type(n) ~= "number" or n <= 0 then
		n = nListRank;
	end
	return math.max(n, 1);
end

local function collectPool(nodeChar)
	local t = {};
	local nodeTarget = getTargetClass(nodeChar);
	local sTarget = nodeTarget and DB.getPath(nodeTarget) or "";
	local bOthers = DB.getValue(nodeChar, "ae_others", 0) == 1;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local bTarget = DB.getPath(nodeClass) == sTarget;
		if bTarget or (bOthers and isArcaneClass(nodeClass)) then
			local sLabel = trim(DB.getValue(nodeClass, "label", ""));
			local bHalcyon = isHalcyonClass(nodeClass);
			forEachEntry(nodeClass, function(nodeSpell, nListRank)
				local sName = trim(DB.getValue(nodeSpell, "name", ""));
				local sKey = normName(sName);
				if sKey == "" or not isOwnEntry(nodeSpell) or isFocusNode(nodeSpell) then
					return;
				end
				local bCantrip = isCantripNode(nodeSpell, nListRank);
				local sTrad = DB.getValue(nodeSpell, "traditions", "");
				local bArcane = bTarget or bHalcyon or hasTrait(sTrad, "arcane") or trim(sTrad) == "";
				local r = rowFor(t, sKey, sName);
				local nBase = baseRankOf(nodeSpell, nListRank, bCantrip);
				if bArcane then
					r.bNotArcane = false;
					addSource(r, sLabel);
					-- Halcyon spells can be taken only up to the highest rank the character can
					-- cast Halcyon spells at; another arcane source (not the repertoire) lifts it.
					if bHalcyon and not bTarget then
						r.nHalcyonCap = math.max(r.nHalcyonCap or 0, maxSlotRank(nodeClass));
					elseif not bTarget then
						r.bOtherSource = true;
					end
					if trim(sTrad) == "" and not bTarget and not bHalcyon then
						r.bCheck = true;
					end
				else
					addSource(r, sLabel .. " (not arcane)");
				end
				r.bCantrip = r.bCantrip or bCantrip;
				if bTarget then
					-- The lowest rank list holds the entry that gets the signature mark.
					if not r.nEntryList or nListRank < r.nEntryList then
						r.sEntryPath = DB.getPath(nodeSpell);
						r.nEntryList = nListRank;
					end
					if DB.getValue(nodeSpell, "hc_signature", 0) == 1 and DB.getValue(nodeSpell, "ae_signature", 0) ~= 1 then
						r.bSignature = true;
					end
				end
				if bArcane and (not r.nBase or nBase < r.nBase or not r.sSourcePath) then
					r.nBase = nBase;
					r.sSourcePath = DB.getPath(nodeSpell);
				elseif not r.nBase then
					r.nBase = nBase;
				end
			end);
		end
	end
	for _, v in pairs(DB.getChildList(nodeChar, "ae_book")) do
		local sName = trim(DB.getValue(v, "name", ""));
		local sKey = normName(sName);
		if sKey ~= "" then
			local r = rowFor(t, sKey, sName);
			r.bNotArcane = false;
			r.bBook = true;
			r.bOtherSource = true;
			r.sBookPath = DB.getPath(v);
			addSource(r, "Book");
			local _, sRecord = DB.getValue(v, "link", "", "");
			local bCantrip = DB.getValue(v, "cantrip", 0) == 1;
			r.bCantrip = r.bCantrip or bCantrip;
			local nBase = bCantrip and 0 or math.max(DB.getValue(v, "level", 1), 1);
			if not r.sSourcePath then
				r.sSourcePath = sRecord;
				r.nBase = nBase;
			end
		end
	end
	return t, nodeTarget;
end

-- Ranks an added spell can take: cantrips 0; else from its rank up to 10 (Halcyon-only spells:
-- up to the highest Halcyon rank the character can cast), where the target has slots.
local function addRanks(nodeTarget, r)
	if r.bCantrip then
		return { 0 };
	end
	local a = {};
	local nTop = 10;
	if r.nHalcyonCap and not r.bOtherSource then
		nTop = r.nHalcyonCap;
	end
	for nRank = math.max(r.nBase or 1, 1), nTop do
		if availableSlots(nodeTarget, nRank) > 0 then
			table.insert(a, nRank);
		end
	end
	return a;
end

-- Fills r.sMode ("signature" | "add" | nil), r.sStatus, r.aRanks.
local function judge(r, nodeTarget, tPick)
	r.aRanks = {};
	if tPick and tPick.sKey == r.sKey then
		r.sStatus = "current pick";
		r.bPicked = true;
	end
	if not nodeTarget then
		r.sStatus = r.sStatus or "no sorcerer repertoire found";
		return;
	end
	if r.bNotArcane then
		r.sStatus = r.sStatus or "not an arcane spell";
		return;
	end
	if r.sEntryPath then
		if r.bCantrip then
			r.sStatus = r.sStatus or "in repertoire (cantrip)";
		elseif r.bSignature then
			r.sStatus = r.sStatus or "already a signature spell";
		else
			r.sMode = "signature";
			r.sStatus = r.sStatus or "in repertoire: becomes signature";
		end
		return;
	end
	if not r.sSourcePath or r.sSourcePath == "" then
		r.sStatus = r.sStatus or "no spell record";
		return;
	end
	r.aRanks = addRanks(nodeTarget, r);
	if #r.aRanks == 0 then
		if r.nHalcyonCap and not r.bOtherSource and (r.nBase or 1) > r.nHalcyonCap then
			r.sStatus = r.sStatus or ("above your highest Halcyon rank (" .. r.nHalcyonCap .. ")");
		else
			r.sStatus = r.sStatus or ("no slots at rank " .. (r.nBase or 1) .. " or higher");
		end
		return;
	end
	r.sMode = "add";
	r.sStatus = r.sStatus or (r.bCheck and "check: traditions unknown" or "add to repertoire");
end

local function readPick(nodeChar)
	local nodePick = DB.getChild(nodeChar, "ae_pick");
	if not nodePick or DB.getValue(nodePick, "name", "") == "" then
		return nil;
	end
	return {
		sName = DB.getValue(nodePick, "name", ""),
		sKey = normName(DB.getValue(nodePick, "name", "")),
		sMode = DB.getValue(nodePick, "mode", ""),
		nRank = DB.getValue(nodePick, "rank", 0),
		sEntry = DB.getValue(nodePick, "entry", ""),
		bSetHC = DB.getValue(nodePick, "sethc", 0) == 1,
	};
end

-- Rows for the window, sorted by rank and name. sSearch: all words must be in the name or the
-- sources. bAll: also rows that can't be picked.
function getRows(sCharPath, sSearch, bAll)
	local nodeChar = DB.findNode(sCharPath or "");
	local aOut = {};
	if not nodeChar then
		return aOut;
	end
	local t, nodeTarget = collectPool(nodeChar);
	local tPick = readPick(nodeChar);
	local aWords = {};
	for w in string.gmatch(string.lower(sSearch or ""), "%S+") do
		table.insert(aWords, w);
	end
	for _, r in pairs(t) do
		judge(r, nodeTarget, tPick);
		local sHay = r.sKey .. " " .. string.lower(table.concat(r.aSources, " "));
		local bMatch = true;
		for _, w in ipairs(aWords) do
			if not string.find(sHay, w, 1, true) then
				bMatch = false;
			end
		end
		if bMatch and (bAll or r.sMode or r.bPicked) then
			r.sSort = string.format("%02d|%s", r.nBase or 0, r.sKey);
			r.sSources = table.concat(r.aSources, ", ");
			table.insert(aOut, r);
		end
	end
	table.sort(aOut, function(x, y) return x.sSort < y.sSort; end);
	return aOut;
end

function getHeader(sCharPath)
	local nodeChar = DB.findNode(sCharPath or "");
	if not nodeChar then
		return "No character.";
	end
	local nodeTarget = getTargetClass(nodeChar);
	local s = DB.getValue(nodeChar, "name", "?") .. " - repertoire: "
		.. (nodeTarget and DB.getValue(nodeTarget, "label", "?") or "none found");
	if not hasFeat(nodeChar) then
		s = s .. " - no Arcane Evolution feat on the sheet";
	end
	return s;
end

-- The entry the pick added or marked, found by its mark in the character's own lists: dragging it to
-- another rank or importing the character changes its database path. Returns nil if it is gone.
local function findPickEntry(nodeChar, sMode)
	local sMark = (sMode == "signature") and "ae_signature" or "ae_added";
	local nodeFound = nil;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		forEachEntry(nodeClass, function(nodeSpell)
			if DB.getValue(nodeSpell, sMark, 0) == 1 then
				nodeFound = nodeFound or nodeSpell;
			end
		end);
	end
	return nodeFound;
end

local function needsHC()
	return hasHeightenedCast() and "" or " (casting it at higher ranks needs the Heightened Cast extension)";
end

function getPickText(sCharPath)
	local nodeChar = DB.findNode(sCharPath or "");
	local tPick = nodeChar and readPick(nodeChar);
	if not tPick then
		local sLast = nodeChar and DB.getValue(nodeChar, "ae_last", "") or "";
		return "No spell chosen." .. (sLast ~= "" and ("  (Last: " .. sLast .. ", taken back.)") or "");
	end
	local nodeEntry = findPickEntry(nodeChar, tPick.sMode);
	if not nodeEntry then
		return "Current pick: " .. tPick.sName .. ((tPick.sMode == "signature") and ", but its signature mark was changed by hand." or ", but the spell was deleted from the sheet.")
			.. " Pick it again or choose another.";
	end
	if tPick.sMode == "signature" then
		return "Current pick: " .. tPick.sName .. " is a signature spell" .. needsHC() .. " (stays until you pick another).";
	end
	local nRank = DB.getValue(nodeEntry, "...level", tPick.nRank);
	return "Current pick: " .. tPick.sName .. " is in the repertoire at rank " .. nRank .. " (stays until you pick another).";
end

--
-- Pick and clear
--

local function ensureRankList(nodeClass, nRank)
	local nodeLevels = DB.createChild(nodeClass, "levels");
	local nodeLevel = nodeLevels and DB.createChild(nodeLevels, "level" .. nRank);
	if not nodeLevel then
		return nil;
	end
	if not DB.getChild(nodeLevel, "level") then
		DB.setValue(nodeLevel, "level", "number", nRank);
	end
	return DB.createChild(nodeLevel, "spells");
end

-- The slots cast with an added copy become free when the copy goes; say so.
local function freedText(tPick)
	local n = tPick and tPick.nFreed or 0;
	if n <= 0 then
		return "";
	end
	return " Note: " .. n .. ((n == 1) and " slot" or " slots") .. " already cast with " .. tPick.sName .. " today now show as free again; mark them used by hand.";
end

-- Takes back the current pick: deletes the added copy, removes the signature mark. Keeps the name
-- in ae_last. Returns the old pick or nil.
function clearPick(nodeChar)
	local tPick = nodeChar and readPick(nodeChar);
	if not tPick then
		return nil;
	end
	-- By mark, not by the stored path (see findPickEntry). ae_sethc: this extension set Heightened
	-- Cast's tick; tPick.bSetHC is the same from version 0.2.0 and older.
	tPick.nFreed = 0;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local bChanged = false;
		forEachEntry(nodeClass, function(nodeSpell)
			if DB.getValue(nodeSpell, "ae_added", 0) == 1 then
				tPick.nFreed = tPick.nFreed + DB.getValue(nodeSpell, "cast", 0);
				DB.deleteNode(nodeSpell);
				bChanged = true;
			elseif DB.getValue(nodeSpell, "ae_signature", 0) == 1 then
				DB.setValue(nodeSpell, "ae_signature", "number", 0);
				if tPick.bSetHC or DB.getValue(nodeSpell, "ae_sethc", 0) == 1 then
					DB.setValue(nodeSpell, "hc_signature", "number", 0);
				end
			end
			if DB.getValue(nodeSpell, "ae_sethc", 0) == 1 then
				DB.setValue(nodeSpell, "ae_sethc", "number", 0);
			end
		end);
		if bChanged and SpellManager and SpellManager.updateSpellClassCounts then
			SpellManager.updateSpellClassCounts(nodeClass);
		end
	end
	DB.setValue(nodeChar, "ae_last", "string", tPick.sName);
	local nodePick = DB.getChild(nodeChar, "ae_pick");
	if nodePick then
		DB.deleteNode(nodePick);
	end
	return tPick;
end

local function copySpell(nodeSource, nodeTarget, nRank)
	local nodeList = ensureRankList(nodeTarget, nRank);
	if not nodeList then
		return nil;
	end
	local nodeNew = nil;
	if SpellManager and SpellManager.addSpell then
		-- The ruleset's own add: copies, converts module descriptions, builds the actions. The rank
		-- has slots (checked before), so it does not touch the class's slot counts.
		nodeNew = SpellManager.addSpell(nodeSource, nodeTarget, nRank);
	end
	if not nodeNew then
		nodeNew = DB.createChild(nodeList);
		if not nodeNew then
			return nil;
		end
		DB.copyNode(nodeSource, nodeNew);
	end
	DB.setValue(nodeNew, "name", "string", trim(DB.getValue(nodeSource, "name", "")) .. SUFFIX);
	DB.setValue(nodeNew, "ae_added", "number", 1);
	DB.setValue(nodeNew, "ae_source", "string", DB.getPath(nodeSource));
	DB.setValue(nodeNew, "cast", "number", 0);
	DB.setValue(nodeNew, "prepared", "number", 0);
	DB.setValue(nodeNew, "hc_signature", "number", 0);
	DB.setValue(nodeNew, "ae_signature", "number", 0);
	DB.setValue(nodeNew, "hc_copy", "number", 0);
	return nodeNew;
end

-- Picks the spell with name key sKey (replaces the current pick). nRank: for added spells (default: lowest).
-- Returns a message.
function pick(nodeChar, sKey, nRank)
	if not nodeChar then
		return "no character.";
	end
	if not canEdit(nodeChar) then
		return "that is not your character.";
	end
	if not isEnabled(nodeChar) then
		return "switch it on first: /ae on.";
	end
	local t, nodeTarget = collectPool(nodeChar);
	local r = t[normName(sKey)];
	if not r then
		return "'" .. tostring(sKey) .. "' is not among the arcane spells of " .. DB.getValue(nodeChar, "name", "?") .. ".";
	end
	local tPick = readPick(nodeChar);
	judge(r, nodeTarget, nil);
	if not r.sMode then
		return r.sName .. ": " .. (r.sStatus or "can't be picked") .. ".";
	end
	local nUse = nil;
	if r.sMode == "add" then
		for _, n in ipairs(r.aRanks) do
			if n == nRank then
				nUse = n;
			end
		end
		if nRank and not nUse then
			return r.sName .. ": no rank-" .. nRank .. " slots, or below the spell's rank (" .. table.concat(r.aRanks, ", ") .. ").";
		end
		nUse = nUse or r.aRanks[1];
	end
	-- Before the old pick goes: a spell whose module isn't loaded can't be added.
	local nodeSource = nil;
	if r.sMode == "add" then
		nodeSource = DB.findNode(r.sSourcePath or "");
		if not nodeSource then
			return r.sName .. ": the spell record is not loaded (is its module open?)." .. (tPick and (" " .. tPick.sName .. " stays your pick.") or "");
		end
		-- A book link to a sheet entry can point to another spell later (the entry was deleted).
		if normName(DB.getValue(nodeSource, "name", "")) ~= r.sKey then
			return r.sName .. ": its link now leads to " .. trim(DB.getValue(nodeSource, "name", "?"))
				.. ". Remove it from the book and drop the spell record again.";
		end
	end
	local sFreed = "";
	if tPick then
		sFreed = freedText(clearPick(nodeChar));
	end
	local nodePick = DB.createChild(nodeChar, "ae_pick");
	if r.sMode == "signature" then
		local nodeEntry = DB.findNode(r.sEntryPath);
		local bSetHC = hasHeightenedCast() and DB.getValue(nodeEntry, "hc_signature", 0) ~= 1;
		DB.setValue(nodeEntry, "ae_signature", "number", 1);
		if bSetHC then
			DB.setValue(nodeEntry, "hc_signature", "number", 1);
			DB.setValue(nodeEntry, "ae_sethc", "number", 1);
		end
		DB.setValue(nodePick, "entry", "string", r.sEntryPath);
		DB.setValue(nodePick, "sethc", "number", bSetHC and 1 or 0);
		DB.setValue(nodePick, "rank", "number", r.nBase or 0);
	else
		local nodeNew = copySpell(nodeSource, nodeTarget, nUse);
		if not nodeNew then
			DB.deleteNode(nodePick);
			return r.sName .. ": could not add it to " .. DB.getValue(nodeTarget, "label", "?") .. ".";
		end
		DB.setValue(nodePick, "entry", "string", DB.getPath(nodeNew));
		DB.setValue(nodePick, "rank", "number", nUse);
	end
	DB.setValue(nodePick, "name", "string", r.sName);
	DB.setValue(nodePick, "mode", "string", r.sMode);
	refreshWindow(nodeChar);
	if r.sMode == "signature" then
		return r.sName .. " is a signature spell until you pick another spell" .. needsHC() .. "." .. sFreed;
	end
	return r.sName .. " is in " .. DB.getValue(nodeTarget, "label", "?") .. " at rank " .. nUse
		.. " until you pick another spell." .. sFreed;
end

--
-- The Arcane Evolution book (spells learned with Learn a Spell)
--

-- Adds a dropped spell record (or sheet spell) to ae_book. Returns a message.
function addToBook(nodeChar, sClass, sRecord)
	if not nodeChar or not canEdit(nodeChar) then
		return "that is not your character.";
	end
	if not isEnabled(nodeChar) then
		return "switch it on first: /ae on.";
	end
	local nodeSpell = DB.findNode(sRecord or "");
	if not nodeSpell then
		return "drop a spell (a spell record, or a spell from a sheet).";
	end
	local sName = trim(DB.getValue(nodeSpell, "name", ""));
	-- Temporary entries: this extension's own copy and Heightened Cast's.
	for _, sMark in ipairs({ "ae_added", "hc_copy", "hc_marker" }) do
		if DB.getValue(nodeSpell, sMark, 0) == 1 then
			return sName .. " is a temporary copy; drop the spell record instead.";
		end
	end
	if sName == "" or (sClass ~= "spelldesc" and not DB.getChild(nodeSpell, "traditions")) then
		return "drop a spell (a spell record, or a spell from a sheet).";
	end
	if isFocusNode(nodeSpell) then
		return sName .. " is a focus spell.";
	end
	local sTrad = DB.getValue(nodeSpell, "traditions", "");
	local sNote = "";
	if not hasTrait(sTrad, "arcane") then
		sNote = " Note: its traditions (" .. (trim(sTrad) ~= "" and sTrad or "none") .. ") don't include arcane; ask the GM.";
	end
	for _, v in pairs(DB.getChildList(nodeChar, "ae_book")) do
		if normName(DB.getValue(v, "name", "")) == normName(sName) then
			return sName .. " is already in the book.";
		end
	end
	local nodeBook = DB.createChild(nodeChar, "ae_book");
	local v = nodeBook and DB.createChild(nodeBook);
	if not v then
		return "could not write the book.";
	end
	DB.setValue(v, "name", "string", sName);
	DB.setValue(v, "level", "number", DB.getValue(nodeSpell, "level", 1));
	DB.setValue(v, "cantrip", "number", isCantripNode(nodeSpell, -1) and 1 or 0);
	DB.setValue(v, "traditions", "string", sTrad);
	DB.setValue(v, "link", "windowreference", "spelldesc", DB.getPath(nodeSpell));
	refreshWindow(nodeChar);
	return sName .. " added to the Arcane Evolution book." .. sNote;
end

function removeFromBook(nodeChar, sName)
	if not nodeChar or not canEdit(nodeChar) then
		return "that is not your character.";
	end
	for _, v in pairs(DB.getChildList(nodeChar, "ae_book")) do
		if normName(DB.getValue(v, "name", "")) == normName(sName) then
			DB.deleteNode(v);
			refreshWindow(nodeChar);
			return trim(sName) .. " removed from the book (the current pick, if it was this spell, stays until you pick another).";
		end
	end
	return trim(sName) .. " is not in the book.";
end

function onDropOnWindow(sCharPath, draginfo)
	local nodeChar = DB.findNode(sCharPath or "");
	local sClass, sRecord = nil, nil;
	if draginfo.isType("shortcut") then
		sClass, sRecord = draginfo.getShortcutData();
	elseif draginfo.isType("spellmove") or draginfo.isType("spelldrop") then
		local node = draginfo.getDatabaseNode();
		sClass, sRecord = "spell", node and DB.getPath(node);
	else
		return false;
	end
	say(addToBook(nodeChar, sClass, sRecord));
	return true;
end

--
-- Window
--

local function getCharacter()
	if not Session.IsHost then
		local sId = User.getCurrentIdentity();
		local nodeChar = (sId or "") ~= "" and DB.findNode("charsheet." .. sId) or nil;
		if nodeChar then
			return nodeChar;
		end
		return nil, "select your character (chat identity) first.";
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
	-- No active PC: the single PC with the Arcane Evolution feat (like Scrounger's /sc).
	local aFeat = {};
	for _, nodeChar in pairs(DB.getChildList("charsheet")) do
		if hasFeat(nodeChar) then
			table.insert(aFeat, nodeChar);
		end
	end
	if #aFeat == 1 then
		return aFeat[1];
	end
	return nil, "GM: make the PC the active combatant (several or no PCs have the Arcane Evolution feat).";
end

function openWindow(nodeAny)
	local nodeChar = charAbove(nodeAny);
	if not nodeChar then
		return nil;
	end
	-- Opening switches it on for one's own character that never chose (no ae_enabled); one switched
	-- off with /ae off stays off (no window). The GM (whose /ae may resolve to the active combatant) only
	-- switches it on for a character with the feat.
	if DB.getValue(nodeChar, "ae_enabled", -1) == 0 then
		say("Arcane Evolution is off for " .. DB.getValue(nodeChar, "name", "?") .. "; /ae on switches it on again.");
		return nil;
	elseif not isEnabled(nodeChar) and canEdit(nodeChar) and (not Session.IsHost or hasFeat(nodeChar)) then
		say(setEnabled(nodeChar, true));
	end
	local w = Interface.openWindow("arcane_evolution", "");
	if w and w.setCharacter then
		w.setCharacter(DB.getPath(nodeChar));
	end
	return w;
end

function pickFromWindow(sCharPath, sKey, nRank)
	say(pick(DB.findNode(sCharPath or ""), sKey, nRank));
end

function clearFromWindow(sCharPath)
	local nodeChar = DB.findNode(sCharPath or "");
	if nodeChar and not canEdit(nodeChar) then
		say("that is not your character.");
		return;
	end
	local tPick = clearPick(nodeChar);
	refreshWindow(nodeChar);
	say(tPick and ("pick (" .. tPick.sName .. ") taken back." .. freedText(tPick)) or "no spell picked.");
end

-- Path of the character's chosen repertoire (/ae target), for the header button.
function targetPath(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar and (DB.getPath(nodeChar) .. ".ae_target") or nil;
end

function removeFromWindow(sCharPath, sName)
	say(removeFromBook(DB.findNode(sCharPath or ""), sName));
end

--
-- Chat commands
--

local HELP = {
	"Arcane Evolution (sorcerer feat): pick one arcane spell; a repertoire spell becomes a signature spell, any other joins the repertoire as \"Name (AE)\" until you pick another. Off by default. Commands:",
	"/ae  open the Arcane Evolution window for your character (switches it on for that character)",
	"/ae on | off  switch it on or off for your character; off takes back the current pick and hides the button (other characters are never changed)",
	"/ae pick <spell> [@<rank>]  choose the spell (replaces the current pick, which otherwise stays across rests); a spell not in the repertoire is added at <rank> (default: lowest with slots)",
	"/ae clear  take back the current pick",
	"/ae list  arcane spells that can be picked",
	"/ae target <spell class label>  the repertoire the pick goes into (default: Sorcerer)",
	"/ae others on | off  house rule, off by default: spells of your other arcane spell classes (a wizard dedication, Halcyon) count without being in the book. Ask your GM",
	"/ae unlearn <spell>  remove a spell from the Arcane Evolution book (drop spell records on the window to add them)",
};

local function cmdList(nodeChar)
	local aRows = getRows(DB.getPath(nodeChar), "", false);
	local aSig, aAdd = {}, {};
	for _, r in ipairs(aRows) do
		if r.sMode == "signature" then
			table.insert(aSig, r.sName);
		elseif r.sMode == "add" then
			table.insert(aAdd, r.sName .. " (" .. r.nBase .. ")");
		end
	end
	say(getPickText(DB.getPath(nodeChar)));
	say("signature by Arcane Evolution: " .. (#aSig > 0 and table.concat(aSig, ", ") or "none") .. ".");
	say("add to repertoire: " .. (#aAdd > 0 and table.concat(aAdd, ", ") or "none") .. ".");
end

local function cmdTarget(nodeChar, sLabel)
	if not canEdit(nodeChar) then
		say("that is not your character.");
		return;
	end
	if sLabel == "" then
		DB.setValue(nodeChar, "ae_target", "string", "");
		local nodeTarget = getTargetClass(nodeChar);
		say("repertoire: " .. (nodeTarget and DB.getValue(nodeTarget, "label", "?") or "none found") .. " (automatic).");
		return;
	end
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if string.lower(trim(DB.getValue(nodeClass, "label", ""))) == string.lower(sLabel) then
			if DB.getValue(nodeClass, "castertype", "") ~= "spontaneous" then
				say(sLabel .. " is not a spontaneous spell class.");
				return;
			end
			DB.setValue(nodeChar, "ae_target", "string", DB.getName(nodeClass));
			refreshWindow(nodeChar);
			say("repertoire: " .. DB.getValue(nodeClass, "label", "") .. ".");
			return;
		end
	end
	say("no spell class labelled '" .. sLabel .. "'.");
end

local function cmdOthers(nodeChar, sArg)
	sArg = string.lower(sArg);
	if sArg == "on" or sArg == "off" then
		if not canEdit(nodeChar) then
			say("that is not your character.");
			return;
		end
		DB.setValue(nodeChar, "ae_others", "number", (sArg == "on") and 1 or 0);
		refreshWindow(nodeChar);
	end
	local bOn = DB.getValue(nodeChar, "ae_others", 0) == 1;
	say("spells of other arcane spell classes " .. (bOn and "count (house rule); /ae others off ends that." or "don't count; only the repertoire and the book do. /ae others on changes that (house rule, ask your GM)."));
end

function onSlashCommand(_, sParams)
	local sArgs = trim(sParams);
	local sCmd, sRest = string.match(sArgs, "^(%a+)%s*(.*)$");
	sCmd = string.lower(sCmd or "");
	sRest = trim(sRest);
	if sCmd == "help" then
		for _, s in ipairs(HELP) do
			say(s);
		end
		return;
	end
	local nodeChar, sErr = getCharacter();
	if not nodeChar then
		say(sErr);
		return;
	end
	if sArgs == "" or sCmd == "window" then
		openWindow(nodeChar);
	elseif (sCmd == "on" or sCmd == "off") and sRest == "" then
		say(setEnabled(nodeChar, sCmd == "on"));
	elseif not isEnabled(nodeChar) then
		say("switch it on first: /ae on (or /ae to open the window).");
	elseif sCmd == "pick" then
		local sName, sRank = string.match(sRest, "^(.-)%s*@%s*(%d+)$");
		say(pick(nodeChar, sName or sRest, tonumber(sRank or "")));
	elseif sCmd == "clear" then
		clearFromWindow(DB.getPath(nodeChar));
	elseif sCmd == "list" then
		cmdList(nodeChar);
	elseif sCmd == "target" then
		cmdTarget(nodeChar, sRest);
	elseif sCmd == "others" then
		cmdOthers(nodeChar, sRest);
	elseif sCmd == "unlearn" then
		say(removeFromBook(nodeChar, sRest));
	else
		say("unknown command; /ae help");
	end
end

--
function onInit()
	Comm.registerSlashHandler(SLASH, onSlashCommand, "[on | off | pick <spell> [@rank] | clear | list | target <class> | others <on | off> | unlearn <spell> | help]");
end

