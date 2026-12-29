# PF2e player extensions for Fantasy Grounds

Four small helpers for the character sheet of the Pathfinder Second Edition ruleset (`PFRPG2`) in Fantasy Grounds Unity.

| Extension | Type this to switch it on | What it does |
|---|---|---|
| **Heightened Cast** | `/hc on` | Casts or prepares a spell at a higher rank from its one sheet entry and counts the slot. Adds signature spell boxes for spontaneous casters. **Undo cast** gives back a slot |
| **Sorcerer Bloodline** | `/sb on` | Lists your bloodline's spells, shows them in dark red at the top of each rank and adds them at level up |
| **Scrounger** | `/sc on` | For the Magical Scrounger feat: lists the magic items you may make, with full-text search. Needs the feat on the sheet |
| **Arcane Evolution** | `/ae on` | For the sorcerer feat: pick one arcane spell. One from your repertoire becomes a signature spell, one from your Arcane Evolution book joins the repertoire as "Name (AE)" |

## Install (GM)

1. Download the `.ext` files you want from the
   [latest release](https://github.com/mbastian71/fg-pf2e-player-extensions/releases/latest). Don't unpack them.
2. Put them into the `extensions` folder of your Fantasy Grounds data folder (Launcher › Settings › *Data Folder*).
3. Restart Fantasy Grounds and tick them when you load the campaign. Players get them from the GM automatically.

## Switch on (each player)

**Everything is off until you switch it on**, and until then nothing on the character changes. Type the command from the table in chat; the GM can do it for a
character too.

- `/hc`, `/sb`, `/sc` and `/ae` open the windows; the first time, that also switches the extension on. `/hc help` and so on list all commands.
- `/hc off` and so on switch it off again. Your data is kept for the next `on`.

## Before you remove one

- **Heightened Cast:** everyone who used it types `/hc cleanup` first. That removes its heightened copies and slot counters.
- **Arcane Evolution:** type `/ae off` first, so no "(AE)" copy stays on the sheet.
- The other two need nothing: the items and spells you added stay as normal entries.

## More

[Details](docs/DETAILS.md): signature spell limits, which spells count for Arcane Evolution, developer notes. **Early version:** in use in one group; not every
function has been tried in a live game yet. Errors are in `console.log` in the data folder.

## License

MIT, see `LICENSE`. Unofficial fan project, not affiliated with or endorsed by Paizo or SmiteWorks. It contains no ruleset code
and no rules text from their products.
