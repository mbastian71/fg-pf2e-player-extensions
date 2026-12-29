-- Plain-Lua check of extensions/scrounger/scripts/scrounger.lua with a stub DB.
-- The item records below are made up (same fields as the modules, invented names and text).
-- Usage: lua tests/scrounger.lua extensions/scrounger/scripts/scrounger.lua
local nFail = 0;
local function check(b, s) if b then print("ok   " .. s) else nFail = nFail + 1; print("FAIL " .. s) end end

-- Stub DB: records are plain tables { _path, _module, field = value }.
local tGlobal = {};
local tChars = {};
local function addItem(sRoot, sModule, t)
	tGlobal[sRoot] = tGlobal[sRoot] or {};
	local n = #tGlobal[sRoot] + 1;
	t._path = sRoot .. ".id-" .. n .. (sModule ~= "" and ("@" .. sModule) or "");
	t._module = sModule;
	table.insert(tGlobal[sRoot], t);
	return t;
end
DB = {
	getChildrenGlobal = function(s) return tGlobal[s] or {} end,
	getModule = function(n) return n._module end,
	getValue = function(n, sField, vDefault)
		if type(n) == "string" then n = tChars[n] end
		if not n then return vDefault end
		local v = n[sField]; if v == nil then return vDefault end return v end,
	getPath = function(n) return n._path end,
	getParent = function(n) return n._parent end,
	findNode = function(s) return tChars[s] end,
	getChildList = function(n, sField)
		if type(n) == "string" then
			local a = {}; for _, v in pairs(tChars) do table.insert(a, v) end return a
		end
		return n[sField] or {} end,
	setValue = function(n, sField, sType, v) n[sField] = v end,
	isOwner = function(n) return n._owner == true end,
};
local aSys = {};
ChatManager = { SystemMessage = function(s) table.insert(aSys, s) end };
Session = { IsHost = true };
User = { getCurrentIdentity = function() return "" end };
CombatManager = { getActiveCT = function() return nil end };
ActorManager = {};
local tOpened = {};
local wFake = { setCharacter = function(sPath, sSearch) tOpened.path, tOpened.search = sPath, sSearch end };
Interface = { openWindow = function(c, p) tOpened.class, tOpened.node = c, p; return wFake end };
local fSlash;
Comm = { registerSlashHandler = function(_, f) fSlash = f end };

setmetatable, getmetatable, rawset, rawget = nil, nil, nil, nil; -- FG scripts lack these (console.log 2026-12-21)
dofile(arg[1]);
onInit();

