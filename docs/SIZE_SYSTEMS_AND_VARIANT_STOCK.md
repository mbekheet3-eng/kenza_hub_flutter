# Kenza size systems and merchant stock behavior

## Product size field

- Size is optional for every seller and every category.
- When a selected clothing/shoe category has a known size system, the app offers a localized dropdown as a convenience; the seller may leave it empty.
- For categories without a known size system, the seller may enter free text or choose One size / Free size.
- Existing legacy size values remain visible while editing and are not silently discarded.
- Optional centimeter measurements remain separate from the standardized size choice.

## Pro Seller stock options

- Variant inventory is an optional feature for active Pro Sellers only.
- In the editor, one row is one color with a size range (from size to size) and a quantity per size; leaving the to-size blank means a single size.
- On save, a range expands to one stored stock row per size in the range, each with that quantity, so buyers pick a single size and stock decrements per size. Editing collapses contiguous same-color, same-quantity rows back into one range row, keeping the stored row ids.
- Either color or size may be omitted; both cannot be empty.
- Each combination must be unique within its product, ignoring letter case and surrounding whitespace; overlapping ranges for the same color are rejected.
- One product price applies to all combinations in the current implementation.
- Products without variant inventory keep the ordinary single-quantity behavior.

## Buyer behavior

- Buyers select one available stock row and a quantity within that row's remaining stock.
- Variant rows with zero quantity are retained for inventory history/display but cannot be purchased.
