# Test results

Environment: PostgreSQL 18.6 (aarch64-apple-darwin), Apple M3, 8 GB RAM, macOS, default settings (`max_connections = 100`, `shared_buffers = 128MB`). Data: a clean `run_all.sql` install (5 000 users, 300 products, 47 839 orders). Date: 9 December 2026.

The tests were run on a separate copy of the database, so T1–T3 test users and listings are not in the demo data.

## Setup

| Step | Time |
|---|---|
| Schema, triggers, API, views, security, catalog CSV | under 2 s |
| Generated data (`51_generate.sql`) | about 2 min 55 s |
| **Total `run_all.sql`** | **2 min 57 s** |

Almost all of the time is the 26 batches of 2 000 order attempts. Out of 50 000 attempts about 47 800 become orders; the rest break a rule (age rating, product already owned, DLC without its base game) and are skipped. This shows that the rules also apply while the data is generated.

## Unit tests

`tests/run_unit_tests.sql`: **140 / 140 PASS** in 0.3 s. Every API function has at least one success case and one rejected case, and every test runs inside a transaction that is rolled back.

## T1 — Two psql sessions buy the same listing (Method A, row locks)

| Session | Start | What happened | End |
|---|---|---|---|
| A | 15:09:07.87 | `buy_listing_lock` → transfer 71094, waits 5 s, COMMIT | 15:09:12.89 |
| B | 15:09:08.91 | **waited 4.0 s** for A's row lock, then `GV010: listing 3029 is not active` | 15:09:12.89 |

The listing is `sold` to A, and there is **one** `market_purchase` ledger row for it. **Exactly one commit.** ✔

## T2 — 50 pgbench clients buy the same listing

`pgbench -n -c 50 -j 50 -t 1`, with `--max-tries=10` for Method B. Each client is a different buyer with enough money, and each run uses a new listing. Three runs:

| Run | Method | Sold | GV010 | Failed tx | Retried tx | Average latency |
|---|---|---|---|---|---|---|
| 1 | A — row locks (`FOR UPDATE`) | 1 | 49 | 0 | — | 30.5 ms |
| 1 | B — SERIALIZABLE (SSI) | 1 | 49 | 0 | 49 | 44.5 ms |
| 2 | A — row locks | 1 | 49 | 0 | — | 25.5 ms |
| 2 | B — SERIALIZABLE | 1 | 49 | 0 | 42 | 41.2 ms |
| 3 | A — row locks | 1 | 49 | 0 | — | 24.7 ms |
| 3 | B — SERIALIZABLE | 1 | 49 | 0 | 39 | 39.4 ms |

Both methods always give **1 sale and 49 rejections** ✔. Every listing has a single `market_purchase` row, its transfer sums to 0.00, and `v_ledger_check` and `v_transfer_check` stay empty after every run.

What the numbers show:
- With Method A the 49 losing clients **wait** on the listing row. When the lock is released they see the listing as `sold` and get GV010. Nothing has to be repeated.
- With Method B the losing clients get **40001 serialization_failure** when they touch the same row. pgbench runs the transaction again, and the second try sees GV010. Between 39 and 49 of the 49 losers needed one retry; the others started after the winner had committed and got GV010 directly.
- Average latency is **about 45–60% higher with Method B** in every run, because each retried client does its work twice.

**Decision:** money functions use **Method A, row locking**, as the default (`checkout`, `buy_listing_lock`, `approve_refund`, `pay_publisher`). Method B is correct too, but in this "one hot row" situation it only adds retries. `buy_listing_ssi` is kept so that the two methods can be compared. The sample is small (50 clients) and the times move by about ±20% between runs, but the direction is the same in every run.

## T3 — Balance 50 TL, two 40 TL purchases at the same time

| Session | Result |
|---|---|
| A | balance 50.00 → buys listing 3030 → waits 5 s → COMMIT → balance 10.00 |
| B | waits for A on the buyer's wallet row, then `GV002: insufficient funds: balance 10.00, price 40.00` |

Final balance **10.00 TL** ✔. Listing 3030 is `sold`, listing 3031 is still `active`. The same balance could not be spent twice.

## T4 — Ledger check after the full data load and T1–T3

| Check | Value |
|---|---|
| Wallets | 5 352 (5 307 users, 44 publishers, 1 platform) |
| Ledger rows / transfers | 119 188 / 69 665 |
| `v_ledger_check` (balance ≠ sum of its transactions) | **0** ✔ |
| `v_transfer_check` (transfer that does not sum to 0) | **0** ✔ |
| Sum of all balances = sum of all top-ups | 21 400 750.00 = 21 400 750.00 ✔ |