-- Invented items
local D = "<p>A plain thing that hums.</p>";
addItem("reference.magicitems", "Book A", { name = "Humming Lantern", level = 4, traits = "Light, Magical", type = "Held Items", subtype = "Held Item", methodofuse = "held in 1 hand", description = "<p>This lantern sheds <b>blue</b> light &amp; warms frozen hands.</p>", craftrequirements = "Supply one candle." });
addItem("reference.magicitems", "Book A", { name = "Boots of Small Steps", level = 7, traits = "Invested, Magical", type = "Worn Items", subtype = "Shoes", methodofuse = "worn shoes", description = D });
addItem("reference.magicitems", "Book A", { name = "Too Strong Ring", level = 9, traits = "Invested, Magical", type = "Worn Items", methodofuse = "worn", description = D });
addItem("reference.magicitems", "Book A", { name = "Rare Mirror", level = 3, traits = "Rare, Magical", type = "Held Items", methodofuse = "held in 1 hand", description = D });
addItem("reference.magicitems", "Book A", { name = "Uncommon Mirror", level = 3, traits = "Uncommon, Magical", type = "Held Items", methodofuse = "held in 1 hand", description = D });
addItem("reference.magicitems", "Book A", { name = "Fizzy Draught", level = 2, traits = "Consumable, Magical, Potion", type = "Consumables", methodofuse = "held in 1 hand", description = D });
addItem("reference.magicitems", "Book A", { name = "Glowing", level = 5, traits = "Magical", type = "Runes", subtype = "Weapon Rune", methodofuse = "etched onto a weapon", description = D });
addItem("reference.magicitems", "Book A", { name = "Snake Knife", level = 5, traits = "Magical", type = "Weapons", subtype = "Specific Magic Weapon", methodofuse = "held in 1 hand", description = "<p>The blade of this +1 striking dagger is green.</p>" });
addItem("reference.magicitems", "Book A", { name = "Calm Club", level = 3, traits = "Magical", type = "Weapons", subtype = "Specific Magic Weapon", methodofuse = "held in 1 hand", description = "<p>While you wield it you gain a +1 status bonus to Will saves.</p>" });
addItem("reference.magicitems", "Book A", { name = "+1 Hand Wrappings", level = 2, traits = "Magical", type = "Weapon", subtype = "Magical Unarmed Attack", itemtype = "weapon", methodofuse = "worn gloves", description = D });
addItem("reference.magicitems", "Book A", { name = "Brave Buckler", level = 4, traits = "", type = "Shield", subtype = "Magical Shield", methodofuse = "", description = "<p>A buckler that grants a +1 circumstance bonus to Intimidation.</p>" });
addItem("reference.magicitems", "Book A", { name = "Star Sticker", level = 3, traits = "Magical, Spellheart", type = "Spellhearts", methodofuse = "affixed to armor or a weapon", description = D });
addItem("reference.magicitems", "Book A", { name = "Ink of Wings", level = 4, traits = "Invested, Magical, Tattoo", type = "Magical Tattoos", methodofuse = "tattooed on the body", description = D });
addItem("reference.magicitems", "Book A", { name = "Quiet Tome", level = 6, traits = "Magical, Grimoire", type = "Gear", subtype = "Grimoire", methodofuse = "", description = "<p>Pages that whisper of <i>silence</i>.</p>" });
addItem("reference.magicitems", "Book A", { name = "Hexed Hat", level = 2, traits = "Cursed, Magical", type = "Cursed Items", methodofuse = "worn headwear", description = D });
addItem("reference.magicitems", "Book A", { name = "Occult Collar", level = 5, traits = "Invested, Occult", type = "Worn Items", methodofuse = "worn collar", description = D });
addItem("reference.equipment", "Book B", { name = "Plain Rope", level = 0, traits = "", type = "Gear", methodofuse = "held in 2 hands", description = D });
addItem("reference.magicitems", "Book B", { name = "Humming Lantern", level = 4, traits = "Light, Magical", type = "Held Items", methodofuse = "held in 1 hand", description = D });
addItem("reference.magicitems", "Book A", { name = "Spell Baton - 1st-rank spell", level = 3, traits = "Magical, Wand", type = "Magic Wands", methodofuse = "held in 1 hand", description = D, craftrequirements = "Supply a casting of the spell." });
addItem("reference.magicitems", "Book A", { name = "Walking Pot", level = 1, traits = "Magical", type = "Magic Items", methodofuse = "", description = D });
addItem("reference.magicitems", "Book A", { name = "Silent Soles", level = 3, traits = "Magical", type = "Gear", methodofuse = "etched onto footwear", description = D });
-- campaign copy of a module item wins
addItem("item", "", { name = "Boots of Small Steps", level = 7, traits = "Invested, Magical", type = "Worn Items", subtype = "Shoes", methodofuse = "worn shoes", description = "<p>GM fixed copy.</p>" });

-- plainText
check(plainText("<p>a &amp; <b>b</b></p>\n<p>c</p>") == "a & b c", "plainText strips tags and entities");

-- classify
local function rec(sName)
	for _, r in ipairs(scanItems()) do if r.name == sName then return r end end
