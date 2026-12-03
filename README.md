# Bag Ledger

An addon for **World of Warcraft: Forever** that shows your bags as a spreadsheet: one line an item, with what a vendor pays for it and what the auction house lists it for, each and for the lot.

## Usage

Click the minimap button or type `/ledger` to open it. Your bag keys open it too, unless another bag addon is running (then that one keeps the keys).

Every item is one line, with stacks of the same item folded together, in WoW Forever's own interface art:

- **Pin** (the star): pinned items stay at the top of the list, on every character.
- **Count**, **icon** and **Name** (in the item's quality color).
- **Type**: Gear, Food & drink, Potion, Reagent, Profession, Quest, Junk and so on. A crafting material names a profession that uses it (one of yours first) and how many more do; its tooltip lists them all.
- **Vendor price**, each and for the lot.
- **Auction price**, each and for the lot, from your own Auctionator scans (only with Auctionator installed).

Of the two ways to sell, the one that pays more for the lot is bright (the auction house after its cut, against the vendor).

Click a column heading to sort by it; click again to turn it round. Tabs narrow the list: **All**, **Gear**, **Consumables**, **Crafting**, **Quest**, **Junk**. The search box looks through names, types and professions. Your gold is at the top right, down to the copper.

Under the list:

- **Total**: what everything listed is worth, to a vendor and at the auction house.
- **Free slots**: how many bag slots are left, as a bar. Drop an item you're holding on this row to put it in the first free slot.
- **Delete cheapest junk**: destroys the grey stack a vendor pays least for, in one click, to make room. It says which stack is next before you click. It never touches a pinned item.
- **The red trash button**: drop any item on it to destroy it. The game asks first, as it does when you drag an item out of your bags.

A line works like the bag slot it stands for: right-click to use or equip, sell at a vendor, put in the bank, drag it, shift-click to split. Hover it for the item's tooltip.

Drag the window's corner to make it taller. It opens and closes only when you ask it to, and comes back where you left it.

## What it leaves out

No bag-slot bar, keyring, bank view, cooldown swirls or new-item glow. It is a list of what you carry and what it's worth.

## Requirements

- **Auctionator** (optional): auction prices from your own scans. Without it, the list shows vendor prices only.

## Install

Copy the `BagLedger` folder into your WoW `Interface/AddOns` folder, then restart the game.

## Feedback

Anything that's wrong or missing: open an issue on GitHub.

## License

MIT (see `LICENSE`). Which professions use an item comes from LibProfessionDB by Pimptasty, MIT (see
`THIRD-PARTY-NOTICES.txt`).
