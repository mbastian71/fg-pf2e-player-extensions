# PF2e player extensions for Fantasy Grounds

Four small helpers for the character sheet of the Pathfinder Second Edition ruleset (`PFRPG2`) in Fantasy Grounds Unity.

**All are off by default.** Each player switches them on for their own character by typing a command in chat; the GM can do it
for a character too. Until then the character looks and behaves as before, and nothing is saved on it.

| Extension | On / off | What it does |
|---|---|---|
| **Heightened Cast** | `/hc on` · `/hc off` | Casts or prepares a spell at a higher rank from its one sheet entry and counts the slot. Adds signature spell boxes for spontaneous casters. **Undo cast** gives back a slot spent by mistake |
| **Sorcerer Bloodline** | `/sb on` · `/sb off` | Lists your bloodline's spells, shows them in dark red at the top of each rank and adds them at level up |
| **Scrounger** | `/sc on` · `/sc off` | For the Magical Scrounger feat: lists the magic items you may make, with full-text search. Needs the feat on the sheet |
| **Arcane Evolution** | `/ae on` · `/ae off` | For the sorcerer feat: pick one arcane spell. One from your repertoire becomes a signature spell, one from your Arcane Evolution book joins the repertoire as "Name (AE)" |

`/hc`, `/sb`, `/sc` and `/ae` open the windows; the first time, that also switches the extension on. `/hc help` and so on list
all commands.

## Install (GM)

1. Download the `.ext` files you want from the
   [latest release](https://github.com/mbastian71/fg-pf2e-player-extensions/releases/latest). Don't unpack them.
2. Put them into the `extensions` folder of your Fantasy Grounds data folder (Launcher › Settings › *Data Folder*).
3. Restart Fantasy Grounds and tick them when you load the campaign. Players get them from the GM automatically.

## Good to know

- **Early version.** They are in use in one group; not every function has been tried in a live game yet.
- **Signature spells:** one per rank, as in the rules; the box refuses more. If a feat allows more: `/hc siglimit all 2`, or `/hc siglimit 3 2`
  for rank 3 only. An animist's apparition spells have no limit. A bard's, oracle's or sorcerer's 10th-rank slot can't be used for heightening.
- **Heightened Cast** isn't for innate spells, a cleric's Divine Font or for archetypes without signature spells (Halcyon Speaker, Oatia Skysage). Other
  spellcasting archetypes get 1 to 3 signature spells in total.
- **Arcane Evolution: which spells count?** Your repertoire, and the book in its window: drop the spells you learned there. As a house rule,
  `/ae others on` also counts the spells of your other arcane classes, such as a wizard dedication or Halcyon Speaker. It is off by default.
  Casting the signature spell at higher ranks needs Heightened Cast too.
- **Arcane Evolution: how long?** The pick stays over a rest until you choose another. If you change it during the day, slots already cast
  with the added spell show as free again; chat tells you how many.
- **Sorcerer Bloodline: when are spells added?** At level up, and all missing ones at once when you open the window or type `/sb sync`. A spell
  you delete later isn't added again.
- **Scrounger** only lists items; it doesn't make them temporary. An item you drag to the inventory stays until you delete it. Orange items need a
  look at the text. Players may not see items from GM-only modules such as GM Core: ask the GM to run `/sc`.
- **Sorcerer Bloodline with the Sorcerer Dedication:** the archetype grants no bloodline gifts, so those are only listed, not added.
- **`off` keeps your data** for the next `on`. Only `/ae off` also takes back the current pick.
- **Before you remove Heightened Cast,** everyone who used it types `/hc cleanup` with it still loaded. That removes its heightened copies
  and slot counters and switches it off.
- **Before you remove Arcane Evolution,** take back the pick with `/ae off`, so no "(AE)" copy stays on the sheet.
- **Scrounger and Sorcerer Bloodline** need no preparation: the items and spells you added stay as normal entries.
- **Errors** are in `console.log` in the data folder.

## For developers

`extensions/<name>/` holds the source, `tests/<name>.lua` its offline tests. `tests/run.sh` runs them all and checks the syntax of every script
(needs Python 3 and Lua, preferably 5.1 like Fantasy Grounds).

`./build.sh` makes the `.ext` files in `dist/` (macOS, Linux or WSL; needs Python 3 and `zip`). `./build.sh --install` also
copies them to Fantasy Grounds; outside Linux, set `FGDATA` to your data folder first.

## License

MIT, see `LICENSE`. Unofficial fan project, not affiliated with or endorsed by Paizo or SmiteWorks. It contains no ruleset code
and no rules text from their products.
