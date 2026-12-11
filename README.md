# GameVault

The database layer of a Steam-like digital game store. It is written entirely in SQL and PL/pgSQL on PostgreSQL. There is no GUI; everything is used through `psql`.

The core problem of the project is **keeping money consistent under concurrent transactions**:

- a market listing is sold at most once,
- a user cannot spend the same balance twice,
- every wallet balance always equals the sum of its own transactions and can never go negative.

All rules live inside the database (constraints, triggers, functions, transactions), so they hold no matter who sends the query.

Database Systems course term project, İdil Türe, Arel University.

## Setup

Requires PostgreSQL 16 or later.

```bash
createdb -U postgres gamevault
psql -U postgres -d gamevault -f run_all.sql
```

Setup takes about 3 minutes. At the end both ledger checks should print `0`. For the schema and catalog only (a few seconds):

```bash
psql -U postgres -d gamevault -v noseed=1 -f run_all.sql
```

## Menu

```bash
psql -U postgres -d gamevault -f menu/menu.sql 2>/dev/null
```

The menu is written only with psql commands (`\prompt`, `\echo`, `\if`, `\gset`, `\ir`). It opens with a login and sign-up screen. Passwords are stored as bcrypt hashes with `pgcrypto` and are hidden while typing. The login functions (`login_user`, `login_publisher`, `login_admin`) return the same error for a wrong username and a wrong password, and a banned user cannot log in. Every input is checked as soon as it is typed by the `input_problem` function (is the username taken, is the date valid, is the product yours...). If it is wrong, the reason is shown and the same question is asked again; leaving it empty cancels the action. If a rule is still violated, `error_text` turns the error code into a readable message (for example GV002 → "Insufficient balance.") and the menu keeps running. `2>/dev/null` hides psql's raw error lines, so the user only sees the menu's own messages.

Demo accounts:

| Role | Login | Password |
|---|---|---|
| Player | `idil` | `idil123` |
| Player | other users (e.g. `berrygamer1`) | `gamevault` |
| Publisher | company name (e.g. `ConcernedApe`, `Gameloft`) | `publisher123` |
| Admin | `idil@gamevault.test` | `admin123` |
| Player | `test` | `testtest` |
| Publisher | `test` | `testtest` |
| Admin | `test@mail.com` | `testtest` |

## Dataset

We built the dataset ourselves. It has two parts.

**1. Catalog (`data/catalog/`, prepared by hand).** The CSV files are read with `\copy` and inserted through the API functions instead of directly into the tables, so every rule applies to the data as well.

| File | Rows | Contents |
|---|---|---|
| `games.csv` | 55 | Games (Stardew Valley, Disney Dreamlight Valley, Coral Island, Hades…), publisher, developer, tags, platforms |
| `dlcs.csv` | 17 | DLCs and their base games |
| `bundles.csv` | 9 | Bundles and their contents |
| `companies.csv` | 60 | Companies (developer, publisher or both) |
| `tags.csv` | 29 | Tags |
| `achievements.csv` | 41 | Achievements (games not in the list get 5 generic achievements) |
| `items.csv` | 34 | In-game items |
| `admins.csv` | 3 | Administrators |

Prices are GameVault's own prices in TL.

**2. Generated data (`sql/51_generate.sql`, generated with SQL).** `setseed` makes every install produce the same data. Generation uses only functions. First the catalog is grown from 81 to 300 products: 179 more games (titles such as "Hollow Orchard" or "Iron Bakery", with publisher, developer, tags, platforms, 5 achievements and one market item each) and 40 DLCs for them, all added through `publish_product` and the other publisher functions. Then 50 000 order attempts are split into batches of 2 000 with `\gexec`, and each batch runs in its own transaction. About two thirds of the purchases go to the hand-made catalog, so well-known games stay the best sellers. Attempts that break a rule, such as the age rating or insufficient balance, are skipped.

