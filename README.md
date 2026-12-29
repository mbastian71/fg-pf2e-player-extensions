# PF2e player extensions for Fantasy Grounds

Four small helpers for the character sheet of the Pathfinder Second Edition ruleset (`PFRPG2`) in Fantasy Grounds Unity.

**All are off by default.** Each player switches them on for their own character by typing a command in chat; the GM can do it
for a character too. Until then the character looks and behaves as before, and nothing is saved on it.

| Extension | On / off | What it does |
|---|---|---|
| **Heightened Cast** | `/hc on` · `/hc off` | Casts or prepares a spell at a higher rank from its one sheet entry and counts the slot. Adds signature spell boxes for spontaneous casters. **Undo cast** gives back a slot spent by mistake |
| **Sorcerer Bloodline** | `/sb on` · `/sb off` | Lists your bloodline's spells, shows them in dark red at the top of each rank and adds them at level up |
| **Scrounger** | `/sc on` · `/sc off` | For the Magical Scrounger feat: lists the magic items you may make, with full-text search |
| **Arcane Evolution** | `/ae on` · `/ae off` | For the sorcerer feat: pick one arcane spell. One from your repertoire becomes a signature spell, one from your Arcane Evolution book joins the repertoire as "Name (AE)" |

`/hc`, `/sb`, `/sc` and `/ae` open the windows; the first time, that also switches the extension on. `/hc help` and so on list
all commands.

## Install (GM)

1. Download the `.ext` files you want from the
   [latest release](https://github.com/mbastian71/fg-pf2e-player-extensions/releases/latest). Don't unpack them.
2. Put them into the `extensions` folder of your Fantasy Grounds data folder (Launcher › Settings › *Data Folder*).
3. Restart Fantasy Grounds and tick them when you load the campaign. Players get them from the GM automatically.

## Good to know

- **Early version (0.1).** They are in use in one group; not every function has been tried in a live game yet.
- **Heightened Cast** isn't for innate spells or for archetypes without signature spells (Halcyon Speaker, Oatia Skysage). Other
  spellcasting archetypes get 1 to 3 signature spells in total.
- **Arcane Evolution: which spells count?** Your repertoire, and the book in its window: drop the spells you learned there. As a house rule,
  `/ae others on` also counts the spells of your other arcane classes, such as a wizard dedication or Halcyon Speaker. It is off by default.
  Casting the signature spell at higher ranks needs Heightened Cast too.
- **Sorcerer Bloodline with the Sorcerer Dedication:** the archetype grants no bloodline gifts, so those are only listed, not added.
- **`off` keeps your data** for the next `on`. Only `/ae off` also takes back the current pick.
- **Before you remove Heightened Cast,** everyone who used it switches it on (`/hc on`) and does an overnight rest (prepared casters: "reset prepared") with it
  still loaded. That removes its heightened copies and slot counters.
- **Before you remove Arcane Evolution,** take back the pick with `/ae off`, so no "(AE)" copy stays on the sheet.
- **Errors** are in `console.log` in the data folder.

## For developers

`extensions/<name>/` holds the source, `tests/<name>.lua` its offline tests. `tests/run.sh` runs them all (needs Lua).

`./build.sh` makes the `.ext` files in `dist/` (macOS, Linux or WSL; needs Python 3 and `zip`). `./build.sh --install` also
copies them to Fantasy Grounds; outside Linux, set `FGDATA` to your data folder first.

## License

MIT, see `LICENSE`. Unofficial fan project, not affiliated with or endorsed by Paizo or SmiteWorks. It contains no ruleset code
and no rules text from their products.
