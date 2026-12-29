-- Heightened Cast.
--
-- One sheet entry per spell; to cast or prepare it at a higher rank, the extension puts a
-- copy of the entry ("<name> (Rank N)", hc_copy = 1, hc_source = path of the original) into
-- the rank-N list of the same spell class. The ruleset then handles the copy like any other
-- entry: it takes the rank from the list (SpellManager.getActionMod reads levelN.level), counts
-- the slot, and shows the heightened icon. The original is never changed.
--   * spontaneous classes: the copy goes into a hidden list, spellset.<class>.hc_levels.
--     levelN.spells (hc_kind "window"), as soon as the window shows the spell at a rank. That
--     path has the same depth as levels.levelN.spells, so every relative lookup of the ruleset
--     (rank, DC, attack, caster) works; the sheet and the slot counts never see it. Casting
--     counts the slot in the rank's own counter (see "Slot counter"). Hidden lists and
--     counters are cleared at the next overnight rest. (v0.5 "cast" copies in the visible
--     list, hc_kind "cast", are still removed at rest.)
--   * prepared classes: preparing raises the copy's prepared count (hc_kind "prepare");
--     casting ticks it. Prepared copies are removed by the class's "reset prepared" menu
--     entry, and at an overnight rest once they are no longer prepared.
-- Ways in: the Heightened Cast window (heightened_cast.xml; /hc, or the button in each spell
-- class header), or the chat commands below.
-- Spontaneous casters may only heighten signature spells: a checkbox on each spell row of a
-- spontaneous class (field hc_signature on the entry, heightened_cast.xml) marks them, and
-- /hc signatures converts the old "(S)" name prefix once: it ticks those entries and removes
-- the prefix from their names (and from their copies). Nothing else reads "(S)". The window
-- lists the ticked spells.
-- Ruleset functions wrapped: SpellManager.resetSpells (overnight rest),
-- SpellManager.resetPrepared and SpellManager.updateSpellClassCounts (adds the slot counter).
--
-- v0.1-v0.3 used a rank override (hc_rank) and "~ Heightened slot (rank N)" marker entries
-- (hc_marker = 1); both are cleaned up when the host loads the campaign and at an overnight rest.

local SLASH = "hc";
local HIDDEN = "hc_levels";
local SL_STATS = { sl = true, evensl = true, oddsl = true };

local fResetSpells = nil;
local fResetPrepared = nil;
local fUpdateCounts = nil;

--
-- Helpers
--

