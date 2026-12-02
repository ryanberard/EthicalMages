## 1.2.0

- **Selling Water and Selling Portals tabs.** Mages who advertise water or portals in Trade, General, Services or Yell show on these tabs until 5 minutes after their last advert, so you only see mages who are selling now.
- Only level 55 water (Conjured Crystal Water) is listed. An advert that names only lower water ("45 water", "lvl 35 water", "rank 6 water") isn't added to Selling Water; its portals still show on Selling Portals. An advert with no level named is listed.
- Ethical mages come first, gold stars at the top. Mages who aren't on either list show below a thin gold line, and only when the game confirms they're a mage. Mages on Avoid are never shown.
- Each row shows the price in the advert, the price saved on the list, and the advert itself. A price over the guild's limit is red.
- **Whisper** on every row. **Add** on unlisted mages opens the form with the advert's price filled in.
- **Right-click a mage** on either Selling tab to save them to Ethical or Avoid without leaving the tab. Their advertised water and portal prices are filled in (with the amount of water), their note and gold star are kept, and a price they didn't advertise keeps the saved one. **Edit before saving** opens the form with the same prices. If you pick Ethical but the price is over the guild's limit, the menu says so: the price puts them on Avoid.
- Click a name to target the mage if they're nearby. Hover a row for the full advert, the channel and the zone.
- `/em water` and `/em portals` open the tabs.
- **Free on top, with a shine.** Mages giving water or portals away for free are listed first on that tab (Ethical ones, then mages not on a list), and their name gets a pulsing gold glow with a glint that sweeps across it.
- **Cheapest first.** Below them, each section is sorted by price: lowest to highest (water compared per water, so "30s a stack" and "1g for 6 stacks" line up), then "tips", then adverts with no price.
- **Portal destinations.** The Selling Portals tab shows where a mage's portals go when the advert says so, for example "To Undercity, Thunder Bluff." Short names work (Org, OG, UC, TB, SW, Darn), and "all cities" shows as All cities. A city after "from" or "in" is where the mage is, so it isn't listed.
- **Refresh** (top right of both tabs) clears adverts older than 5 minutes and mages who have since been put on Avoid.
- Enchanters and other crafters aren't counted as water sellers. Messages about enchanting, mats, elixirs, potions, flasks, recipes, formulas or patterns are skipped, and items like Essence of Water or Elixir of Water Breathing aren't read as conjured water. "Tips" alone no longer makes a message an advert.

### New tab order and a Settings tab

- The tabs are now **Selling Water, Selling Portals, Ethical, Avoid, Seen Nearby, Changes, Settings**, and the window opens on Selling Water. The window is a little wider so all seven fit.
- **Settings** holds every option:
  - Tooltip tags, the Avoid group warning, the trade window tag and the price prompt after a water trade.
  - Whether mages who aren't on a list show on the Selling tabs, the shine on free water and portals, and which channels adverts are read from (Trade, General, Services, Yell).
  - Sync Now, with the time of the last sync.
  - The daily backups, each with a Restore button (click Confirm to restore), and Back Up Now.
- `/em settings` opens it.

### New water rule

- **Ethical water is now 1g for 6 stacks (120 waters) or less.** Prices can say how many waters they're for: "1g for 6 stacks", "50s for 20", "1g/120", "75s a stack". A price with no amount of water, like "1g", counts as 6 stacks, so names already on the lists don't move. Portals stay at 50s.
- What you pay after a trade is saved with the amount, so "50s for 20" now goes on Avoid.
- Adverts are read the same way: "30s a stack", "30s per stk", "30s ea" and "2s per water" are each checked against 1g for 6 stacks, and a price over it shows in red with "Over the limit: Avoid." A level ("level 55 water", or just "55 water") is not read as an amount, and a portal's price ("Portals 50s, also selling water") is not applied to the water.
- Mages already on a list keep their list until someone edits them. Guildies on 1.1 still use the old rule until they update.

### Daily backups

- Once a day, the addon keeps a copy of the guild's lists. A day with no changes extends the last copy ("2026-11-28 to 2026-11-30") instead of storing another, so the 7 copies can reach back further than a week.
- `/em backups` lists them. `/em restore N` shows what restoring one would change, and `/em restore N confirm` puts the lists back as they were that day and sends the change to the whole guild.

### Online check removed

- **Check Online is gone.** The hidden whisper check didn't work on Forever, so the button, the automatic check and its setting are removed. **Online** still shows when a mage talked or advertised in chat, was seen nearby, or turned up in /who in the last 15 minutes, and the tooltip says when you last saw them.
- **Where?** and **Whisper** now show on every Ethical mage, since there's no check to hide them by.
- When clicking a name can't target the mage, the message now says they may be on a different layer.

### Fixes and changes

- **Choosing Avoid always sticks.** Before, a fair price moved a mage to Ethical even when you chose Avoid (from the form, the right-click menu or `/em avoid`), so a rude or scamming mage couldn't be avoided. A price over the limit still puts a mage on Avoid. After a trade with a mage on Avoid, the price prompt keeps them there.

- **Names must match in full.** A player who only shared a first name with a listed mage could get that mage's tag in the trade window, on Seen Nearby, and in Where? results. Now only the full name counts.
- **Clicking a name no longer puts your last target back.** When the mage isn't in range, you now have no target. Targeting also uses the full name only, so it can't pick a stranger with the same first name.
- **"Free" in a price no longer overrides an amount.** A price like "2g, not free anymore" was read as free and put the mage on Ethical. It now reads as 2g.
- **Removed names are forgotten after 60 days**, and they no longer count toward the 3000-name limit.
- **A sync with many changes shows as one line on the Changes tab** ("sent 240 changes in a sync"), so a first sync no longer pushes out the real history. A sync with 3 changes or fewer still shows each one with Undo.
- **Fewer false adverts.** "need", "open" and "available" no longer count as selling words, and in General an advert needs a price or "WTS", "selling" or "pst".