| Table | Rows (approx.) |
|---|---|
| product | 300 (234 games, 57 DLCs, 9 bundles) |
| app_user | 5 000 (8% under 18, 50 banned) |
| orders / order_line | 48 000 / 63 000 |
| license | 64 000 |
| wallet_tx | 119 000 |
| play_session / unlock / review | 42 000 / 27 000 / 7 000 |
| item / listing | 5 000 / 3 000 |
| refund_req | 300 |

The first user is `idil`. This account owns Stardew Valley and Disney Dreamlight Valley and has play history and reviews, so it is ready for a demo.

To export all generated data as CSV:

```bash
psql -U postgres -d gamevault -f export_dataset.sql
```

The files are written to `data/export/` (about 18 MB; not added to git because every install can regenerate them).

## Tests

All tests are in the `tests/` folder and run after setup. The unit tests, T5, T6 and the security check end with `ROLLBACK` and do not change the database.

```bash
psql -U postgres -d gamevault -f tests/run_unit_tests.sql
```

The 140 unit tests (schema, wallet, cart, keys, sessions, market, refunds, bans, login) set up their own small data and print a PASS/FAIL table.

| Test | What it shows | How to run |
|---|---|---|
| T1 | Two people cannot buy the same listing | `t1_setup.sql`, then `t1_session_a.sql` and `t1_session_b.sql` at the same time in two terminals. B waits for A and gets GV010 |
| T2 | 50 clients buy the same listing, only one succeeds | `t2_setup.sql`, two `pgbench` commands, `t2_report.sql` |
| T3 | The same balance cannot be spent twice (50 TL, two 40 TL purchases) | `t1_setup.sql`, then `t3_session_a.sql` and `t3_session_b.sql` at the same time. B gets GV002 and 10 TL remains |
| T4 | The ledger is consistent and money is conserved | `t4_ledger_check.sql` |
| T5 | Refund rules (14 days, 120 minutes) | `t5_refund.sql` |
| T6 | Second license, used key, review without a license | `t6_constraints.sql` |
| T7 | Search with and without a GIN index | `t7_search_index.sql` |
| Security | The player role cannot access tables or password hashes, it can only call the API | `security_check.sql` |

T2 commands:

```bash
pgbench -U postgres -n -c 50 -j 50 -t 1 -f tests/t2_pgbench_lock.sql gamevault
pgbench -U postgres -n -c 50 -j 50 -t 1 --max-tries=10 -f tests/t2_pgbench_ssi.sql gamevault
```

Both methods give the same result: 1 sale, 49 GV010. With the locking method (A) clients wait in turn; with the SSI method (B) most of the 49 losing transactions get a serialization error and pgbench retries them. Row locking was about 35% faster, so it is the default for all money functions (see `docs/test_results.md`).

## Documents

- [`docs/test_results.md`](docs/test_results.md): measured results of the unit tests, T1–T7 and the security check, and the choice between row locking and SERIALIZABLE.
- [`docs/design_changes.md`](docs/design_changes.md): every deliberate difference from the proposal and the EER diagram.

## Error codes

| Code | Meaning |
|---|---|
| GV001 | User is banned |
| GV002 | Insufficient balance |
| GV003 | Cart is empty |
| GV004 | Product already owned |
| GV005 | Age rating |
| GV006 | Gift rule (not a friend, or gifting yourself) |
| GV007 | Key is invalid or already used |
| GV008 | Refund rule |
| GV009 | Nothing is due to the publisher |
| GV010 | Listing is not active |
| GV011 | Market rule (ownership, price, own listing) |
| GV012 | Active license required |
| GV013 | DLC requires the base game |
| GV014 | Not allowed (another publisher's product, not an admin) |
| GV015 | Ledger rule (append-only, transfers must sum to zero) |
| GV016 | Product specialization rule (subclass, bundle contents) |
| GV017 | Play session rule |
| GV018 | Friendship rule |
| GV019 | Invalid value (amount, password length, etc.) |
| GV020 | SSI method called outside SERIALIZABLE |
| GV021 | Review already written |
| GV022 | Wrong username/email or password |
