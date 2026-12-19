# EasyAuction 20261126.1 Release Notes

2026-11-26

## Improvements

- Full-scan capacity increased by 50%. A scan can process up to 750,000 listings, 98,304 item keys, and 300,000 price levels. The current market can cache up to 98,304 item keys. Scans that exceed capacity preserve the last successful result.
- Shopping list restocks with a unit price cap include stock at each price level within that cap. When stock is limited, you can buy the available quantity within the cap.

# EasyAuction 20261123.2 Release Notes

2026-11-23

## Fixes

- Fixed auction prices and listing counts for gear with random affixes in WoW Forever. Gear Assistant tooltips use the hovered row's quote. Other item tooltips show an auction price when a recent quote matches the affix.

# EasyAuction 20261123.1 Release Notes

2026-11-23

## What's new

- In WoW Forever, choose 150, 225, or 300 as the target for leveling from your current profession skill.
- Expand routes 1–3 in **Today's Insights → Profession leveling materials**, or calculate a route for your current character. Recipe rows show item icons, quality colors, craft counts, and costs.

## Fixes

- Automatic routes calculate one profession at a time and show material shortfalls and estimates while collapsed. Partial prices show the known subtotal.
- The solver can retry an incomplete route with recent scan prices. Once it finds a complete route, it limits the time spent optimizing cost.

# EasyAuction 20261122.1 Release Notes

2026-11-22

## What's new

- **Price after fees** is on by default under **General settings → Price display**. Item tooltips use the auction house cut set in Profession Assistant.
- Quick Sell shows estimated net proceeds per unit and in total, alongside the deposit. Choose 2, 8, or 24 hours directly. For longer listings, the panel shows the deposit as a percentage of the listing total and reminds you that unsold auctions lose the deposit.
- The quantity field sits beside the List button, and the Lock button sits beside the bag valuation. The listing distribution and sellable-item panels align at the top and bottom.

# EasyAuction 20261121.2 Release Notes

2026-11-21

## Fixes

- Auction data is saved in separate blocks by market and dataset. Clients with native compression compress these blocks. Login opens only the current market's quotes, and deal history and gear prices load on demand.
- Closing the auction house or switching pages releases reports, list models, and caches the page no longer needs. Price lists load item history when needed.
- Item metadata, depth, and temporary scan data have capacity limits. Stale prices expire based on their last valid observation. A scan that reaches capacity keeps the last committed result available.

# EasyAuction 20261121.1 Release Notes

2026-11-21

## Fixes

- Fixed a `constant table overflow` error when loading large auction databases. Price history, auction deal snapshots, and gear caches now save in chunks and are restored on load. Readable legacy saves convert the next time the game saves them.

# EasyAuction 20261120.1 Release Notes

2026-11-20

## What's new

- General settings and Data management now use the Profession Assistant settings layout. The extra heading and description at the top of General settings have been removed.
- Open **General settings → Window display** to scale the Auction House window from 70% to 180%. The default is 100%. Drag the slider to preview the percentage and release it to apply. Use `−` / `+` to adjust by 5 percentage points, or type a whole percentage.
- Edit the **Quantity** column directly in the Craft queue. Press Enter or leave the field to save, or press Esc to cancel the edit. Saving recalculates costs and required materials.
- In WoW Forever, recipe items such as patterns, plans, and cooking recipes now show a per-craft cost. Recipe items and enchantment or crafting links use the same tooltip styling as auction prices. When some reagents have no quote, `≥` marks the subtotal for reagents with prices.
- **Show crafting cost** is now available in General settings. It controls the cost display for recipe items and ability links and shares its value with the matching option on the Crafting Page.

## Fixes

- Fixed a Lua error when item data finished loading while a summary scan was waiting for the next page.
