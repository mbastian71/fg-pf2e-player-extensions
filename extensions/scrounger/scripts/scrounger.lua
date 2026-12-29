-- Scrounger: Cobble Together window for the Magical Scrounger feat.
--
--
-- Magical Scrounger (Scrounger archetype, Player Core 2): once per day the character can Cobble
-- Together a temporary magic item. The item has to be common, magical, at most half the
-- character's level, and something that can be held, wielded or worn. It can't be a consumable,
-- a rune or an item with runes. Craft requirements still apply.
--
-- The window lists the item records of all loaded modules (and the campaign's own items) that
-- pass these tests, with a full-text search over name, traits, type, usage, craft requirements
-- and description. Items the code can't decide (usage missing, affixed items, cursed items) are
-- listed as "check" with the reason; with "Show excluded" the items that fail a test are listed
-- too, greyed out, with the test they fail. Nothing is written to the database, except the
-- opt-in, off by default: /sc on (or opening the window with /sc on one's own character
-- that never chose) sets sc_enabled = 1; /sc off sets it to 0 (no button, /sc says it
-- is off) until /sc on. Characters that never used it get no node.

local SLASH = "sc";
local FEAT = "magical scrounger";
local ITEM_PATHS = { "item", "reference.equipment", "reference.weapon", "reference.armor",
	"reference.magicitems", "reference.newitems" };
local MAGIC_TRAITS = { magical = true, arcane = true, divine = true, occult = true, primal = true };
local RARE_TRAITS = { uncommon = true, rare = true, unique = true };
-- Words after "+N " that mean a bonus, not a potency rune ("+1 item bonus", "+2 to ...").
local BONUS_WORDS = { item = true, status = true, circumstance = true, bonus = true, to = true,
	on = true, penalty = true, ["and"] = true, ["or"] = true, per = true, ["for"] = true };

--
-- Helpers
--

local function trim(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"));
end

local function say(s)
	ChatManager.SystemMessage("Scrounger: " .. s);
end

-- Formatted text to plain text: tags become spaces, common entities decoded, spaces collapsed.
function plainText(s)
	s = tostring(s or "");
	s = string.gsub(s, "<[^>]*>", " ");
	s = string.gsub(s, "&amp;", "&");
	s = string.gsub(s, "&lt;", "<");
	s = string.gsub(s, "&gt;", ">");
	s = string.gsub(s, "&quot;", "\"");
	s = string.gsub(s, "&apos;", "'");
	s = string.gsub(s, "%s+", " ");
	return trim(s);
end

local function traitSet(sTraits)
	local t = {};
	for sPart in string.gmatch(string.lower(tostring(sTraits or "")), "[^,;]+") do
		local s = trim(sPart);
		if s ~= "" then
			t[s] = true;
		end
	end
	return t;
end

local function kindText(rec)
	return string.lower((rec.type or "") .. " " .. (rec.subtype or "") .. " " .. (rec.itemtype or ""));
end

local function isArmament(rec)
	local s = kindText(rec);
	return string.find(s, "weapon", 1, true) ~= nil or string.find(s, "armor", 1, true) ~= nil
		or string.find(s, "shield", 1, true) ~= nil or string.find(s, "handwraps", 1, true) ~= nil
		or string.find(string.lower(rec.name or ""), "handwraps", 1, true) ~= nil;
end

-- A weapon, armor or shield whose name starts with "+N" or whose description calls it a
-- "+N <something>" ("+1 striking dagger", "+1 chain shirt", "+1 striking shield boss").
function hasRunes(rec)
	if not isArmament(rec) then
		return false;
	end
	if string.match(rec.name or "", "^%s*%+%d") then
		return true;
	end
	local sDesc = string.lower(rec.desc or "");
	for sWord in string.gmatch(sDesc, "%+%d+%s+([%a%-]+)") do
		if not BONUS_WORDS[sWord] then
			return true;
		end
	end
	return false;
end

-- Staves, robes and other items whose text gives them runes ("functions as a +1 striking staff"). Only a
-- hint: some of them just create such a weapon, so these are listed as "check".
function mentionsRunes(rec)
	local sDesc = string.lower(rec.desc or "");
	return string.find(sDesc, "%+%d+%s+striking") ~= nil or string.find(sDesc, "%+%d+%s+resilient") ~= nil
		or string.find(sDesc, "%+%d+%s+weapon") ~= nil;
end

-- "ok", "check" or "no", and the reason for the last two.
local function usageStatus(rec)
	local u = string.lower(trim(rec.usage));
	if string.find(u, "tattoo", 1, true) or string.find(u, "implant", 1, true) then
		return "no", "usage: " .. u;
	end
	-- "etched onto footwear / clothing / a container": accessory and other runes.
	if string.find(u, "etched", 1, true) then
		return "no", "rune (" .. u .. ")";
	end
	if string.find(u, "held", 1, true) or string.find(u, "wield", 1, true)
			or string.find(u, "worn", 1, true) or string.find(u, "strapped", 1, true) then
		return "ok";
	end
	if u == "" or u == "-" then
		-- Weapons are wielded, armor worn; grimoires are books held in a hand.
		if isArmament(rec) or string.find(string.lower(rec.traits .. " " .. kindText(rec)), "grimoire", 1, true) then
			return "ok";
		end
		return "check", "usage not given";
	end
	return "check", "usage: " .. u;
end

-- Tests one item against the feat. nMax: highest item level allowed.
-- Returns "ok", "check" or "no", and a reason for the last two. bSkip is true for items that
-- are never listed (too high, not magical): they would only bury the list.
function classify(rec, nMax)
	if (rec.level or 0) > nMax then
		return "no", "level " .. (rec.level or 0) .. " > " .. nMax, true;
	end
	local tTraits = traitSet(rec.traits);
	local bMagic = false;
	for k in pairs(MAGIC_TRAITS) do
		if tTraits[k] then
			bMagic = true;
		end
	end
	if not bMagic and not string.find(kindText(rec), "magic", 1, true) then
		return "no", "not magical", true;
	end
	for k in pairs(RARE_TRAITS) do
		if tTraits[k] then
			return "no", k;
		end
	end
	if tTraits["consumable"] or string.find(kindText(rec), "consumable", 1, true) then
		return "no", "consumable";
	end
	if tTraits["rune"] or string.find(kindText(rec), "rune", 1, true) then
		return "no", "rune";
	end
	if hasRunes(rec) then
		return "no", "has runes";
	end
	local sStatus, sReason = usageStatus(rec);
	if sStatus ~= "ok" then
		return sStatus, sReason;
	end
	if tTraits["cursed"] or string.find(kindText(rec), "cursed", 1, true) then
		return "check", "cursed";
	end
	if mentionsRunes(rec) then
		return "check", "text mentions runes";
	end
	return "ok";
end

--
-- Item records
--

local _tCache = nil;

local function getText(node, sField)
	local v = DB.getValue(node, sField);
	if v == nil then
		return "";
	end
	return tostring(v);
end

local function readRecord(node)
	local rec = {
		path = DB.getPath(node),
		name = trim(getText(node, "name")),
		level = tonumber(getText(node, "level")) or 0,
		traits = trim(getText(node, "traits")),
		type = trim(getText(node, "type")),
		subtype = trim(getText(node, "subtype")),
		itemtype = trim(getText(node, "itemtype")),
		usage = trim(getText(node, "methodofuse")),
		craft = plainText(getText(node, "craftrequirements")),
		desc = plainText(getText(node, "description")),
		module = DB.getModule and DB.getModule(node) or "",
	};
	if (rec.module or "") == "" then
		rec.module = "campaign";
	end
	rec.search = string.lower(table.concat({ rec.name, rec.traits, rec.type, rec.subtype,
		rec.usage, rec.craft, rec.desc }, " \1 "));
	return rec;
end

-- All item records, one per name. The campaign's own items ("item") are read first, so a
-- campaign copy wins over a module record of the same name (the GM may have fixed it).
-- Unidentified items are skipped on player clients (their real name would leak).
-- Cached until scanItems(true).
function scanItems(bRescan)
	if _tCache and not bRescan then
		return _tCache;
	end
	local tByName, aList = {}, {};
	for _, sPath in ipairs(ITEM_PATHS) do
		for _, node in pairs(DB.getChildrenGlobal(sPath)) do
			local bHidden = not Session.IsHost and DB.getValue(node, "isidentified", 1) == 0;
			local rec = (not bHidden) and readRecord(node) or nil;
			if rec and rec.name ~= "" then
				local sKey = string.lower(rec.name);
				local recOld = tByName[sKey];
				if not recOld then
					tByName[sKey] = rec;
					table.insert(aList, rec);
				elseif rec.module ~= recOld.module then
					recOld.also = (recOld.also and (recOld.also .. ", ") or "") .. rec.module;
				end
			end
		end
	end
	_tCache = aList;
	return aList;
end

-- Records for the window: { rec, status, reason } sorted by level (highest first), then name.
function getCandidates(nMax, bCheck, bExcluded)
	local aOut = {};
	for _, rec in ipairs(scanItems()) do
		local sStatus, sReason, bSkip = classify(rec, nMax);
		if sStatus == "ok" or (sStatus == "check" and bCheck) or (sStatus == "no" and bExcluded and not bSkip) then
			table.insert(aOut, { rec = rec, status = sStatus, reason = sReason });
		end
	end
	table.sort(aOut, function(a, b) return sortAfter(b, a); end);
	return aOut;
end

-- Window list order: level high to low, then name. true = t1 goes after t2 (FG onSortCompare).
function sortAfter(t1, t2)
	if not t1 or not t2 then
		return false;
	end
	if t1.rec.level ~= t2.rec.level then
		return t1.rec.level < t2.rec.level;
	end
	local s1, s2 = string.lower(t1.rec.name), string.lower(t2.rec.name);
	if s1 ~= s2 then
		return s1 > s2;
	end
	return t1.rec.path > t2.rec.path;
end

--
-- Search
--

-- Words must all appear (any field); "quoted phrases" count as one word; -word must not appear.
function parseQuery(s)
	local q = { pos = {}, neg = {} };
	s = string.lower(tostring(s or ""));
	s = string.gsub(s, "(%-?)\"([^\"]*)\"?", function(sMinus, sPhrase)
		sPhrase = trim(sPhrase);
		if sPhrase ~= "" then
			table.insert(sMinus == "-" and q.neg or q.pos, sPhrase);
		end
		return " ";
	end);
	for sWord in string.gmatch(s, "%S+") do
		if string.sub(sWord, 1, 1) == "-" then
			if #sWord > 1 then
				table.insert(q.neg, string.sub(sWord, 2));
			end
		else
			table.insert(q.pos, sWord);
		end
	end
	return q;
end

-- true and a snippet ("...text around the first word not in the name...") when rec matches.
function matchRecord(rec, q)
	for _, w in ipairs(q.neg) do
		if string.find(rec.search, w, 1, true) then
			return false;
		end
	end
	local sSnippet = nil;
	local sName = string.lower(rec.name);
	for _, w in ipairs(q.pos) do
		if not string.find(rec.search, w, 1, true) then
			return false;
		end
		if not sSnippet and not string.find(sName, w, 1, true) then
			local nAt = string.find(string.lower(rec.desc), w, 1, true);
			local sFrom = rec.desc;
			if not nAt then
				nAt = string.find(string.lower(rec.craft), w, 1, true);
				sFrom = rec.craft;
			end
			if nAt then
				local nStart = math.max(1, nAt - 35);
				local nEnd = math.min(#sFrom, nAt + #w + 45);
				sSnippet = (nStart > 1 and "..." or "") .. string.sub(sFrom, nStart, nEnd) .. (nEnd < #sFrom and "..." or "");
			end
		end
	end
	return true, sSnippet;
end

--
-- Character
--

-- Extra spaces and a remark in brackets after the name don't matter.
local function hasFeat(nodeChar, sFeat)
	for _, v in pairs(DB.getChildList(nodeChar, "featlist")) do
		local sName = string.gsub(string.lower(DB.getValue(v, "name", "")), "%s+", " ");
		if trim((string.gsub(sName, "%s*%b()%s*$", ""))) == sFeat then
			return true;
		end
	end
	return false;
end

function hasMagicalScrounger(nodeChar)
	return nodeChar ~= nil and hasFeat(nodeChar, FEAT);
end

-- Opt-in per character, off by default: sc_enabled = 1 (/sc on, or /sc on one's own
-- character that never chose). /sc off sets sc_enabled = 0 (if it was ever switched on).
function isDisabled(nodeChar)
	return nodeChar ~= nil and DB.getValue(nodeChar, "sc_enabled", 0) ~= 1;
end

-- Inventory tab button: the feat, and not switched off.
function showButton(nodeChar)
	return hasMagicalScrounger(nodeChar) and not isDisabled(nodeChar);
end

local function canEdit(nodeChar)
	return Session.IsHost or DB.isOwner(nodeChar);
end

function setEnabled(nodeChar, bOn)
	if not nodeChar then
		return "no character found (player: select your character as chat identity; GM: make the PC the active combatant).";
	end
	if not canEdit(nodeChar) then
		return "you can only switch Scrounger on or off for your own character.";
	end
	if bOn and not hasMagicalScrounger(nodeChar) then
		return "Scrounger needs the Magical Scrounger feat on " .. DB.getValue(nodeChar, "name", "?") .. "; nothing changed.";
	end
	if bOn then
		DB.setValue(nodeChar, "sc_enabled", "number", 1);
	else
		-- Saved even if it was never on, so a later /sc doesn't switch it on (like /hc off, /sb off).
		DB.setValue(nodeChar, "sc_enabled", "number", 0);
	end
	return "Scrounger is " .. (bOn and "on" or "off") .. " for " .. DB.getValue(nodeChar, "name", "?") .. ": the sack button on the Inventory tab is "
		.. (bOn and "shown" or "hidden") .. ".";
end

function getMaxLevel(nodeChar)
	return math.floor((DB.getValue(nodeChar, "level", 0) or 0) / 2);
end

-- Text of the detail box until an item is clicked: the feat's limits in short. A player's machine can't
-- read modules whose data is for the GM only.
function getIntro()
	local s = "Cobble Together: you need the item's formula, 10 minutes and a Crafting check, once per day. The item is temporary (1d4 hours).\n"
		.. "Dragging an item to the inventory adds an ordinary, permanent item: delete it yourself when it falls apart.";
	if not Session.IsHost then
		s = s .. "\nItems from GM-only modules such as GM Core may be missing in this list; ask the GM to open it with /sc.";
	end
	return s;
end

-- Header line of the window.
function getHeader(nodeChar)
	if not nodeChar then
		return "No character: items up to the level set on the right.";
	end
	local sName = DB.getValue(nodeChar, "name", "?");
	local nLevel = DB.getValue(nodeChar, "level", 0);
	local s = string.format("%s, level %d: Cobble Together items up to level %d (half your level).",
		sName, nLevel, getMaxLevel(nodeChar));
	if not hasMagicalScrounger(nodeChar) then
		s = s .. " (Magical Scrounger isn't in the feat list.)";
	end
	return s;
end

-- Text of the detail box for one record.
function getDetail(rec, sStatus, sReason)
	if not rec then
		return "";
	end
	local a = {};
	table.insert(a, string.format("%s (level %d)", rec.name, rec.level));
	if sStatus == "check" then
		table.insert(a, "CHECK: " .. (sReason or ""));
	elseif sStatus == "no" then
		table.insert(a, "NOT ALLOWED: " .. (sReason or ""));
	end
	table.insert(a, "Traits: " .. (rec.traits ~= "" and rec.traits or "-"));
	table.insert(a, "Usage: " .. (rec.usage ~= "" and rec.usage or "-") .. "   Type: " .. rec.type
		.. (rec.subtype ~= "" and (" / " .. rec.subtype) or ""));
	if rec.craft ~= "" then
		table.insert(a, "Craft requirements: " .. rec.craft);
	end
	table.insert(a, "Source: " .. rec.module .. (rec.also and (" (also in " .. rec.also .. ")") or ""));
	table.insert(a, "");
	table.insert(a, rec.desc);
	return table.concat(a, "\n");
end

local function charAbove(node)
	while node do
		local sPath = DB.getPath(node);
		if string.match(sPath, "^charsheet%.[^%.]+$") then
			return node;
		end
		node = DB.getParent(node);
	end
	return nil;
end

-- Path of the character's on/off field, for sheet controls that follow on|off live.
function enabledPath(nodeAny)
	local nodeChar = charAbove(nodeAny);
	return nodeChar and (DB.getPath(nodeChar) .. ".sc_enabled") or nil;
end

-- Opens (or refocuses) the window for a character; sSearch prefills the search box.
function openWindow(nodeAny, sSearch)
	local nodeChar = nodeAny and charAbove(nodeAny);
	local w = Interface.openWindow("scrounger", "");
	if w and w.setCharacter then
		w.setCharacter(nodeChar and DB.getPath(nodeChar) or "", sSearch);
	end
	return w;
end

-- bAll: also characters that switched Scrounger off (for /sc on).
local function getCharacter(bAll)
	if not Session.IsHost then
		local sId = User.getCurrentIdentity();
		if (sId or "") ~= "" then
			return DB.findNode("charsheet." .. sId);
		end
		return nil;
	end
	-- Host: the one character with the feat; with several, the active combatant if it has it.
	local aFound = {};
	for _, v in pairs(DB.getChildList("charsheet")) do
		if hasMagicalScrounger(v) and (bAll or not isDisabled(v)) then
			table.insert(aFound, v);
		end
	end
	if #aFound == 1 then
		return aFound[1];
	end
	local nodeCT = CombatManager.getActiveCT();
	if nodeCT then
		local rActor = ActorManager.resolveActor(nodeCT);
		local nodeActive = rActor and ActorManager.isPC(rActor) and ActorManager.getCreatureNode(rActor) or nil;
		-- A combat tracker entry can outlive its character (deleted and imported again): skip it then.
		if nodeActive and DB.findNode(DB.getPath(nodeActive)) and hasMagicalScrounger(nodeActive) then
			return nodeActive;
		end
	end
	return nil;
end

local HELP = {
	"Scrounger (Magical Scrounger feat): the temporary magic items you can cobble together, with full-text search. Off by default. Commands:",
	"/" .. SLASH .. " [search words]  open the Cobble Together window (also the sack button on the Inventory tab). "
		.. "Search: all words must appear in name, traits, usage, craft requirements or description; "
		.. "\"two words\" as a phrase; -word excludes.",
	"/" .. SLASH .. " on | off  switch Scrounger on or off for your character (off by default; the button shows with the Magical Scrounger feat once it is on; other characters are never changed)",
	"/" .. SLASH .. " rescan  re-read the modules",
};

function onSlashCommand(_, sParams)
	sParams = trim(sParams);
	local sCmd = string.lower(sParams);
	if sCmd == "help" then
		for _, s in ipairs(HELP) do
			say(s);
		end
		return;
	end
	if sCmd == "rescan" then
		say(#scanItems(true) .. " item records read.");
		return;
	end
	if sCmd == "on" or sCmd == "off" then
		say(setEnabled(getCharacter(true), sCmd == "on"));
		return;
	end
	local nodeChar = getCharacter(true);
	if nodeChar and isDisabled(nodeChar) then
		if not hasMagicalScrounger(nodeChar) then
			say("Scrounger needs the Magical Scrounger feat, which " .. DB.getValue(nodeChar, "name", "?") .. " doesn't have.");
			return;
		end
		-- Opening the window on one's own character with the feat switches it on (like /hc, /ae),
		-- unless it was switched off explicitly (sc_enabled = 0).
		if DB.getValue(nodeChar, "sc_enabled", -1) == -1 and hasMagicalScrounger(nodeChar) and canEdit(nodeChar) then
			say(setEnabled(nodeChar, true));
		else
			say("Scrounger is off for " .. DB.getValue(nodeChar, "name", "?") .. "; /" .. SLASH .. " on switches it on.");
			return;
		end
	end
	openWindow(nodeChar, sParams);
end

-- Modules opened or closed: read the items again next time.
local function clearCache()
	_tCache = nil;
end

function onInit()
	if Module and Module.addEventHandler then
		Module.addEventHandler("onModuleLoad", clearCache);
		Module.addEventHandler("onModuleUnload", clearCache);
	end
	Comm.registerSlashHandler(SLASH, onSlashCommand, "[search words | off | on | rescan | help]");
end