By transaction type: `purchase` −15 553 942.62 and `sale_income` +15 553 942.62; `market_purchase` −144 128.42 = `market_proceeds` 129 989.95 + `market_fee` 14 138.47; `refund` and `payout` groups each sum to 0. No wallet is below 0. Money is never created or lost; it only moves between wallets.

## T5 — Refund rules

| Case | Result | Wallet and license |
|---|---|---|
| (a) order from 15 days ago | `GV008: refund not allowed: older than 14 days` | unchanged (853.00, license active) ✔ |
| (b) game played for 180 minutes | `GV008: refund not allowed: played 180 min (limit 120)` | unchanged ✔ |
| (c) new game, not played | request + admin approval → refund transfer 71539 | 853.00 → 902.00 (+49.00), license `revoked`, order `refunded` ✔ |

No refund request was created in (a) and (b). The dates and playtime were changed only inside the test script, and everything is rolled back at the end.

## T6 — Constraints

| Attempt | Through the API | Direct INSERT/UPDATE |
|---|---|---|
| Second active license | `GV004: user … already owns product 18` | `23505: … "ux_license_one_active"` |
| Used key | `GV007: key … is invalid or already used` | `23505: … "license_key_code_key"` |
| Review without a license | `GV012: user … has no active license for 18` | `GV012: only the holder of an active license can review` (trigger) |

All rejected ✔. The direct statements show that the rules are inside the database itself, not only in the API functions.

## T7 — Store search with and without the GIN index

Query: `WHERE search_doc @@ to_tsquery('simple', …)` with `EXPLAIN ANALYZE`. Three runs; times are the typical values.

**Real `product` table (300 rows, 'valley' → 6 rows):**

| Case | Plan | Execution time |
|---|---|---|
| Index exists, planner's choice | Seq Scan | 0.03–0.12 ms |
| Index exists, `enable_seqscan = off` | Bitmap Index Scan on `ix_product_search` | 0.02–0.08 ms |
| Index dropped | Seq Scan | 0.03–0.12 ms |

With 300 rows the table is only a few pages, so the planner does not use the index: a sequential scan is just as cheap. **At this size the GIN index makes no real difference.**

**Temporary table with 100 000 rows:**

| Query | No index (Seq Scan) | GIN index (Bitmap Index Scan) |
|---|---|---|
| common word 'valley' (4 893 rows, about 5%) | 6.5–7.0 ms | 3.1–3.2 ms (8.5 ms on the first, cold run) |
| rare word 'starfall' (50 rows) | 6.4–6.9 ms | **0.015–0.018 ms** |

The gain from the GIN index depends on **selectivity**: a rare word is about **400 times faster**, a common word only about 2 times. As the catalog grows, the store search needs the GIN index.

## Security check (`tests/security_check.sql`, role `demo_player`)

| Attempt | Result |
|---|---|
| Direct INSERT into `license` | DENIED (42501) ✔ |
| `UPDATE wallet SET balance = …` | DENIED (42501) ✔ |
| Reading `wallet_tx` | DENIED (42501) ✔ |
| Reading password hashes in `app_user` | DENIED (42501) ✔ |
| Calling the helper `post_tx` | DENIED (42501) ✔ |
| Reading `v_store` (title and price) | ALLOWED ✔ |
| Reading `v_order_detail` (including the refund check) | ALLOWED ✔ |
| Calling the `top_up` API | ALLOWED ✔ |

Even the superuser cannot run `UPDATE wallet SET balance …` (GV015, trigger) or change or delete `wallet_tx` rows (GV015, append-only). Unit tests W05–W07 check this.

## Summary against the proposal (Table 3)

| Test | Expected | Result |
|---|---|---|
| T1 | exactly one commit | ✔ one commit, B waited 4 s and got GV010 |
| T2 | 1 sale, 49 rejected | ✔ in all 3 runs with both methods; row locking is about 35% faster |
| T3 | final balance 10 TL | ✔ 10.00 TL, second purchase GV002 |
| T4 | zero mismatches | ✔ 0 / 0, money conserved |
| T5 | no wallet or license change | ✔ for (a) and (b); (c) refunds 49.00 TL |
| T6 | rejected by constraint | ✔ by the API and by the database itself |
| T7 | plans and times compared | ✔ no gain at 300 rows, up to 400× at 100 000 rows |
