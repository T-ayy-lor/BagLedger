# Bag Ledger

An addon for **World of Warcraft: Forever** that shows your bags, and your bank, as a spreadsheet: one line an item, with what a vendor pays for it and what the auction house lists it for, each and for the lot.

## Usage

Click the minimap button or type `/ledger` to open it. Your bag keys open it too, unless another bag addon is running (then that one keeps the keys).

Every stack is one line, in WoW Forever's own interface art. Stacks of the same item are always together, and the first of them has a small arrow: click it to fold them into one line with the whole count, and again to open them out (kept per item).

- **Pin** (the star): pinned items stay at the top of the list, on every character.
- **Count**, **icon** and **Name** (in the item's quality color).
- **Type**: Gear, Ammo, Food & drink, Potion, Reagent, Profession, Quest, Junk and so on. A crafting material is a Reagent; its tooltip lists the professions that use it.
- **Vendor each** and **Vendor total**: what a vendor pays for one, and for the line's whole count.
- **Auction each** and **Auction total**: the same at the auction house, from your own Auctionator scans (only with Auctionator installed).

A line of just one shows only its total.

Anything that has come into your bags since you last had the window open is listed first, under **New**, above your pinned items. Closing the window counts it as seen. More of something you already carry isn't new, and neither is gear you take off.

An item that starts a quest you haven't accepted has a **!** over its icon.

An item on cooldown has the game's cooldown sweep over its icon and the time left in short letters ("38", "2m", "1h"), on every stack of it.

Of the two ways to sell, the one that pays more for the lot is bright (the auction house after its cut, against the vendor).

The **All** tab lists what you got most recently first; every other tab lists items by kind. Click a column heading to sort by it instead, again to turn it round, and a third time to go back to the tab's own order (each tab keeps its own). While the window stays open, lines keep their places as you sell or use things; the order is worked out again when you reopen it, switch tab, sort, search or pin. Tabs narrow the list: **All**, **Gear**, **Consumables**, **Crafting**, **Quest**, **Quiver** (arrows and bullets; only when you carry some, or a quiver; called **Ammo Pouch** when that's your ammo bag), **Junk** (greys, and old drops the game files as quest items that are only worth selling to a vendor). The search box finds what a line says: an item's name, or the words in its Type column. **Sort bags**, beside it, tidies your bags: stacks of the same item go together, arrows and bullets go into your quiver or ammo pouch, crafting reagents into the reagent bag (and profession goods into a profession bag), and the rest is laid out in the list's order of kinds from the first slot, empty slots last. It runs out of combat only, with nothing in your hand. On the Quiver tab, **Empty quiver** (or **Empty pouch**) beside it moves all your ammo out into your other bags, so you can swap the quiver. Your gold is at the top right, down to the copper.

Under the last item there is a dim empty line for every free bag slot, so you can see the room you have. Drop an item you're holding on one to put it in that slot (arrows and bullets go to your quiver first).

Under the list, on one row:

- **Free slots**: how many bag slots are left, with your quiver and other special bags counted apart. Drop an item on this row to put it in the first free slot.
- **Delete cheapest junk** (at the right end of that row): destroys the grey stack a vendor pays least for, in one click, to make room. It says which stack is next before you click. It never touches a pinned item.

To destroy anything else, drag it out of the window: the game asks first, as it does with its own bags.

A line works like the bag slot it stands for: right-click to use or equip, sell at a vendor, put in the bank, drag it, shift-click to split. Hover it for the item's tooltip.

Drag the window's corner to make it taller. It opens and closes only when you ask it to, and comes back where you left it.

## The bank

Open your bank and it comes up as the same sheet, in place of the game's bank window: the same columns, tabs, search, sorting, pins, stack lines and cooldowns, for what's in the bank. It closes when the bank does (walk away, press Escape, or click its X). Unless another bag addon is running: then that one keeps the bank.

- Right-click a line to take it out to your bags; with the bank open, right-click a line in your bags to put it in the bank. Drag works both ways too.
- Under the last item there is a dim empty line for every free bank slot; drop an item on one, or on the **Free slots** row.
- **Bag slots**: the bank's bag slots, under the list. A slot shows the bag in it and how many of that bag's slots are free; click or drag to take the bag out, or to put one in. Point at a bag and the lines of what's inside it light up. Slots you haven't bought are locked.
- **Buy bag slot**: the next slot's price is beside the button. It is the game's own purchase button, so the game asks before it buys.

It keeps its own place, height, tab and sorting, apart from the bags'. Nothing about your bank is saved: away from a bank there is nothing to show.

## What it leaves out

No bag-slot bar for the bags you carry, no keyring, no new-item glow, no account-wide bank and no look at your bank from afar. It is a list of what you have and what it's worth.

## Requirements

- **Auctionator** (optional): auction prices from your own scans. Without it, the list shows vendor prices only.

## Install

Copy the `BagLedger` folder into your WoW `Interface/AddOns` folder, then restart the game.

## Feedback

Anything that's wrong or missing: open an issue on GitHub.

## License

MIT (see `LICENSE`). Which professions use an item comes from LibProfessionDB by Pimptasty, MIT (see
`THIRD-PARTY-NOTICES.txt`).
