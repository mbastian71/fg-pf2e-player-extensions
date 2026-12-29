# Player extensions: details

Installing and switching on: see the [README](../README.md).

## Heightened Cast

- **Signature spells:** one per rank, as in the rules; the box refuses more. If a feat allows more: `/hc siglimit all 2`, or `/hc siglimit 3 2` for rank 3
  only. An animist's apparition spells have no limit. A bard's, oracle's or sorcerer's 10th-rank slot can't be used for heightening.
- It isn't for innate spells, a cleric's Divine Font or for archetypes without signature spells (Halcyon Speaker, Oatia Skysage). Other spellcasting
  archetypes get 1 to 3 signature spells in total.

## Sorcerer Bloodline

- **When are spells added?** At level up, and all missing ones at once when you open the window or type `/sb sync`. A spell you delete later isn't added again.
- **With the Sorcerer Dedication:** the archetype grants no bloodline gifts, so those are only listed, not added.

## Scrounger

- It only lists items; it doesn't make them temporary. An item you drag to the inventory stays until you delete it. Orange items need a look at the text.
- Players may not see items from GM-only modules such as GM Core: ask the GM to run `/sc`.

## Arcane Evolution

- **Which spells count?** Your repertoire, and the book in its window: drop the spells you learned there. As a house rule, `/ae others on` also counts the
  spells of your other arcane classes, such as a wizard dedication or Halcyon Speaker. It is off by default.
- Casting the signature spell at higher ranks needs Heightened Cast too.
- **How long?** The pick stays over a rest until you choose another. If you change it during the day, slots already cast with the added spell show as free
  again; chat tells you how many.

## For developers

`extensions/<name>/` holds the source, `tests/<name>.lua` its offline tests. `tests/run.sh` runs them all and checks the syntax of every script
(needs Python 3 and Lua, preferably 5.1 like Fantasy Grounds).

`./build.sh` makes the `.ext` files in `dist/` (macOS, Linux or WSL; needs Python 3 and `zip`). `./build.sh --install` also
copies them to Fantasy Grounds; outside Linux, set `FGDATA` to your data folder first.