local function trim(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"));
end

local function say(s)
	ChatManager.SystemMessage("Heightened Cast: " .. s);
end

local function isSpellEntry(nodeSpell)
	if not nodeSpell then
		return false;
	end
	return string.match(DB.getPath(nodeSpell), "%.spellset%.[^%.]+%.levels%.level%d+%.spells%.[^%.]+$") ~= nil;
end

-- Rank of the levels.levelN list a spell entry sits in.
local function slotRankOf(nodeSpell)
	local nodeLevel = DB.getChild(nodeSpell, "...");
	if not nodeLevel then
		return 0;
	end
	local n = DB.getValue(nodeLevel, "level", nil);
	if n == nil then
		n = tonumber(string.match(DB.getName(nodeLevel), "(%d+)$")) or 0;
	end
	return n;
end

local function upTo(node, n)
	for _ = 1, n do
		node = node and DB.getParent(node);
	end
	return node;
end
-- entry -> spells -> levelN -> levels -> class -> spellset -> character
local function classOf(nodeSpell)
	return upTo(nodeSpell, 4);
end
local function charOf(nodeSpell)
	return upTo(nodeSpell, 6);
end

local function isCopy(nodeSpell)
	return DB.getValue(nodeSpell, "hc_copy", 0) == 1;
end
local function isMarker(nodeSpell)
	return DB.getValue(nodeSpell, "hc_marker", 0) == 1;
end

local function normName(s)
	s = string.lower(trim(s));
	local nPrev = -1;
	while nPrev ~= #s do
		nPrev = #s;
		s = string.gsub(s, "^[%s%*~]+", "");
		s = string.gsub(s, "^%b()%s*", "");
	end
	s = string.gsub(s, "%s*%(rank %d+%)$", "");
	return trim(s);
end

local function isSignature(nodeSpell)
	return DB.getValue(nodeSpell, "hc_signature", 0) == 1;
end

-- Whether a name carries the "(S)" prefix among its leading marks, e.g. "*(S) X" or "(B) (S) X".
local function hasSignaturePrefix(s)
	s = string.lower(trim(s));
	while true do
		s = string.gsub(s, "^[%s%*~]+", "");
		local sGroup = string.match(s, "^%b()");
		if not sGroup then
			return false;
		end
		if sGroup == "(s)" then
			return true;
		end
		s = string.sub(s, #sGroup + 1);
	end
end

-- The name without its "(S)" mark; other leading marks stay: "*(S) (B) X" -> "*(B) X",
-- "(B) (S) X" -> "(B) X", "(S) X" -> "X".
local function stripSignaturePrefix(s)
	local nPos = 1;
	while true do
		local _, nEnd = string.find(s, "^[%s%*~]*", nPos);
		nPos = nEnd + 1;
		local sGroup = string.match(s, "^%b()", nPos);
		if not sGroup then
			return s;
		end
		if string.lower(sGroup) == "(s)" then
			local sRest = string.gsub(string.sub(s, nPos + #sGroup), "^%s+", "");
			return trim(string.sub(s, 1, nPos - 1) .. sRest);
		end
		nPos = nPos + #sGroup;
	end
end

-- The character node above any node on a character sheet.
local function charAbove(node)
	while node do
		if string.match(DB.getPath(node), "^charsheet%.[^%.]+$") then
			return node;
		end
		node = DB.getParent(node);
	end
	return nil;
end

-- A stored path (hc_source, hc_castlog) on the character that holds node: a duplicated or imported
-- character has a new id, while its stored paths still name the old one.
local function localPath(node, sPath)
	local nodeChar = charAbove(node);
	if not nodeChar then
		return sPath;
	end
	local sRest = string.match(sPath or "", "^charsheet%.[^%.]+(%..+)$");
	return sRest and (DB.getPath(nodeChar) .. sRest) or sPath;
end

-- The original of a copy, or nil if it is gone. The name check guards against a deleted
-- original whose node path now belongs to another spell.
local function sourceOf(nodeCopy)
	local nodeSource = DB.findNode(localPath(nodeCopy, DB.getValue(nodeCopy, "hc_source", "")));
	if nodeSource and normName(DB.getValue(nodeSource, "name", "")) == normName(DB.getValue(nodeCopy, "name", "")) then
		return nodeSource;
	end
	return nil;
end

-- Path of the character's on/off field, for sheet controls that follow /hc on|off live.
function enabledPath(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar and (DB.getPath(nodeChar) .. ".hc_enabled") or nil;
end

-- Opt-in per character (hc_enabled = 1 on the character sheet): only then does the sheet show
-- the header button, the signature checkboxes and the ^N markers, do heightened casts count
-- toward the slots, and do cast, prepare and the window's preview work. Set by /hc on, or by
-- opening the window or /hc signatures on a character that never switched it (no hc_enabled).
-- /hc off (hc_enabled = 0) is final until /hc on: nothing switches it on again by itself.
function isEnabled(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar ~= nil and DB.getValue(nodeChar, "hc_enabled", 0) == 1;
end

-- Whether the character switched it off with /hc off (as opposed to never switching it on).
local function isSwitchedOff(nodeChar)
	return nodeChar ~= nil and DB.getChild(nodeChar, "hc_enabled") ~= nil and DB.getValue(nodeChar, "hc_enabled", 0) ~= 1;
end

local function offMessage(nodeChar)
	return "Heightened Cast is off for " .. DB.getValue(nodeChar, "name", "?") .. "; /hc on switches it on again.";
end

-- Switches a character on or off; returns a message. Off keeps all data (copies, counters).
function setEnabled(nodeChar, bOn)
	if not nodeChar then
		return "no character.";
	end
	if not Session.IsHost and not DB.isOwner(nodeChar) then
		return "you can only switch your own character.";
	end
	DB.setValue(nodeChar, "hc_enabled", "number", bOn and 1 or 0);
	-- Today's heightened casts count toward the slots only while on: recount where there are any.
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			if DB.getValue(nodeLevel, "hc_cast", 0) > 0 then
				SpellManager.updateSpellClassCounts(nodeClass);
				break;
			end
		end
	end
	local sName = DB.getValue(nodeChar, "name", "?");
	if bOn then
		return "Heightened Cast is on for " .. sName .. ": arrow buttons in the spell class headers, signature boxes on spontaneous spells.";
	end
	return "Heightened Cast is off for " .. sName .. ": its buttons, signature boxes and ^N markers are hidden."
		.. " Your signature ticks, heightened casts and copies are kept but hidden; heightened casts no longer use up slots,"
		.. " and the extension changes nothing on this character (prepared '(Rank N)' copies stay in their lists as ordinary spells)."
		.. " Only an overnight rest still clears the day's hidden casts. /hc on brings everything back.";
end

-- Using it (window, cast, prepare, /hc signatures) switches on a character that never chose
-- (no hc_enabled), not one switched off with /hc off. Says what happened; returns isEnabled.
local function autoEnable(nodeChar)
	if not nodeChar or isEnabled(nodeChar) then
		return nodeChar ~= nil;
	end
	if isSwitchedOff(nodeChar) then
		say(offMessage(nodeChar));
		return false;
	end
	if Session.IsHost or DB.isOwner(nodeChar) then
		say(setEnabled(nodeChar, true));
	end
	return isEnabled(nodeChar);
end

-- Header button of a spell class: PC sheets, not point casters, character switched on.
-- Classes whose spells can be heightened with this extension: not focus classes ("points"), not
-- innate spells, not repertoires without signature spells (their spells are cast only at the ranks
-- they were learned at): Halcyon Speaker (own slots) and Oatia Skysage (fixed spells, no basic
-- spellcasting benefits). Every other archetype repertoire gets signature spells through the basic
-- spellcasting benefits. Matched by the class label, as in FG's sheets.
local NO_HEIGHTEN = { "halcyon", "skysage", "innate", "divine font" };
function isHeightenClass(nodeClass)
	if not nodeClass or DB.getValue(nodeClass, "castertype", "") == "points" then
		return false;
	end
	local sLabel = string.lower(DB.getValue(nodeClass, "label", ""));
	for _, sWord in ipairs(NO_HEIGHTEN) do
		if string.find(sLabel, sWord, 1, true) then
			return false;
		end
	end
	return true;
end

-- Whether a character has any spell class this extension works on.
function hasHeightenClass(nodeChar)
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if isHeightenClass(nodeClass) then
			return true;
		end
	end
	return false;
end

function showButton(nodeClass)
	return nodeClass ~= nil and string.match(DB.getPath(nodeClass), "^charsheet%.") ~= nil
		and isHeightenClass(nodeClass) and isEnabled(nodeClass);
end

local function announce(nodeChar, sText)
	local rActor = ActorManager.resolveActor(nodeChar);
	ChatManager.Message(sText, ActorManager.isPC(rActor), rActor);
end

--
-- Slots and rank lists
--

local function availableSlots(nodeClass, nRank)
	local nAvail = DB.getValue(nodeClass, "availablelevel" .. nRank, 0);
	local nStatMod = DB.getValue(nodeClass, "slotstatmod", 0);
	if nStatMod > 0 and nAvail > 0 then
		nAvail = nAvail + nStatMod;
	end
	return nAvail;
end

-- Bards, oracles and sorcerers get their 10th-rank slot only for the two 10th-rank spells that come
-- with it (Magnum Opus, Oracular Clarity, Bloodline Paragon): no heightened signature spells there.
local NO_RANK_10 = { "bard", "oracle", "sorcerer" };
local function highestHeightenRank(nodeClass)
	if DB.getValue(nodeClass, "castertype", "") == "spontaneous" then
		local sLabel = string.lower(DB.getValue(nodeClass, "label", ""));
		for _, sWord in ipairs(NO_RANK_10) do
			if string.find(sLabel, sWord, 1, true) then
				return 9;
			end
		end
	end
	return 10;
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

-- Ranks a spell entry can be cast or prepared at with this extension: from the spell's own
-- rank up, with slots in its class, other than the rank list it already sits in.
local function heightenRanks(nodeSpell)
	local nodeClass = classOf(nodeSpell);
	local nBase = math.max(DB.getValue(nodeSpell, "level", 1), 1);
	local nList = slotRankOf(nodeSpell);
	local aRanks = {};
	for nRank = nBase, highestHeightenRank(nodeClass) do
		if nRank ~= nList and availableSlots(nodeClass, nRank) > 0 then
			table.insert(aRanks, nRank);
		end
	end
	return aRanks;
end

-- Signature is a property of the spell, not of one entry: true if any original entry of the
-- same spell in this class is ticked (a spell may sit in several rank lists).
local function isSignatureInClass(nodeClass, nodeSpell)
	if isSignature(nodeSpell) then
		return true;
	end
	local sName = normName(DB.getValue(nodeSpell, "name", ""));
	for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
		for _, v in pairs(DB.getChildList(nodeLevel, "spells")) do
			if isSignature(v) and not isCopy(v) and not isMarker(v) and normName(DB.getValue(v, "name", "")) == sName then
				return true;
			end
		end
	end
	return false;
end

-- The "spells" list of rank nRank. Empty rank lists may have no "spells" child yet;
-- createChild returns an existing child. getActionMod reads levelN.level, so set it if missing.
local function ensureRankList(nodeClass, nRank, sRoot)
	local nodeLevels = DB.createChild(nodeClass, sRoot or "levels");
	local nodeLevel = nodeLevels and DB.createChild(nodeLevels, "level" .. nRank);
	if not nodeLevel then
		return nil;
	end
	if DB.getValue(nodeLevel, "level", nil) == nil then
		DB.setValue(nodeLevel, "level", "number", nRank);
	end
	return DB.createChild(nodeLevel, "spells");
end

local function findCopy(nodeClass, nRank, sSourcePath, sRoot)
	for _, nodeSpell in pairs(DB.getChildList(nodeClass, (sRoot or "levels") .. ".level" .. nRank .. ".spells")) do
		if isCopy(nodeSpell) and localPath(nodeSpell, DB.getValue(nodeSpell, "hc_source", "")) == sSourcePath and sourceOf(nodeSpell) then
			return nodeSpell;
		end
	end
	return nil;
end

-- A node's content as text (children by name), for the checksum below.
local contentOf;
contentOf = function(node)
	local v, v2 = nil, nil;
	if DB.getType(node) ~= "node" then
		v, v2 = DB.getValue(node); -- a link has two values
	end
	if type(v) == "table" then
		local a = {};
		for _, x in ipairs(v) do
			table.insert(a, tostring(x));
		end
		v = table.concat(a, ",");
	end
	local aKids = {};
	for _, nodeKid in pairs(DB.getChildList(node)) do
		table.insert(aKids, DB.getName(nodeKid) .. "=" .. contentOf(nodeKid));
	end
	table.sort(aKids);
	return tostring(v or "") .. "|" .. tostring(v2 or "") .. "{" .. table.concat(aKids, ";") .. "}";
end

-- What a copy takes over from its original: the actions, and the marks and undo data that
-- PF2e: Character Fixes leaves on a corrected spell.
local COPY_PARTS = { "actions", "sf_undo", "sr_undo", "sf_sig", "sr_sig" };

local function checksum(nodeSpell)
	local n = 7;
	for _, sPart in ipairs(COPY_PARTS) do
		local nodePart = DB.getChild(nodeSpell, sPart);
		local s = sPart .. (nodePart and contentOf(nodePart) or "");
		for i = 1, #s do
			n = (n * 31 + string.byte(s, i)) % 2147483647;
		end
	end
	return n;
end

local function isCorrected(node)
	return DB.getValue(node, "sf_sig", "") ~= "" or DB.getValue(node, "sr_sig", "") ~= "";
end

-- Brings an existing copy up to date if its original's actions changed since it was made. The node
-- stays (cast log and undo point to it). A copy corrected on its own, for its rank, keeps that.
local function refreshCopy(nodeSpell, nodeCopy)
	if not Session.IsHost and not DB.isOwner(nodeCopy) then
		return;
	end
	local nSum = checksum(nodeSpell);
	if DB.getValue(nodeCopy, "hc_sum", -1) == nSum or (isCorrected(nodeCopy) and not isCorrected(nodeSpell)) then
		return;
	end
	for _, sPart in ipairs(COPY_PARTS) do
		local nodeOld = DB.getChild(nodeCopy, sPart);
		if nodeOld then
			DB.deleteNode(nodeOld);
		end
		local nodeNew = DB.getChild(nodeSpell, sPart);
		if nodeNew then
			if sPart == "sf_sig" or sPart == "sr_sig" then
				DB.setValue(nodeCopy, sPart, "string", DB.getValue(nodeSpell, sPart, ""));
			else
				DB.copyNode(nodeNew, DB.createChild(nodeCopy, sPart));
			end
		end
	end
	DB.setValue(nodeCopy, "hc_sum", "number", nSum);
end

-- The copy of nodeSpell in the rank-nRank list, created if missing. Returns the node, or nil.
-- sKind "window" puts it into the hidden list root HIDDEN instead of "levels" (see the header).
local function getOrCreateCopy(nodeSpell, nodeClass, nRank, sKind)
	local sPath = DB.getPath(nodeSpell);
	local sRoot = (sKind == "window") and HIDDEN or "levels";
	local nodeCopy = findCopy(nodeClass, nRank, sPath, sRoot);
	if nodeCopy then
		refreshCopy(nodeSpell, nodeCopy);
		return nodeCopy;
	end
	local nodeList = ensureRankList(nodeClass, nRank, sRoot);
	nodeCopy = nodeList and DB.createChild(nodeList);
	if not nodeCopy then
		return nil;
	end
	DB.copyNode(nodeSpell, nodeCopy);
	DB.setValue(nodeCopy, "name", "string", DB.getValue(nodeSpell, "name", "") .. " (Rank " .. nRank .. ")");
	DB.setValue(nodeCopy, "hc_copy", "number", 1);
	DB.setValue(nodeCopy, "hc_kind", "string", sKind);
	DB.setValue(nodeCopy, "hc_source", "string", sPath);
	DB.setValue(nodeCopy, "hc_sum", "number", checksum(nodeSpell));
	DB.setValue(nodeCopy, "cast", "number", 0);
	DB.setValue(nodeCopy, "prepared", "number", 0);
	DB.setValue(nodeCopy, "hc_signature", "number", 0);
	return nodeCopy;
end

-- Removes heightened copies on a character.
--   sWhen "rest":     cast copies (spontaneous) always, prepared copies once no longer prepared;
--   sWhen "prepared": prepared copies ("reset prepared" on a class);
--   sWhen "all":      every copy (/hc cleanup).
-- Copies without hc_kind (v0.2.0) count as prepared copies.
function removeCopies(nodeChar, sWhen)
	local nRemoved = 0;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local bChanged = false;
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
				if isCopy(nodeSpell) then
					local bCastCopy = (DB.getValue(nodeSpell, "hc_kind", "") == "cast");
					local bRemove;
					if sWhen == "all" then
						bRemove = true;
					elseif sWhen == "rest" then
						bRemove = bCastCopy or DB.getValue(nodeSpell, "prepared", 0) <= 0;
					else
						bRemove = not bCastCopy;
					end
					if bRemove then
						DB.deleteNode(nodeSpell);
						nRemoved = nRemoved + 1;
						bChanged = true;
					end
				end
			end
		end
		local nodeHidden = DB.getChild(nodeClass, HIDDEN);
		if nodeHidden and sWhen == "rest" then
			DB.deleteNode(nodeHidden);
		end
		if bChanged then
			SpellManager.updateSpellClassCounts(nodeClass);
		end
	end
	return nRemoved;
end

-- Removes what v0.1-v0.3 left on a sheet: marker entries and rank overrides.
local function cleanupLegacy(nodeChar)
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local bChanged = false;
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
				if isMarker(nodeSpell) then
					DB.deleteNode(nodeSpell);
					bChanged = true;
				elseif DB.getValue(nodeSpell, "hc_rank", 0) ~= 0 then
					DB.setValue(nodeSpell, "hc_rank", "number", 0);
				end
			end
		end
		if bChanged then
			SpellManager.updateSpellClassCounts(nodeClass);
		end
	end
end

--
-- Preview: what the copy's damage / heal actions roll
--

local function usesSL(nodeAction)
	for _, sList in ipairs({ "damagelist", "heallist" }) do
		for _, v in pairs(DB.getChildList(nodeAction, sList)) do
			if SL_STATS[DB.getValue(v, "dicestat", "")] or SL_STATS[DB.getValue(v, "stat", "")] then
				return true;
			end
		end
	end
	if SL_STATS[DB.getValue(nodeAction, "durdicestat", "")] or SL_STATS[DB.getValue(nodeAction, "durstat", "")] then
		return true;
	end
	return string.find(DB.getValue(nodeAction, "label", ""), "[{%[][%+%-]?[HTQEO%d]?SL") ~= nil;
end

local function formatClauses(aClauses)
	local aOut = {};
	for _, rClause in ipairs(aClauses or {}) do
		local tCount, aOrder = {}, {};
		for _, sDie in ipairs(rClause.dice or {}) do
			if not tCount[sDie] then
				tCount[sDie] = 0;
				table.insert(aOrder, sDie);
			end
			tCount[sDie] = tCount[sDie] + 1;
		end
		local s = "";
		for _, sDie in ipairs(aOrder) do
			s = s .. ((s ~= "") and "+" or "") .. tCount[sDie] .. sDie;
		end
		local nMod = rClause.modifier or 0;
		if nMod > 0 then
			s = s .. "+" .. nMod;
		elseif nMod < 0 then
			s = s .. nMod;
		end
		if (rClause.dmgtype or "") ~= "" then
			s = s .. " " .. rClause.dmgtype;
		end
		table.insert(aOut, s);
	end
	return table.concat(aOut, ", ");
end

-- Returns preview text and whether anything scales by rank.
local function preview(nodeChar, nodeSpell)
	local rActor = ActorManager.resolveActor(nodeChar);
	local aParts = {};
	local bScales = false;
	for _, nodeAction in pairs(DB.getChildList(nodeSpell, "actions")) do
		local sType = DB.getValue(nodeAction, "type", "");
		if usesSL(nodeAction) then
			bScales = true;
		end
		if sType == "damage" then
			table.insert(aParts, "damage " .. formatClauses(SpellManager.getActionDamage(rActor, nodeAction)));
		elseif sType == "heal" then
			table.insert(aParts, "heal " .. formatClauses(SpellManager.getActionHeal(rActor, nodeAction)));
		end
	end
	return table.concat(aParts, "; "), bScales;
end

--
-- Slot counter: heightened casts of a spontaneous class are counted per rank in
-- levels.levelN.hc_cast (with hc_castlog, the hidden copies' paths, one per line, for the
-- tooltip and undo). The SpellManager.updateSpellClassCounts wrapper adds hc_cast to the
-- rank's totalcast, the one number the sheet reads for the header, the pips, the pip cap and
-- the combat filter. The rank header shows "^N" (heightened_cast.xml); its right-click menu undoes one.
--

local function splitLines(s)
	local a = {};
	for sLine in string.gmatch(s or "", "[^\n]+") do
		table.insert(a, sLine);
	end
	return a;
end

function addHeightenedCast(nodeClass, nRank, nodeCopy)
	ensureRankList(nodeClass, nRank);
	local nodeLevel = DB.getChild(nodeClass, "levels.level" .. nRank);
	-- Log first: the header marker redraws (tooltip included) when hc_cast changes.
	local aLog = splitLines(DB.getValue(nodeLevel, "hc_castlog", ""));
	table.insert(aLog, DB.getPath(nodeCopy));
	DB.setValue(nodeLevel, "hc_castlog", "string", table.concat(aLog, "\n"));
	DB.setValue(nodeLevel, "hc_cast", "number", DB.getValue(nodeLevel, "hc_cast", 0) + 1);
	DB.setValue(nodeCopy, "hc_casts", "number", DB.getValue(nodeCopy, "hc_casts", 0) + 1);
	SpellManager.updateSpellClassCounts(nodeClass);
end

-- Names of a rank's heightened casts, from its log.
local function castNames(nodeLevel)
	local aNames = {};
	for _, sPath in ipairs(splitLines(DB.getValue(nodeLevel, "hc_castlog", ""))) do
		local nodeCopy = DB.findNode(localPath(nodeLevel, sPath));
		table.insert(aNames, nodeCopy and DB.getValue(nodeCopy, "name", "?") or "?");
	end
	return table.concat(aNames, ", ");
end

-- Tooltip of the rank header marker.
function getHeightenedTooltip(nodeLevel)
	return "Heightened casts at this rank: " .. castNames(nodeLevel) .. ". Right-click > Undo last heightened cast > Confirm undo frees the slot again.";
end

-- Undoes the last heightened cast of a rank (the header marker's right-click menu).
function undoHeightenedCast(nodeLevel)
	if not nodeLevel or (not Session.IsHost and not DB.isOwner(nodeLevel)) or not isEnabled(nodeLevel) then
		return false;
	end
	local n = DB.getValue(nodeLevel, "hc_cast", 0);
	if n <= 0 then
		return false;
	end
	local aLog = splitLines(DB.getValue(nodeLevel, "hc_castlog", ""));
	local nodeCopy = DB.findNode(localPath(nodeLevel, table.remove(aLog) or ""));
	if nodeCopy then
		DB.setValue(nodeCopy, "hc_casts", "number", math.max(DB.getValue(nodeCopy, "hc_casts", 0) - 1, 0));
	end
	DB.setValue(nodeLevel, "hc_castlog", "string", table.concat(aLog, "\n"));
	DB.setValue(nodeLevel, "hc_cast", "number", n - 1);
	SpellManager.updateSpellClassCounts(DB.getChild(nodeLevel, "..."));
	refreshWindow(nodeLevel);
	return true;
end

-- How often the selected spell was cast heightened at nRank today (its hidden copy's count), for
-- the window's Undo button. 0 if none, or for prepared classes (their copies use FG's own pips).
function getWindowCastCount(sPath, nRank)
	local node = DB.findNode(sPath or "");
	if not node or (nRank or 0) <= 0 or not isEnabled(node) then
		return 0;
	end
	local nodeClass = classOf(node);
	if not nodeClass or DB.getValue(nodeClass, "castertype", "") ~= "spontaneous" then
		return 0;
	end
	local nodeCopy = findCopy(nodeClass, nRank, DB.getPath(node), HIDDEN);
	return nodeCopy and DB.getValue(nodeCopy, "hc_casts", 0) or 0;
end

-- Window Undo button: takes back the last heightened cast of this spell at nRank (not another
-- spell's cast at that rank) and frees the slot. Returns ok and a message.
function undoFromWindow(sPath, nRank)
	local node = DB.findNode(sPath or "");
	if not node then
		return false, "The spell is no longer on the sheet.";
	end
	if not Session.IsHost and not DB.isOwner(node) then
		return false, DB.getValue(node, "name", "") .. " is not on your character.";
	end
	if not isEnabled(node) then
		return false, offMessage(charAbove(node));
	end
	local nodeClass = classOf(node);
	local nodeCopy = nodeClass and findCopy(nodeClass, nRank, DB.getPath(node), HIDDEN);
	local nodeLevel = nodeClass and DB.getChild(nodeClass, "levels.level" .. nRank);
	if not nodeCopy or not nodeLevel or DB.getValue(nodeCopy, "hc_casts", 0) <= 0 then
		return false, "Nothing to undo: " .. DB.getValue(node, "name", "") .. " wasn't cast at rank " .. nRank .. " today.";
	end
	local sCopy = DB.getPath(nodeCopy);
	local aLog = splitLines(DB.getValue(nodeLevel, "hc_castlog", ""));
	for i = #aLog, 1, -1 do
		if localPath(nodeLevel, aLog[i]) == sCopy then
			table.remove(aLog, i);
			break;
		end
	end
	DB.setValue(nodeLevel, "hc_castlog", "string", table.concat(aLog, "\n"));
	DB.setValue(nodeLevel, "hc_cast", "number", math.max(DB.getValue(nodeLevel, "hc_cast", 0) - 1, 0));
	DB.setValue(nodeCopy, "hc_casts", "number", DB.getValue(nodeCopy, "hc_casts", 0) - 1);
	SpellManager.updateSpellClassCounts(nodeClass);
	refreshWindow(nodeLevel);
	return true, "Undone: one heightened cast of " .. DB.getValue(node, "name", "") .. " at rank " .. nRank .. "; the rank-" .. nRank .. " slot is free again.";
end

-- Clears the counters (overnight rest).
local function resetHeightenedCasts(nodeChar)
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local bChanged = false;
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			if DB.getValue(nodeLevel, "hc_cast", 0) ~= 0 or DB.getValue(nodeLevel, "hc_castlog", "") ~= "" then
				DB.setValue(nodeLevel, "hc_castlog", "string", "");
				DB.setValue(nodeLevel, "hc_cast", "number", 0);
				bChanged = true;
			end
		end
		if bChanged then
			SpellManager.updateSpellClassCounts(nodeClass);
		end
	end
end

--
-- Cast and prepare (shared by the window and the chat commands)
--

-- Checks shared by cast and prepare. Returns nodeClass, or nil and a message.
local function checkTarget(nodeSpell, nRank, sVerb)
	local nodeClass = classOf(nodeSpell);
	local sName = DB.getValue(nodeSpell, "name", "");
	if not Session.IsHost and not DB.isOwner(nodeSpell) then
		return nil, sName .. " is not on your character.";
	end
	if not isEnabled(nodeSpell) then
		local nodeChar = charAbove(nodeSpell);
		if isSwitchedOff(nodeChar) then
			return nil, offMessage(nodeChar);
		end
		return nil, "Heightened Cast is not on for " .. DB.getValue(nodeChar, "name", "?") .. "; /hc on switches it on.";
	end
	if not isHeightenClass(nodeClass) then
		return nil, DB.getValue(nodeClass, "label", "This class") .. " has no signature spells or heightening: cast "
			.. sName .. " at the rank it was learned at.";
	end
	local nBase = math.max(DB.getValue(nodeSpell, "level", 1), 1);
	if nRank < nBase or nRank > 10 then
		return nil, "rank must be between " .. nBase .. " and 10 for " .. sName .. ".";
	end
	if nRank > highestHeightenRank(nodeClass) then
		return nil, "the 10th-rank slot of " .. DB.getValue(nodeClass, "label", "this class")
			.. " is only for the 10th-rank spells that come with it, not for heightened signature spells.";
	end
	if nRank == slotRankOf(nodeSpell) then
		return nil, sName .. " is already in the rank-" .. nRank .. " list; " .. sVerb .. " it there.";
	end
	if availableSlots(nodeClass, nRank) <= 0 then
		return nil, DB.getValue(nodeClass, "label", "") .. " has no rank-" .. nRank .. " slots.";
	end
	return nodeClass;
end

local function castMessage(nodeSpell, nodeCopy, nRank, sText)
	local nodeChar = charOf(nodeSpell);
	local sPreview, bScales = preview(nodeChar, nodeCopy);
	announce(nodeChar, DB.getValue(nodeSpell, "name", "") .. " [HEIGHTENED TO RANK " .. nRank .. "]");
	if sPreview ~= "" then
		sText = sText .. " " .. sPreview .. ".";
	end
	if not bScales then
		sText = sText .. " WARNING: none of this spell's actions scale with rank; fix its action data.";
	end
	return sText;
end

-- Casts nodeSpell at nRank. Spontaneous: creates or ticks the rank-N copy. Prepared: ticks
-- an already prepared copy. Returns success and a message.
local function castSpell(nodeSpell, nRank)
	local nodeClass, sErr = checkTarget(nodeSpell, nRank, "cast");
	if not nodeClass then
		return false, sErr;
	end
	local sName = DB.getValue(nodeSpell, "name", "");
	local sCopyName = sName .. " (Rank " .. nRank .. ")";
	if DB.getValue(nodeClass, "castertype", "") == "spontaneous" then
		if not isSignatureInClass(nodeClass, nodeSpell) then
			return false, sName .. " is not a signature spell, so it can't be heightened. Tick its signature box on the spell row, or add it to the rank-"
				.. nRank .. " list and cast it there.";
		end
		local nAvail = availableSlots(nodeClass, nRank);
		SpellManager.updateSpellClassCounts(nodeClass);
		if DB.getValue(nodeClass, "levels.level" .. nRank .. ".totalcast", 0) >= nAvail then
			return false, "not cast: all " .. nAvail .. " rank-" .. nRank .. " slots are already used.";
		end
		-- Ready-to-roll copy in the hidden list (same depth as levels, so it rolls at rank N);
		-- the slot is counted by the rank's own counter (levelN.hc_cast, see slot counter).
		local nodeCopy = getOrCreateCopy(nodeSpell, nodeClass, nRank, "window");
		if not nodeCopy then
			return false, "could not create the copy.";
		end
		addHeightenedCast(nodeClass, nRank, nodeCopy);
		local nHeightened = DB.getValue(nodeClass, "levels.level" .. nRank .. ".hc_cast", 0);
		return true, castMessage(nodeSpell, nodeCopy, nRank, "Rank-" .. nRank .. " slot spent (^" .. nHeightened
			.. " in the rank-" .. nRank .. " header of the sheet; Undo cast in this window takes it back). Roll " .. sCopyName .. " in this window.");
	end
	local nodeCopy = findCopy(nodeClass, nRank, DB.getPath(nodeSpell));
	if not nodeCopy or DB.getValue(nodeCopy, "prepared", 0) <= 0 then
		return false, sName .. " is not prepared at rank " .. nRank .. "; prepare it first (window, or /hc prepare "
			.. nRank .. " " .. sName .. ").";
	end
	local nCast = DB.getValue(nodeCopy, "cast", 0);
	refreshCopy(nodeSpell, nodeCopy);
	if nCast >= DB.getValue(nodeCopy, "prepared", 0) then
		return false, sCopyName .. " is already used up.";
	end
	DB.setValue(nodeCopy, "cast", "number", nCast + 1);
	SpellManager.updateSpellClassCounts(nodeClass);
	return true, castMessage(nodeSpell, nodeCopy, nRank, sCopyName .. " cast; roll it in the window or from the rank-" .. nRank .. " list.");
end

-- Prepares nodeSpell at nRank (prepared classes): creates the copy or raises its count.
local function prepareSpell(nodeSpell, nRank)
	local nodeClass, sErr = checkTarget(nodeSpell, nRank, "prepare");
	if not nodeClass then
		return false, sErr;
	end
	local sClass = DB.getValue(nodeClass, "label", "");
	local sCopyName = DB.getValue(nodeSpell, "name", "") .. " (Rank " .. nRank .. ")";
	if DB.getValue(nodeClass, "castertype", "") == "spontaneous" then
		return false, sClass .. " casts spontaneously; nothing to prepare. Cast it instead.";
	end
	local nAvail = availableSlots(nodeClass, nRank);
	SpellManager.updateSpellClassCounts(nodeClass);
	if DB.getValue(nodeClass, "levels.level" .. nRank .. ".totalprepared", 0) >= nAvail then
		return false, "all " .. nAvail .. " rank-" .. nRank .. " slots of " .. sClass .. " are already prepared.";
	end
	local nodeCopy = getOrCreateCopy(nodeSpell, nodeClass, nRank, "prepare");
	if not nodeCopy then
		return false, "could not create the copy.";
	end
	local nPrepared = DB.getValue(nodeCopy, "prepared", 0) + 1;
	DB.setValue(nodeCopy, "prepared", "number", nPrepared);
	SpellManager.updateSpellClassCounts(nodeClass);
	if nPrepared > 1 then
		return true, sCopyName .. " is now prepared " .. nPrepared .. " times.";
	end
	return true, sCopyName .. " is prepared in the rank-" .. nRank .. " list of " .. sClass
		.. "; cast it here or from the sheet. It goes away when you reset prepared spells, or at an overnight rest once it is no longer prepared.";
end

--
-- Window (heightened_cast.xml). Global functions, called as HeightenedCast.x.
--

-- Opens the window; nodeAny (a character, or any node on its sheet) fills its signature list.
function openWindow(nodeAny)
	local nodeChar = charAbove(nodeAny);
	if nodeChar then
		autoEnable(nodeChar);
		-- Switched off with /hc off: autoEnable said so in chat; no (empty) window.
		if isSwitchedOff(nodeChar) then
			return nil;
		end
	end
	local w = Interface.openWindow("heightened_cast", "");
	if w and w.setCharacter and nodeChar then
		-- From a class header button: only that class's spells; from /hc: all classes.
		local sClass = nil;
		if nodeAny and string.match(DB.getPath(nodeAny), "^charsheet%.[^%.]+%.spellset%.[^%.]+$") then
			sClass = DB.getPath(nodeAny);
		end
		w.setCharacter(DB.getPath(nodeChar), sClass);
	end
	return w;
end

-- Refreshes the list and the ready panel of the open window, if it shows nodeAny's character
-- (nil: refresh whatever it shows). Called when a signature box changes, after an undo and after
-- a rest or "reset prepared" (which may delete the copy the panel shows).
function refreshWindow(nodeAny)
	local w = Interface.findWindow("heightened_cast", "");
	if not (w and w.refreshList and w.getCharacter) then
		return;
	end
	local nodeChar = nodeAny and charAbove(nodeAny);
	if nodeAny and not (nodeChar and DB.getPath(nodeChar) == w.getCharacter()) then
		return;
	end
	w.refreshList();
	if w.updateReady then
		w.updateReady();
	end
end

-- Ready panel only (the sheet is untouched): hides the empty attack or save part of a cast row
-- of the ruleset's spell_action class. Its controls are chained left to right (savebutton is
-- anchored to attackview), so without an attack the save button is re-anchored to the "Cast" label.
function compactActionRow(w)
	if not w or not w.attackview or not w.saveview then
		return;
	end
	local bAtk = trim(w.attackview.getValue()) ~= "";
	local bSave = trim(w.saveview.getValue()) ~= "";
	for _, s in ipairs({ "attackbutton", "attackviewlabel", "attackview" }) do
		if w[s] then
			w[s].setVisible(bAtk);
		end
	end
	for _, s in ipairs({ "savebutton", "saveviewlabel", "saveview" }) do
		if w[s] then
			w[s].setVisible(bSave);
		end
	end
	if w.savebutton and w.castlabel then
		if bAtk then
			w.savebutton.setAnchor("left", "attackview", "right", "absolute", 15);
		else
			w.savebutton.setAnchor("left", "castlabel", "right", "absolute", 10);
		end
	end
end

-- Whether the signature checkbox shows on a spell row: originals in spontaneous classes on PC sheets.
function canBeSignature(nodeSpell)
	if not nodeSpell or not isSpellEntry(nodeSpell) or not string.match(DB.getPath(nodeSpell), "^charsheet%.") then
		return false;
	end
	-- Copies, old markers, and the day's Arcane Evolution addition ("Name (AE)", ae_added = 1).
	if isCopy(nodeSpell) or isMarker(nodeSpell) or DB.getValue(nodeSpell, "ae_added", 0) == 1 then
		return false;
	end
	local sSpellType = string.lower(DB.getValue(nodeSpell, "spelltype", ""));
	if sSpellType == "cantrip" or sSpellType == "focus" or slotRankOf(nodeSpell) == 0 then
		return false;
	end
	local nodeClass = classOf(nodeSpell);
	return DB.getValue(nodeClass, "castertype", "") == "spontaneous" and isHeightenClass(nodeClass) and isEnabled(nodeSpell);
end

-- Signature box clicked by this user (not called for changes that arrive from other machines):
-- writes the tick, unticks again over the rank's limit (checkSignatureLimit says why in this
-- user's chat), refreshes the window.
function toggleSignature(nodeSpell, nValue)
	if not nodeSpell or not canBeSignature(nodeSpell) then
		return;
	end
	if not Session.IsHost and not DB.isOwner(nodeSpell) then
		return;
	end
	-- Clicked by hand: from now on the player's own choice, not Arcane Evolution's pick (which would
	-- take the tick back and isn't counted toward the limit).
	if DB.getValue(nodeSpell, "ae_signature", 0) == 1 then
		DB.setValue(nodeSpell, "ae_signature", "number", 0);
	end
	DB.setValue(nodeSpell, "hc_signature", "number", nValue);
	if nValue == 1 and not checkSignatureLimit(nodeSpell) then
		DB.setValue(nodeSpell, "hc_signature", "number", 0);
	end
	refreshWindow(nodeSpell);
end

-- Signature limit: signature spells are chosen per spell rank, by default one per rank list of
-- a spontaneous class. Feats can allow more; other automations (or /hc siglimit) raise it by
-- writing these number fields, the first one set (> 0) wins:
--   levels.levelN.hc_signaturelimit  on the class: limit for rank N only;
--   hc_signaturelimit                on the class: limit for every rank.
-- An animist's apparition spells are all signature spells: no limit.
local NO_LIMIT = 99;
function getSignatureLimit(nodeClass, nRank)
	local n = DB.getValue(nodeClass, "levels.level" .. nRank .. ".hc_signaturelimit", 0);
	if n <= 0 then
		n = DB.getValue(nodeClass, "hc_signaturelimit", 0);
	end
	if n > 0 then
		return n;
	end
	return string.find(string.lower(DB.getValue(nodeClass, "label", "")), "apparition", 1, true) and NO_LIMIT or 1;
end

-- For automations: nRank nil sets the class-wide limit; n 0 removes the override.
function setSignatureLimit(nodeClass, nRank, n)
	if not nodeClass then
		return;
	end
	if nRank then
		ensureRankList(nodeClass, nRank);
		DB.setValue(nodeClass, "levels.level" .. nRank .. ".hc_signaturelimit", "number", n or 0);
	else
		DB.setValue(nodeClass, "hc_signaturelimit", "number", n or 0);
	end
end

-- Archetype classes (Player Core p. 215, "basic spellcasting benefits"): with a repertoire, one
-- signature spell in total from level 6 with the basic spellcasting feat, a second with the expert
-- feat, a third with the master feat; not one per rank. A class is an archetype class if its label,
-- without " Spellcasting", is not one of the character's classes and the character has a
-- "Basic/Expert/Master <name> Spellcasting" feat or "<name> Dedication" (name: the label's words or
-- its first word, e.g. "Prophet" for "Prophet of Kalistrade"). Returns the total, or nil for a
-- class's own repertoire (one per rank). hc_signaturetotal (> 0) on the class overrides it.
function getArchetypeSignatureTotal(nodeClass)
	local nodeChar = charAbove(nodeClass);
	if not nodeChar then
		return nil;
	end
	local sName = trim(string.gsub(string.lower(DB.getValue(nodeClass, "label", "")), "%s+spellcasting$", ""));
	if sName == "" then
		return nil;
	end
	for _, v in pairs(DB.getChildList(nodeChar, "classes")) do
		if string.lower(trim(DB.getValue(v, "name", ""))) == sName then
			return nil;
		end
	end
	local aNames = { sName };
	local sFirst = string.match(sName, "^(%S+)%s");
	if sFirst then
		table.insert(aNames, sFirst);
	end
	local bDedication, nBasic, nMore = false, 0, 0;
	for _, v in pairs(DB.getChildList(nodeChar, "featlist")) do
		local sFeat = string.lower(trim(DB.getValue(v, "name", "")));
		for _, sN in ipairs(aNames) do
			if sFeat == sN .. " dedication" then
				bDedication = true;
			elseif sFeat == "basic " .. sN .. " spellcasting" then
				nBasic = 1;
			elseif sFeat == "expert " .. sN .. " spellcasting" or sFeat == "master " .. sN .. " spellcasting" then
				nMore = nMore + 1;
			end
		end
	end
	if not bDedication and nBasic == 0 and nMore == 0 then
		return nil;
	end
	local nOverride = DB.getValue(nodeClass, "hc_signaturetotal", 0);
	if nOverride > 0 then
		return nOverride;
	end
	local nTotal = nMore;
	if nBasic == 1 and DB.getValue(nodeChar, "level", 0) >= 6 then
		nTotal = nTotal + 1;
	end
	return nTotal;
end

-- Ticked signature spells in a rank list (distinct names, originals only). The day's Arcane
-- Evolution pick (ae_signature = 1, set by the arcane-evolution extension) is an extra signature
-- spell and doesn't count toward the limit.
local function signatureNames(nodeClass, nRank)
	local aNames, tSeen = {}, {};
	for _, v in pairs(DB.getChildList(nodeClass, "levels.level" .. nRank .. ".spells")) do
		if isSignature(v) and not isCopy(v) and not isMarker(v) and DB.getValue(v, "ae_signature", 0) ~= 1 then
			local sKey = normName(DB.getValue(v, "name", ""));
			if not tSeen[sKey] then
				tSeen[sKey] = true;
				table.insert(aNames, DB.getValue(v, "name", ""));
			end
		end
	end
	return aNames;
end

-- Distinct signature spell names over all rank lists of a class.
local function classSignatureNames(nodeClass)
	local aNames, tSeen = {}, {};
	for nRank = 1, 10 do
		for _, sName in ipairs(signatureNames(nodeClass, nRank)) do
			local sKey = normName(sName);
			if not tSeen[sKey] then
				tSeen[sKey] = true;
				table.insert(aNames, sName);
			end
		end
	end
	return aNames;
end

-- Classes and ranks with more ticks than allowed, for the window (dragging a ticked spell to another
-- rank copies its tick without a click). Returns a text or nil. sClassPath nil: every class.
function getOverLimitText(sCharPath, sClassPath)
	local aOut = {};
	for _, nodeClass in pairs(DB.getChildList(DB.findNode(sCharPath or ""), "spellset")) do
		if ((sClassPath or "") == "" or DB.getPath(nodeClass) == sClassPath)
				and DB.getValue(nodeClass, "castertype", "") == "spontaneous" and isHeightenClass(nodeClass) and isEnabled(nodeClass) then
			local sLabel = DB.getValue(nodeClass, "label", "");
			local nTotal = getArchetypeSignatureTotal(nodeClass);
			if nTotal then
				local n = #classSignatureNames(nodeClass);
				if n > nTotal then
					table.insert(aOut, sLabel .. " (" .. n .. " of " .. nTotal .. ")");
				end
			else
				for nRank = 1, 10 do
					local n, nLimit = #signatureNames(nodeClass, nRank), getSignatureLimit(nodeClass, nRank);
					if n > nLimit then
						table.insert(aOut, sLabel .. " rank " .. nRank .. " (" .. n .. " of " .. nLimit .. ")");
					end
				end
			end
		end
	end
	if #aOut == 0 then
		return nil;
	end
	return "More signature spells ticked than allowed: " .. table.concat(aOut, ", ") .. ". Untick one, or see /hc siglimit if a feat allows more.";
end

-- Called when a signature box gets ticked. Returns true, or false and a message if the rank
-- (archetype classes: the class) now has more signature spells than its limit (the caller then
-- unticks the box).
function checkSignatureLimit(nodeSpell)
	if not canBeSignature(nodeSpell) or not isSignature(nodeSpell) then
		return true;
	end
	local nodeClass = classOf(nodeSpell);
	local sThis = normName(DB.getValue(nodeSpell, "name", ""));
	local nTotal = getArchetypeSignatureTotal(nodeClass);
	if nTotal then
		local aNames = classSignatureNames(nodeClass);
		if #aNames <= nTotal then
			return true;
		end
		local aOthers = {};
		for _, sName in ipairs(aNames) do
			if normName(sName) ~= sThis then
				table.insert(aOthers, sName);
			end
		end
		local sLabel = DB.getValue(nodeClass, "label", "");
		local sMsg;
		if nTotal == 0 then
			sMsg = sLabel .. " has no signature spells yet (an archetype gets one from level 6 with its basic spellcasting feat, more with the expert and master feats).";
		else
			sMsg = sLabel .. " is an archetype class: " .. nTotal .. " signature spell" .. ((nTotal == 1) and "" or "s")
				.. " in total, already chosen: " .. table.concat(aOthers, ", ") .. ". Untick one first.";
		end
		sMsg = sMsg .. " If a feat allows more: /hc siglimit total " .. (nTotal + 1) .. " @" .. sLabel;
		say(sMsg);
		return false, sMsg;
	end
	local nRank = slotRankOf(nodeSpell);
	local nLimit = getSignatureLimit(nodeClass, nRank);
	local aNames = signatureNames(nodeClass, nRank);
	if #aNames <= nLimit then
		return true;
	end
	local aOthers = {};
	for _, sName in ipairs(aNames) do
		if normName(sName) ~= sThis then
			table.insert(aOthers, sName);
		end
	end
	local sMsg = "rank " .. nRank .. " of " .. DB.getValue(nodeClass, "label", "") .. " already has "
		.. ((nLimit == 1) and "a signature spell" or (nLimit .. " signature spells")) .. " (" .. table.concat(aOthers, ", ")
		.. "). Untick that first, or raise the limit if a feat allows more: /hc siglimit " .. nRank .. " " .. (nLimit + 1)
		.. " @" .. DB.getValue(nodeClass, "label", "");
	say(sMsg);
	return false, sMsg;
end

-- Name box of a spell row (spell_header "name"): ticked signature spells get the
-- hc_signature_shade frame instead of the ruleset's fielddark (same offsets as the template).
-- Rows without the checkbox are left alone.
function shadeSignatureName(ctrlName, nodeSpell)
	if not ctrlName or not nodeSpell then
		return;
	end
	if not canBeSignature(nodeSpell) then
		-- Switched off (or never a signature row): undo our shade if a ticked spell had it.
		if isSignature(nodeSpell) then
			if ctrlName.isReadOnly() then
				ctrlName.setFrame(nil);
			else
				ctrlName.setFrame("fielddark", 10, 5, 10, 5);
			end
		end
		return;
	end
	if isSignature(nodeSpell) then
		ctrlName.setFrame("hc_signature_shade", 10, 5, 10, 5);
	elseif ctrlName.isReadOnly() then
		ctrlName.setFrame(nil);
	else
		ctrlName.setFrame("fielddark", 10, 5, 10, 5);
	end
end

-- Rows of the window list for a character: { sPath, nRank, sClass, sName, nPick }, sorted by
-- rank, class and name.
--   * signature spells of spontaneous classes: one row per spell and class (the lowest-rank
--     entry if a spell sits in several ranks); nRank is the spell's rank;
--   * heightened copies of prepared classes that are still prepared: nRank is the rank they
--     are prepared at, sPath their original, nPick preselects that rank.
-- Window text when a class (opened from its header button) has nothing to heighten; nil: default.
function getNoSpellsText(nodeClass)
	local sLabel = DB.getValue(nodeClass, "label", "");
	if DB.getValue(nodeClass, "castertype", "") ~= "spontaneous" then
		return "Nothing heightened in " .. sLabel .. " yet. Drag a spell of this class here to prepare it at a higher rank.";
	end
	local nTotal = getArchetypeSignatureTotal(nodeClass);
	if nTotal == 0 then
		return sLabel .. " has no signature spells yet (an archetype gets one from level 6 with its basic spellcasting feat), so none of its spells can be heightened.";
	end
	return "No signature spells in " .. sLabel .. " yet. Tick the signature box on one of its spell rows.";
end

-- sClassPath (optional): only this spell class (the window opened from a class header button).
function getSignatureSpells(sCharPath, sClassPath)
	local nodeChar = DB.findNode(sCharPath or "");
	local aOut, tBest = {}, {};
	if not nodeChar or not isEnabled(nodeChar) then
		return aOut;
	end
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if (sClassPath or "") ~= "" and DB.getPath(nodeClass) ~= sClassPath then
			-- another class: not listed
		else
			local sType = DB.getValue(nodeClass, "castertype", "");
			local sClass = DB.getValue(nodeClass, "label", "");
			for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
				for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
					if sType == "spontaneous" and isSignature(nodeSpell) and canBeSignature(nodeSpell) then
						local sName = DB.getValue(nodeSpell, "name", "");
						local sKey = DB.getPath(nodeClass) .. "|" .. normName(sName);
						local r = tBest[sKey];
						if not r or slotRankOf(nodeSpell) < r.nListRank then
							tBest[sKey] = {
								sPath = DB.getPath(nodeSpell),
								nRank = math.max(DB.getValue(nodeSpell, "level", 1), 1),
								sClass = sClass,
								sName = sName,
								nListRank = slotRankOf(nodeSpell),
							};
						end
					elseif sType ~= "spontaneous" and sType ~= "points" and isCopy(nodeSpell)
							and DB.getValue(nodeSpell, "prepared", 0) > 0 then
						local nodeSource = sourceOf(nodeSpell);
						if nodeSource then
							local nRank = slotRankOf(nodeSpell);
							tBest[DB.getPath(nodeSpell)] = {
								sPath = DB.getPath(nodeSource),
								nRank = nRank,
								sClass = sClass,
								sName = DB.getValue(nodeSource, "name", "") .. " (prepared "
									.. DB.getValue(nodeSpell, "prepared", 0) .. ", cast " .. DB.getValue(nodeSpell, "cast", 0) .. ")",
								nPick = nRank,
							};
						end
					end
				end
			end
		end
	end
	for k, r in pairs(tBest) do
		r.sSort = string.format("%02d|%s|%s|%s", r.nRank, string.lower(r.sClass), normName(r.sName), k);
		table.insert(aOut, r);
	end
	table.sort(aOut, function(x, y) return x.sSort < y.sSort; end);
	return aOut;
end

-- Returns the spell entry of a drag from a character sheet, or nil and a message.
function getDroppedSpell(draginfo)
	local node = nil;
	if draginfo.isType("spellmove") then
		node = draginfo.getDatabaseNode();
	elseif draginfo.isType("shortcut") then
		local _, sRecord = draginfo.getShortcutData();
		node = DB.findNode(sRecord or "");
	end
	if not node or not isSpellEntry(node) or not charAbove(node) then
		return nil, "Drag a spell from the spell list on your character sheet (by its name).";
	end
	if isMarker(node) then
		return nil, "That is an old heightened slot marker, not a spell.";
	end
	if isCopy(node) then
		local nodeSource = sourceOf(node);
		if not nodeSource then
			return nil, "That is a heightened copy whose original is gone; cast it from the sheet.";
		end
		node = nodeSource;
	end
	if not Session.IsHost and not DB.isOwner(node) then
		return nil, "That spell is not on your character.";
	end
	if not isEnabled(node) then
		return nil, offMessage(charAbove(node));
	end
	local nodeClass = classOf(node);
	local sSpellType = string.lower(DB.getValue(node, "spelltype", ""));
	if DB.getValue(nodeClass, "castertype", "") == "points" or sSpellType == "focus" then
		return nil, "Focus spells heighten automatically to half your level.";
	end
	if sSpellType == "cantrip" or slotRankOf(node) == 0 then
		return nil, "Cantrips heighten automatically to half your level.";
	end
	if not isHeightenClass(nodeClass) then
		return nil, DB.getValue(nodeClass, "label", "This class") .. " has no signature spells or heightening: cast its spells at the ranks they were learned at.";
	end
	if maxSlotRank(nodeClass) == 0 then
		return nil, DB.getValue(nodeClass, "label", "") .. " has no spell slots.";
	end
	if #heightenRanks(node) == 0 then
		return nil, DB.getValue(node, "name", "") .. ": " .. DB.getValue(nodeClass, "label", "")
			.. " has no slots at another rank this spell can be cast at.";
	end
	return node;
end

-- What the window shows for a spell entry.
function getSpellInfo(sPath)
	local node = DB.findNode(sPath or "");
	if not node then
		return nil;
	end
	local nodeClass = classOf(node);
	local nBase = math.max(DB.getValue(node, "level", 1), 1);
	return {
		sName = DB.getValue(node, "name", ""),
		sChar = DB.getValue(charOf(node), "name", ""),
		sCharPath = DB.getPath(charOf(node)),
		sClass = DB.getValue(nodeClass, "label", ""),
		bSpontaneous = (DB.getValue(nodeClass, "castertype", "") == "spontaneous"),
		nBase = nBase,
		nListRank = slotRankOf(node),
		aRanks = heightenRanks(node),
	};
end

local function capital(s)
	return (string.gsub(s or "", "^%l", string.upper));
end

local function fromWindow(fAction, sPath, nRank)
	local node = DB.findNode(sPath or "");
	if not node then
		return false, "The spell is no longer on the sheet.";
	end
	local bOk, sMsg = fAction(node, nRank);
	return bOk, capital(sMsg);
end

function castFromWindow(sPath, nRank)
	return fromWindow(castSpell, sPath, nRank);
end

function prepareFromWindow(sPath, nRank)
	return fromWindow(prepareSpell, sPath, nRank);
end

-- The copy the window shows for a spell at a rank, as soon as both are chosen: the prepared
-- copy if it is still prepared, else the hidden copy, created on demand (also for prepared
-- classes, as a preview; hc_levels goes at the next rest). Showing it spends nothing; only Cast
-- does. Returns the copy's path and a line for the panel saying whether a slot was spent, or nil.
function getPreviewCopy(sPath, nRank)
	local node = DB.findNode(sPath or "");
	if not node or (nRank or 0) <= 0 then
		return nil;
	end
	if not isEnabled(node) then
		return nil, offMessage(charAbove(node));
	end
	local nodeClass = classOf(node);
	local sSource = DB.getPath(node);
	local nodeCopy = findCopy(nodeClass, nRank, sSource, "levels");
	if nodeCopy and DB.getValue(nodeCopy, "prepared", 0) > 0 then
		refreshCopy(node, nodeCopy);
		return DB.getPath(nodeCopy), "Prepared " .. DB.getValue(nodeCopy, "prepared", 0) .. "x, cast " .. DB.getValue(nodeCopy, "cast", 0)
			.. "x. Press Cast to use a prepared one; rolling here spends nothing.";
	end
	if not Session.IsHost and not DB.isOwner(node) then
		return nil;
	end
	nodeCopy = getOrCreateCopy(node, nodeClass, nRank, "window");
	if not nodeCopy then
		return nil;
	end
	local nCasts = DB.getValue(nodeCopy, "hc_casts", 0);
	local sState;
	if nCasts > 0 then
		sState = "Cast " .. nCasts .. "x today at rank " .. nRank .. "; rolling again spends nothing.";
	elseif DB.getValue(nodeClass, "castertype", "") == "spontaneous" then
		sState = "PREVIEW: no slot spent. Press Cast to spend a rank-" .. nRank .. " slot.";
	else
		sState = "PREVIEW: not prepared at rank " .. nRank .. ". Press Prepare to put it into a rank-" .. nRank .. " slot.";
	end
	return DB.getPath(nodeCopy), sState;
end

--
-- Finding the character and the spell (chat commands)
--


-- Originals only: copies and old markers are skipped.
local function forEachSpell(nodeChar, fn)
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if isHeightenClass(nodeClass) then
			for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
				for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
					if not isMarker(nodeSpell) and not isCopy(nodeSpell) then
						fn(nodeClass, nodeSpell);
					end
				end
			end
		end
	end
end

-- Returns the master entry: exact (normalised) name match first, else substring;
-- within the matches prefer spontaneous classes, then the lowest rank list (the
-- un-heightened entry). sClassQuery limits the search to classes whose label contains it.
local function findSpell(nodeChar, sQuery, sClassQuery)
	local sQ = normName(sQuery);
	local sC = string.lower(trim(sClassQuery or ""));
	if sQ == "" then
		return nil;
	end
	local aExact, aPart = {}, {};
	forEachSpell(nodeChar, function(nodeClass, nodeSpell)
		if sC ~= "" and not string.find(string.lower(DB.getValue(nodeClass, "label", "")), sC, 1, true) then
			return;
		end
		local sName = normName(DB.getValue(nodeSpell, "name", ""));
		if sName == sQ then
			table.insert(aExact, { nodeClass, nodeSpell });
		elseif string.find(sName, sQ, 1, true) then
			table.insert(aPart, { nodeClass, nodeSpell });
		end
	end);
	local aMatches = (#aExact > 0) and aExact or aPart;
	local rBest, nBestScore = nil, nil;
	local tClasses, aClassNames = {}, {};
	for _, r in ipairs(aMatches) do
		local sLabel = DB.getValue(r[1], "label", "");
		if not tClasses[sLabel] then
			tClasses[sLabel] = true;
			table.insert(aClassNames, sLabel);
		end
		local nScore = slotRankOf(r[2]);
		if DB.getValue(r[1], "castertype", "") ~= "spontaneous" then
			nScore = nScore + 100;
		end
		if not nBestScore or nScore < nBestScore then
			rBest, nBestScore = r, nScore;
		end
	end
	if not rBest then
		return nil;
	end
	return rBest[2], rBest[1], aClassNames;
end

local function getCharacter(sSpellQuery)
	if not Session.IsHost then
		local sId = User.getCurrentIdentity();
		if (sId or "") ~= "" then
			local nodeChar = DB.findNode("charsheet." .. sId);
			if nodeChar then
				return nodeChar;
			end
		end
		return nil, "select your character (chat identity) first.";
	end
	-- Host: the active combatant if it is a PC, else the one PC that has the spell.
	local nodeCT = CombatManager.getActiveCT();
	if nodeCT then
		local rActor = ActorManager.resolveActor(nodeCT);
		local nodeActive = rActor and ActorManager.isPC(rActor) and ActorManager.getCreatureNode(rActor) or nil;
		-- A combat tracker entry can outlive its character (deleted and imported again): skip it then.
		if nodeActive and DB.findNode(DB.getPath(nodeActive)) then
			return nodeActive;
		end
	end
	local aFound = {};
	for _, nodeChar in pairs(DB.getChildList("charsheet")) do
		if (sSpellQuery or "") ~= "" then
			if findSpell(nodeChar, sSpellQuery) then
				table.insert(aFound, nodeChar);
			end
		elseif hasHeightenClass(nodeChar) then
			-- No spell named (/hc, /hc on|off): the single PC with a class this extension works on.
			table.insert(aFound, nodeChar);
		end
	end
	if #aFound == 1 then
		return aFound[1];
	end
	if (sSpellQuery or "") == "" then
		return nil, "GM: make the PC the active combatant (several or no PCs have a spell class Heightened Cast works on).";
	end
	return nil, "GM: make the PC the active combatant (several or no PCs have that spell).";
end

--
-- Chat commands
--

local HELP = {
	"Heightened Cast: cast or prepare spells at a higher rank and count the slots; signature spells for spontaneous casters. Off by default. Commands:",
	"/hc  open the Heightened Cast window (or click the arrow button in a spell class header); switches Heightened Cast on for your character",
	"/hc on | off  switch Heightened Cast on or off for your character (other characters are never changed); off hides its buttons, boxes and markers, stops counting and changing anything, and keeps your ticks and copies for /hc on",
	"/hc <rank> <spell> [@class]  cast <spell> at <rank> and open the window to roll it: spontaneous classes spend a rank-N slot (^N in the rank header; Undo cast in the window gives it back); prepared classes cast a copy prepared there",
	"/hc prepare <rank> <spell> [@class]  prepared classes: put a '<spell> (Rank N)' copy into that rank and prepare it",
	"/hc cleanup  before you stop using it: remove every heightened copy and counter from your character and switch Heightened Cast off (signature ticks stay)",
	"/hc list  heightened casts (per rank) and prepared heightened copies on your character",
	"/hc signatures  one-time conversion: tick every spontaneous spell whose name has the old (S) prefix and remove the prefix from the name",
	"/hc siglimit [<rank> <n> | all <n>] [@class]  show or set how many signature spells a rank may have (default 1; a feat may allow more)",
	"/hc siglimit total <n> @class  archetype classes (e.g. Bard Spellcasting): total signature spells (default from the basic/expert/master spellcasting feats; 0: back to that)",
};

-- "<rank> <spell> [@class]" -> nodeSpell, nRank, notes; or nil and a message.
local function resolveArgs(sArgs, sUsage)
	local sRank, sRest = string.match(sArgs, "^(%d+)%s+(.+)$");
	local nRank = tonumber(sRank or "");
	if not nRank then
		return nil, "usage: " .. sUsage;
	end
	local sSpell, sClass = string.match(sRest, "^(.-)%s*@%s*(.+)$");
	sSpell = sSpell or sRest;
	local nodeChar, sErr = getCharacter(sSpell);
	if not nodeChar then
		return nil, sErr;
	end
	if isSwitchedOff(nodeChar) then
		return nil, offMessage(nodeChar);
	end
	local nodeSpell, _, aClassNames = findSpell(nodeChar, sSpell, sClass);
	if not nodeSpell then
		return nil, "no spell matching '" .. sSpell .. "' on " .. DB.getValue(nodeChar, "name", "?") .. ".";
	end
	local sSpellType = string.lower(DB.getValue(nodeSpell, "spelltype", ""));
	if sSpellType == "cantrip" or sSpellType == "focus" or slotRankOf(nodeSpell) == 0 then
		return nil, DB.getValue(nodeSpell, "name", "") .. " is a cantrip or focus spell; those heighten automatically to half your level.";
	end
	local sNote = "";
	if #aClassNames > 1 then
		sNote = " (found in " .. table.concat(aClassNames, ", ") .. "; add @<class> to pick another)";
	end
	return nodeSpell, nRank, sNote;
end

-- Opens the window on nodeSpell at nRank, so the ready copy can be rolled there.
local function showInWindow(nodeSpell, nRank)
	local w = openWindow(nodeSpell);
	if w and w.showSpell then
		w.showSpell(DB.getPath(nodeSpell), nRank);
	end
end

local function cmdCast(sArgs)
	local nodeSpell, nRank, sNote = resolveArgs(sArgs, HELP[4]);
	if not nodeSpell then
		say(nRank);
		return;
	end
	autoEnable(charAbove(nodeSpell));
	local bOk, sMsg = castSpell(nodeSpell, nRank);
	say(sMsg .. sNote);
	if bOk then
		showInWindow(nodeSpell, nRank);
	end
end

local function cmdPrepare(sArgs)
	local nodeSpell, nRank, sNote = resolveArgs(sArgs, HELP[5]);
	if not nodeSpell then
		say(nRank);
		return;
	end
	autoEnable(charAbove(nodeSpell));
	local bOk, sMsg = prepareSpell(nodeSpell, nRank);
	say(sMsg .. sNote);
	if bOk then
		showInWindow(nodeSpell, nRank);
	end
end

local function cmdList()
	local nodeChar, sErr = getCharacter("");
	if not nodeChar then
		say(sErr);
		return;
	end
	local aOut = {};
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local sClass = " [" .. DB.getValue(nodeClass, "label", "") .. "]";
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			if DB.getValue(nodeLevel, "hc_cast", 0) > 0 then
				table.insert(aOut, "rank " .. DB.getValue(nodeLevel, "level", 0) .. sClass .. " ^"
					.. DB.getValue(nodeLevel, "hc_cast", 0) .. ": " .. castNames(nodeLevel));
			end
			for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
				if isCopy(nodeSpell) then
					table.insert(aOut, DB.getValue(nodeSpell, "name", "") .. sClass .. " prepared " .. DB.getValue(nodeSpell, "prepared", 0)
						.. ", cast " .. DB.getValue(nodeSpell, "cast", 0));
				end
			end
		end
	end
	if #aOut == 0 then
		say("no heightened casts or copies.");
	else
		say(table.concat(aOut, "; "));
	end
end

local function cmdSignatures()
	local nodeChar, sErr = getCharacter("");
	if not nodeChar then
		say(sErr);
		return;
	end
	if not autoEnable(nodeChar) then
		return;
	end
	local aMarked, tNames = {}, {};
	local nRenamed = 0;
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			for _, nodeSpell in pairs(DB.getChildList(nodeLevel, "spells")) do
				local sName = DB.getValue(nodeSpell, "name", "");
				if hasSignaturePrefix(sName) and (canBeSignature(nodeSpell) or isCopy(nodeSpell)) then
					if not isCopy(nodeSpell) then
						DB.setValue(nodeSpell, "hc_signature", "number", 1);
						local sShort = normName(sName);
						if not tNames[sShort] then
							tNames[sShort] = true;
							table.insert(aMarked, sShort);
						end
					end
					DB.setValue(nodeSpell, "name", "string", stripSignaturePrefix(sName));
					nRenamed = nRenamed + 1;
				end
			end
		end
	end
	if nRenamed == 0 then
		say("no spontaneous spells with the (S) prefix on " .. DB.getValue(nodeChar, "name", "?") .. ".");
		return;
	end
	table.sort(aMarked);
	refreshWindow(nodeChar);
	say("ticked as signature and removed (S) from the name on " .. DB.getValue(nodeChar, "name", "?") .. ": "
		.. table.concat(aMarked, ", ") .. " (" .. nRenamed .. " entries).");
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		if DB.getValue(nodeClass, "castertype", "") == "spontaneous" then
			for nRank = 1, 10 do
				local aNames = signatureNames(nodeClass, nRank);
				if not getArchetypeSignatureTotal(nodeClass) and #aNames > getSignatureLimit(nodeClass, nRank) then
					say("note: rank " .. nRank .. " of " .. DB.getValue(nodeClass, "label", "") .. " now has " .. #aNames
						.. " signature spells (" .. table.concat(aNames, ", ") .. "), more than its limit of "
						.. getSignatureLimit(nodeClass, nRank) .. ". Untick one, or /hc siglimit " .. nRank .. " " .. #aNames .. ".");
				end
			end
		end
	end
end

-- /hc siglimit [<rank>|all <n>] [@class]: show or set the signature limit.
local function cmdSigLimit(sArgs)
	local nodeChar, sErr = getCharacter("");
	if not nodeChar then
		say(sErr);
		return;
	end
	if not isEnabled(nodeChar) then
		say(isSwitchedOff(nodeChar) and offMessage(nodeChar) or ("Heightened Cast is not on for " .. DB.getValue(nodeChar, "name", "?") .. "; /hc on switches it on."));
		return;
	end
	local sMain, sClassQ = string.match(sArgs, "^(.-)%s*@%s*(.+)$");
	sMain = trim(sMain or sArgs);
	sClassQ = string.lower(trim(sClassQ or ""));
	-- The class: matching @class, else the spontaneous class with the most signature ticks.
	local nodeClass, nBest = nil, -1;
	for _, c in pairs(DB.getChildList(nodeChar, "spellset")) do
		if DB.getValue(c, "castertype", "") == "spontaneous" then
			local sLabel = string.lower(DB.getValue(c, "label", ""));
			if sClassQ ~= "" then
				if string.find(sLabel, sClassQ, 1, true) and not nodeClass then
					nodeClass = c;
				end
			else
				local n = 0;
				for nRank = 1, 10 do
					n = n + #signatureNames(c, nRank);
				end
				if n > nBest then
					nodeClass, nBest = c, n;
				end
			end
		end
	end
	if not nodeClass then
		say("no spontaneous class" .. ((sClassQ ~= "") and (" matching '" .. sClassQ .. "'") or "") .. " on " .. DB.getValue(nodeChar, "name", "?") .. ".");
		return;
	end
	local sLabel = DB.getValue(nodeClass, "label", "");
	local sRank, sN = string.match(sMain, "^(%w+)%s+(%d+)$");
	if sRank and string.lower(sRank) == "total" then
		if not getArchetypeSignatureTotal(nodeClass) then
			say(sLabel .. " is not an archetype class, so it has no total; set the limit per rank: /hc siglimit <rank 1-10 | all> <n> @" .. sLabel);
			return;
		end
		DB.setValue(nodeClass, "hc_signaturetotal", "number", tonumber(sN) or 0);
		sRank = nil;
		sMain = "";
	end
	local nTotal = getArchetypeSignatureTotal(nodeClass);
	if nTotal then
		if sRank then
			say(sLabel .. " is an archetype class with a total limit: /hc siglimit total <n> @" .. sLabel .. " (0: back to the feats).");
			return;
		end
		say("signature spells of " .. sLabel .. " (archetype, ticked/total): " .. #classSignatureNames(nodeClass) .. "/" .. nTotal .. ".");
		return;
	end
	if sRank then
		local nRank = tonumber(sRank);
		if string.lower(sRank) ~= "all" and not (nRank and nRank >= 1 and nRank <= 10) then
			say("usage: /hc siglimit <rank 1-10 | all> <n> [@class]");
			return;
		end
		setSignatureLimit(nodeClass, nRank, tonumber(sN));
	elseif sMain ~= "" then
		say("usage: /hc siglimit [<rank 1-10 | all> <n>] [@class]");
		return;
	end
	local aOut = {};
	for nRank = 1, 10 do
		if availableSlots(nodeClass, nRank) > 0 then
			table.insert(aOut, "rank " .. nRank .. ": " .. #signatureNames(nodeClass, nRank) .. "/"
				.. ((getSignatureLimit(nodeClass, nRank) >= NO_LIMIT) and "any" or getSignatureLimit(nodeClass, nRank)));
		end
	end
	say("signature spells of " .. sLabel .. " (ticked/limit): " .. table.concat(aOut, ", ") .. ".");
end

-- Removes copies, counters and hidden lists, also while switched off, and switches the character off
-- (else the next open window would make a new hidden copy). Signature ticks stay. Returns a message.
function cleanup(nodeChar)
	if not nodeChar then
		return "no character.";
	end
	if not Session.IsHost and not DB.isOwner(nodeChar) then
		return "that is not your character.";
	end
	local w = Interface.findWindow and Interface.findWindow("heightened_cast", "");
	if w and w.getCharacter and w.getCharacter() == DB.getPath(nodeChar) then
		w.close();
	end
	DB.setValue(nodeChar, "hc_enabled", "number", 0);
	cleanupLegacy(nodeChar);
	local n = removeCopies(nodeChar, "all") or 0;
	resetHeightenedCasts(nodeChar);
	for _, nodeClass in pairs(DB.getChildList(nodeChar, "spellset")) do
		local nodeHidden = DB.getChild(nodeClass, HIDDEN);
		if nodeHidden then
			DB.deleteNode(nodeHidden);
		end
		SpellManager.updateSpellClassCounts(nodeClass);
	end
	return "cleaned up " .. DB.getValue(nodeChar, "name", "?") .. ": " .. n .. " heightened copies and all heightened cast counters removed,"
		.. " Heightened Cast switched off. Signature ticks stay for a later /hc on.";
end

function onSlashCommand(_, sParams)
	local sArgs = trim(sParams);
	local sCmd, sRest = string.match(sArgs, "^(%a+)%s*(.*)$");
	sCmd = string.lower(sCmd or "");
	if sArgs == "" or sCmd == "window" then
		openWindow((getCharacter("")));
	elseif (sCmd == "on" or sCmd == "off") and trim(sRest) == "" then
		local nodeChar, sErr = getCharacter("");
		say(nodeChar and setEnabled(nodeChar, sCmd == "on") or sErr);
	elseif sCmd == "help" then
		for _, s in ipairs(HELP) do
			say(s);
		end
	elseif sCmd == "prepare" or sCmd == "prep" then
		cmdPrepare(trim(sRest));
	elseif sCmd == "cleanup" and trim(sRest) == "" then
		local nodeChar, sErr = getCharacter("");
		say(nodeChar and cleanup(nodeChar) or sErr);
	elseif sCmd == "list" then
		cmdList();
	elseif sCmd == "signatures" or sCmd == "signature" then
		cmdSignatures();
	elseif sCmd == "siglimit" then
		cmdSigLimit(trim(sRest));
	else
		cmdCast(sArgs);
	end
end

--
-- Ruleset hooks
--

-- Overnight rest: the ruleset resets cast counts; also remove cast copies and unprepared copies.
-- The extra steps after each ruleset function run protected: an error in them is logged and
-- never stops the ruleset (e.g. the GM's "rest all" looping over every PC).
local function guarded(sWhat, f, ...)
	local bOk, sErr = pcall(f, ...);
	if not bOk then
		Debug.console("Heightened Cast: error after " .. sWhat .. ": " .. tostring(sErr));
	end
end

-- Switched off (/hc off): only the day's hidden data (counters, hidden copies) is cleared, so it
-- doesn't come back as spent slots after /hc on; nothing visible on the sheet is touched.
local function afterRest(nodeCaster)
	resetHeightenedCasts(nodeCaster);
	if not isEnabled(nodeCaster) then
		for _, nodeClass in pairs(DB.getChildList(nodeCaster, "spellset")) do
			local nodeHidden = DB.getChild(nodeClass, HIDDEN);
			if nodeHidden then
				DB.deleteNode(nodeHidden);
			end
		end
		refreshWindow(nodeCaster);
		return;
	end
	removeCopies(nodeCaster, "rest");
	cleanupLegacy(nodeCaster);
	refreshWindow(nodeCaster);
end

local function resetSpellsHC(nodeCaster, ...)
	fResetSpells(nodeCaster, ...);
	if nodeCaster then
		guarded("resetSpells", afterRest, nodeCaster);
	end
end

-- "Reset prepared" on a spell class: also remove the prepared copies.
local function resetPreparedHC(nodeCaster, ...)
	fResetPrepared(nodeCaster, ...);
	if nodeCaster then
		guarded("resetPrepared", function()
			if not isEnabled(nodeCaster) then
				return;
			end
			removeCopies(nodeCaster, "prepared");
			refreshWindow(nodeCaster);
		end);
	end
end

-- Slot counts: add each rank's heightened casts (hc_cast) to the ruleset's totalcast (characters
-- switched on only; switched off, the sheet counts as without the extension).
local function updateCountsHC(nodeClass, ...)
	fUpdateCounts(nodeClass, ...);
	if not nodeClass or DB.getValue(nodeClass, "castertype", "") ~= "spontaneous" or not isEnabled(nodeClass) then
		return;
	end
	guarded("updateSpellClassCounts", function()
		for _, nodeLevel in pairs(DB.getChildList(nodeClass, "levels")) do
			local n = DB.getValue(nodeLevel, "hc_cast", 0);
			if n > 0 then
				DB.setValue(nodeLevel, "totalcast", "number", DB.getValue(nodeLevel, "totalcast", 0) + n);
			end
		end
	end);
end

function onInit()
	if not (SpellManager and SpellManager.resetSpells and SpellManager.resetPrepared
			and SpellManager.updateSpellClassCounts) then
		Debug.console("Heightened Cast: ruleset functions not found; extension disabled.");
		return;
	end
	-- Never wrap our own wrapper (it would call itself).
	if SpellManager.resetSpells ~= resetSpellsHC then
		fResetSpells = SpellManager.resetSpells;
		SpellManager.resetSpells = resetSpellsHC;
	end
	if SpellManager.resetPrepared ~= resetPreparedHC then
		fResetPrepared = SpellManager.resetPrepared;
		SpellManager.resetPrepared = resetPreparedHC;
	end
	if SpellManager.updateSpellClassCounts ~= updateCountsHC then
		fUpdateCounts = SpellManager.updateSpellClassCounts;
		SpellManager.updateSpellClassCounts = updateCountsHC;
	end

	if Session.IsHost then
		for _, nodeChar in pairs(DB.getChildList("charsheet")) do
			guarded("start", function()
				-- Off by default: only characters switched on are touched.
				if isEnabled(nodeChar) then
					cleanupLegacy(nodeChar);
				end
			end);
		end
	end

	Comm.registerSlashHandler(SLASH, onSlashCommand, "[on | off | <rank> <spell> | prepare <rank> <spell> | list | signatures | siglimit | cleanup | help]");
end

function onClose()
	-- Put the originals back only where our wrapper is still in place (another extension may
	-- have wrapped ours since).
	if fResetSpells and SpellManager.resetSpells == resetSpellsHC then
		SpellManager.resetSpells = fResetSpells;
	end
	if fResetPrepared and SpellManager.resetPrepared == resetPreparedHC then
		SpellManager.resetPrepared = fResetPrepared;
	end
	if fUpdateCounts and SpellManager.updateSpellClassCounts == updateCountsHC then
		SpellManager.updateSpellClassCounts = fUpdateCounts;
	end
end
