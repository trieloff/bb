const load = `Most of the water goes to the beds by the wall. The pumps ran all morning, and eased off by noon.

| What (30-minute average) | Water (100% is one pump) |
| --- | --- |
| Beds by the wall | about 170% |
| A hose named "fern 71", probably for @thread:thr_demo00000002 and its pots | about 130% |
| Greenhouse | about 60% |
| The neighbour's hedge and lawn | about 27% |
| Pond | about 12% |
| Kettle | about 4% |

That's less than all of it, as short showers aren't counted.`;

const numbers = `How the pages did in the last week:

| Page | Visits | Change | Median | Share |
| --- | --- | --- | --- | --- |
| Home | 128,400 | +12 | 0.8 s | 61% |
| Search | 41,870 | −86 | 1.2 s | 20% |
| Basket | 9,312 | +4 | 940 ms | 4.4% |
| Help | 712 | — | 2 s | 0.3% |`;

const sentences = `What I found in the three places that keep coupons:

| Place | What happens there | Next |
| --- | --- | --- |
| \`cart/coupons.ts\` | **The newer coupon wins** if both carts have one of a kind. The rule only looks at the day it was made, so two from the same morning are a matter of luck. | Compare the time as well, and keep a test for it |
| \`packages/checkout/src/server/restoreGuestCartAfterSignIn.ts\` | It reads the cart before the person is known. When the answer is late, an empty cart is written over the full one. | Wait for the answer, see [the guide](https://example.com/guides/carts) |
| \`mail/receipt.html\` | Nothing wrong ✅ | — |`;

const six = `The six ways to send it, side by side:

| Way | Days | Price | Largest parcel | Tracking | Best for |
| --- | ---: | ---: | --- | --- | --- |
| Letter post | 2–4 | €1.80 | 35 × 25 × 5 cm | no | Spare keys and small parts that nobody would miss |
| Small parcel | 2–3 | €5.49 | 60 × 30 × 15 cm | yes | Most of what the shop sells |
| Large parcel | 2–3 | €10.49 | 120 × 60 × 60 cm | yes | Lamps, in two layers of paper |
| Courier | 1 | €24.00 | by agreement | yes, live | What has to be there tomorrow before nine |
| Freight | 5–9 | €89.00 | a pallet | by phone | Tables and more than ten chairs |
| Pick-up | 0 | €0.00 | whatever fits | no | People around the corner |`;

const long = `All stops of the new line:

| Stop | Opened | Riders a day | Lift |
| --- | --- | --- | --- |
${Array.from({ length: 24 }, (_, index) => `| Stop ${index + 1} at the old mill | ${1 + (index % 28)} May | ${(9000 - index * 317).toLocaleString("en")} | ${index % 3 ? "yes" : "no"} |`).join("\n")}`;

export const tableAnswers = {
  "table-load": load,
  "table-numbers": numbers,
  "table-sentences": sentences,
  "table-six": six,
  "table-long": long,
};