end
local function cls(sName) local s, r = classify(rec(sName), 8); return s, r end
check(#scanItems() == 20, "scanItems: one record per name (" .. #scanItems() .. ")");
check(cls("Humming Lantern") == "ok", "held magical item ok");
check(cls("Boots of Small Steps") == "ok", "worn item ok");
local s, r = cls("Too Strong Ring"); check(s == "no" and string.find(r, "level"), "level 9 > 8 excluded");
s, r = cls("Rare Mirror"); check(s == "no" and r == "rare", "rare excluded");
s, r = cls("Uncommon Mirror"); check(s == "no" and r == "uncommon", "uncommon excluded");
s, r = cls("Fizzy Draught"); check(s == "no" and r == "consumable", "consumable excluded");
s, r = cls("Glowing"); check(s == "no" and r == "rune", "rune excluded");
s, r = cls("Snake Knife"); check(s == "no" and r == "has runes", "+1 striking weapon excluded");
check(cls("Calm Club") == "ok", "+1 status bonus is not a rune");
s, r = cls("+1 Hand Wrappings"); check(s == "no" and r == "has runes", "+1 in the name excluded");
check(classify({ name = "+1 Handwraps of Sparks", type = "Worn Items", subtype = "", itemtype = "", traits = "Invested, Magical", level = 2, usage = "worn gloves", desc = "" }, 8) == "no", "handwraps with runes excluded, although their type is a worn item");
check(cls("Brave Buckler") == "ok", "shield: magic by type, usage missing is ok for armaments");
s, r = cls("Star Sticker"); check(s == "check" and string.find(r, "affixed"), "affixed item: check");
s, r = cls("Ink of Wings"); check(s == "no" and string.find(r, "tattoo"), "tattoo excluded");
check(cls("Quiet Tome") == "ok", "grimoire without usage: held, ok");
s, r = cls("Walking Pot"); check(s == "check" and r == "usage not given", "other item without usage: check");
s, r = cls("Silent Soles"); check(s == "no" and string.find(r, "^rune"), "etched item: rune");
s, r = cls("Hexed Hat"); check(s == "check" and r == "cursed", "cursed: check");
check(cls("Occult Collar") == "ok", "tradition trait counts as magical");
s, r = cls("Plain Rope"); check(s == "no" and r == "not magical", "mundane item: not magical");
check(rec("Boots of Small Steps").module == "campaign" and string.find(rec("Boots of Small Steps").desc, "GM fixed"), "campaign copy wins");
check(rec("Humming Lantern").also == "Book B", "duplicate noted: " .. tostring(rec("Humming Lantern").also));
check(rec("Humming Lantern").craft == "Supply one candle.", "craft requirement read");

-- getCandidates
local function names(a) local t = {}; for _, x in ipairs(a) do table.insert(t, x.rec.name) end return table.concat(t, "|") end
local a = getCandidates(8, false, false);
check(names(a) == "Boots of Small Steps|Quiet Tome|Occult Collar|Brave Buckler|Humming Lantern|Calm Club|Spell Baton - 1st-rank spell", "ok items, level high to low then name: " .. names(a));
a = getCandidates(8, true, false);
check(#a == 10, "with check items: 10 (" .. #a .. ")");
a = getCandidates(8, true, true);
local bRope, bRing, bRare = false, false, false;
for _, x in ipairs(a) do
	if x.rec.name == "Plain Rope" then bRope = true end
	if x.rec.name == "Too Strong Ring" then bRing = true end
	if x.rec.name == "Rare Mirror" then bRare = true end
end
check(bRare and not bRope and not bRing, "excluded list: rare shown, mundane and too high not listed");
a = getCandidates(3, false, false);
check(names(a) == "Calm Club|Spell Baton - 1st-rank spell", "max level 3: " .. names(a));

-- search
local q = parseQuery('blue "frozen hands" -boots');
check(#q.pos == 2 and q.pos[1] == "frozen hands" and q.pos[2] == "blue" and q.neg[1] == "boots", "parseQuery: words, phrase, minus");
local b, sSnip = matchRecord(rec("Humming Lantern"), q);
check(b and sSnip and string.find(sSnip, "blue"), "full text match in description, snippet: " .. tostring(sSnip));
b = matchRecord(rec("Boots of Small Steps"), parseQuery("-boots"));
check(not b, "-word excludes");
b, sSnip = matchRecord(rec("Humming Lantern"), parseQuery("lantern"));
check(b and sSnip == nil, "name match: no snippet");
b = matchRecord(rec("Humming Lantern"), parseQuery("LIGHT magical"));
check(b, "traits searched, case ignored");
b, sSnip = matchRecord(rec("Humming Lantern"), parseQuery("candle"));
check(b and string.find(sSnip, "candle"), "craft requirement searched, snippet");
b = matchRecord(rec("Humming Lantern"), parseQuery("worn"));
check(not b, "usage searched (held item doesn't match 'worn')");
b = matchRecord(rec("Boots of Small Steps"), parseQuery("worn shoes"));
check(b, "usage words match");
check(matchRecord(rec("Humming Lantern"), parseQuery("")), "empty search matches all");
check(matchRecord(rec("Humming Lantern"), parseQuery('"unclosed')) == false, "unclosed quote: phrase search");

-- sortAfter
local t1, t2 = { rec = rec("Boots of Small Steps") }, { rec = rec("Humming Lantern") };
check(sortAfter(t2, t1) and not sortAfter(t1, t2), "sortAfter: lower level goes after");

-- character
local nodeChar = { _path = "charsheet.id-00001", name = "Testa", level = 16, featlist = { { name = "Magical Scrounger" } } };
tChars["charsheet.id-00001"] = nodeChar;
check(getMaxLevel(nodeChar) == 8, "max level half of 16");
check(hasMagicalScrounger(nodeChar), "feat found");
check(string.find(getHeader(nodeChar), "up to level 8"), "header: " .. getHeader(nodeChar));
local nodeOther = { _path = "charsheet.id-00002", name = "Other", level = 5, featlist = {} };
check(string.find(getHeader(nodeOther), "isn't in the feat list") and getMaxLevel(nodeOther) == 2, "no feat noted, level 5 -> 2");
local sDet = getDetail(rec("Humming Lantern"), "ok");
check(string.find(sDet, "Craft requirements: Supply one candle") and string.find(sDet, "also in Book B"), "detail text");
check(string.find(getDetail(rec("Hexed Hat"), "check", "cursed"), "CHECK: cursed"), "detail: check reason");

-- unidentified items: hidden on player clients, shown to the GM
addItem("item", "", { name = "Secret Charm", level = 2, traits = "Magical", type = "Worn Items", methodofuse = "worn", isidentified = 0, description = D });
check(rec("Secret Charm") == nil, "cache: not re-read until rescan");
scanItems(true);
check(rec("Secret Charm") ~= nil, "host sees unidentified items");
Session.IsHost = false; scanItems(true);
check(rec("Secret Charm") == nil, "player client: unidentified item skipped");
Session.IsHost = true; scanItems(true);

-- slash command (off by default; /sc on one's own character with the feat switches it on)
check(nodeChar.sc_enabled == nil and nodeOther.sc_enabled == nil and not showButton(nodeChar), "default: off, no node, no button");
fSlash("sc", "frozen");
check(tOpened.class == "scrounger" and tOpened.node == "" and tOpened.path == "charsheet.id-00001" and tOpened.search == "frozen", "/sc opens window for the one character with the feat");
check(nodeChar.sc_enabled == 1 and showButton(nodeChar) and not showButton(nodeOther), "/sc switched it on; button with the feat only");
fSlash("sc", "help");
check(string.find(aSys[#aSys - 2], "phrase") and string.find(aSys[#aSys - 1], "on | off"), "/sc help (with on | off)");
fSlash("sc", "rescan");
check(string.find(aSys[#aSys], "21 item records"), "/sc rescan: " .. aSys[#aSys]);

-- opt-out: /sc off | on
fSlash("sc", "off");
check(nodeChar.sc_enabled == 0 and string.find(aSys[#aSys], "off for Testa") and string.find(aSys[#aSys], "hidden") and not string.find(aSys[#aSys], "reopen"), "/sc off (live, no reopen hint): " .. aSys[#aSys]);
check(not showButton(nodeChar) and isDisabled(nodeChar), "off: no button");
tOpened = {};
fSlash("sc", "frozen");
check(tOpened.class == nil and nodeChar.sc_enabled == 0 and string.find(aSys[#aSys], "/sc on"), "explicitly off: /sc doesn't switch it back on: " .. aSys[#aSys]);
fSlash("sc", "ON");
check(nodeChar.sc_enabled == 1 and showButton(nodeChar) and string.find(aSys[#aSys], "on for Testa"), "/sc on: " .. aSys[#aSys]);
fSlash("sc", "frozen");
check(tOpened.class == "scrounger", "on again: window opens");
check(string.find(setEnabled(nodeOther, true), "needs the Magical Scrounger") and nodeOther.sc_enabled == nil, "on for a character without the feat writes nothing");
check(string.find(setEnabled(nodeOther, false), "off for Other") and nodeOther.sc_enabled == 0, "off for a character never switched on saves the off");
nodeOther.sc_enabled = nil;
-- player client: own character only
Session.IsHost = false;
nodeOther.featlist = { { name = "Magical Scrounger" } };
check(string.find(setEnabled(nodeOther, true), "your own") and nodeOther.sc_enabled == nil, "player: not owner, refused");
nodeOther._owner = true;
User.getCurrentIdentity = function() return "id-00002" end;
tChars["charsheet.id-00002"] = nodeOther;
fSlash("sc", "on");
check(nodeOther.sc_enabled == 1, "player: /sc on for own identity");
fSlash("sc", "off");
tOpened = {};
fSlash("sc", "frozen");
check(tOpened.class == nil and string.find(aSys[#aSys], "/sc on"), "player, off: no window, says how to switch on: " .. aSys[#aSys]);
nodeOther.featlist = {};
User.getCurrentIdentity = function() return "" end;
fSlash("sc", "off");
check(string.find(aSys[#aSys], "no character"), "player without identity: " .. aSys[#aSys]);
Session.IsHost = true;
fSlash("sc", "off");
check(nodeChar.sc_enabled == 0, "host: /sc off finds the character with the feat");

check(enabledPath(nodeChar) == "charsheet.id-00001.sc_enabled" and enabledPath(nil) == nil, "enabledPath for the live button");

-- Runes in the text, feat names, whose character, intro
local tStaff = { name = "Staff of Tests", level = 5, traits = "Magical", type = "Held Items", subtype = "", itemtype = "", usage = "held in 1 hand", desc = "This +1 striking staff hums.", craft = "" };
check(classify(tStaff, 8) == "check", "text with runes: check");
tStaff.desc = "You gain a +1 item bonus to Stealth."; check(classify(tStaff, 8) == "ok", "an ordinary bonus: ok");
check(hasMagicalScrounger({ featlist = { { name = "Magical  Scrounger (Archetype)" } } }), "feat name with a double space and a suffix");
Session.IsHost = false; check(string.find(getIntro(), "GM Core", 1, true) ~= nil, "player: note on GM-only modules");
Session.IsHost = true; check(string.find(getIntro(), "GM Core", 1, true) == nil and string.find(getIntro(), "permanent", 1, true) ~= nil, "GM: only the note on permanent items");

print(nFail == 0 and "ALL OK" or (nFail .. " FAILED"));
os.exit(nFail == 0 and 0 or 1);
