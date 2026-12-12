# SciFin Calc — Global Finance Specification (FIN_GLOBAL_SPEC.md)

Universal, jurisdiction-agnostic finance suite for personal and corporate
calculation. This document replaces the former India-specific specification.
All finance logic lives in pure Dart under `lib/core/finance/` with zero
`package:flutter/...` imports, runs fully offline, and makes zero network
calls. Currency, grouping, tax brackets, and rates are user inputs or
persisted preferences — no country law is hardcoded.

---

## 1. Shell Scope & Navigation

The `Finance` mode body (`lib/ui/finance_panel.dart`) provides:

* **Pinned sub-tabs:** `DCA / SIP` | `Drawdown` | `XIRR` | `Loan / EMI`.
* **`Tools ▾` selector:** `TVM Solver`, `Compound Savings`, `NPV & Capital
  Budgeting`, `Retirement / FIRE`, `Bond Yield & Pricing`,
  `Global Tax (Brackets & Capital Gains)`.
* **Quick currency pill:** `$ ▾`-style selector (top of the panel) switching
  the display currency preset for every result in the panel.
* Every mode remains reachable from the persistent top-bar controls
  described in `CALC_PRO_SPEC.md` §1.1 (mode pill, `MODE` button, leading
  back icon, drawer `Switch Mode`, system Back, desktop `Escape`).

Cross-mode send-to chips from scalar calculator results:
`→ DCA` (seed periodic investment), `→ Drawdown` (seed corpus),
`→ XIRR` (seed current value), `→ TVM` (seed PV).

---

## 2. Multi-Currency Formatting (`currency_formatter.dart`)

* **Default:** `$` (USD) with international 3-digit grouping
  (`1,234,567.89`) and `K` / `M` / `B` / `T` shorthand subtitles
  (`$1.23M`). Negative values render as `-$1,234.56`.
* **Currency presets** (`CurrencyPreset`, persisted in `AppStorage`
  settings as `currencyCode` + `groupingMode`):
  `$ USD` (2dp), `€ EUR` (2), `£ GBP` (2), `¥ JPY` (0),
  `₹ INR` (2), `A$ AUD` (2), `C$ CAD` (2), `CHF` (2, symbol prefix `CHF `).
* **Grouping modes:** `International` — groups of 3 (`1,000,000`);
  `South Asian` — rightmost 3, then groups of 2 (`10,00,000`).
  International is the default.
* Shorthand thresholds: `K` ≥ 1e3, `M` ≥ 1e6, `B` ≥ 1e9, `T` ≥ 1e12,
  always 2 fraction digits; below 1e3 the shorthand is empty.

Deterministic checks: `$1,234,567.89` / `$1.23M`;
`¥1,234,568` from `1234567.89` JPY; INR `12543210.5` formats as
`₹1,25,43,210.50` (South Asian) and `₹12,543,210.50` (International).

---

## 3. Pinned Calculators

### 3.1 DCA / SIP (`DcaSipEngine`)

Monthly recurring investment. With monthly rate `r_m = R/(12·100)`:

* Beginning-of-period (annuity due): `B_m = (B_{m-1} + P_m)(1 + r_m)`
* End-of-period (ordinary annuity): `B_m = B_{m-1}(1 + r_m) + P_m`
* Optional annual step-up from year 2: percentage
  `P_m = P·(1 + s/100)^y` (`y = ⌊(m−1)/12⌋`) or fixed
  `P_m = P + y·s`.
* Inflation-adjusted real value: `B_N / (1 + i/100)^(N/12)`.
* Outputs: total invested, wealth gain, nominal maturity, real value and
  a yearly schedule (monthly amount, annual invested, interest, closing).

### 3.2 Retirement Drawdown / SWP (`DrawdownEngine`)

Periodic withdrawal from a corpus with annual withdrawal hike
`W_m = W_0·(1 + h/100)^y` and the same two timings:

* End-of-period: `B_pre = B_{m-1}(1 + r_m)`, `W_m^actual = min(B_pre, W_m)`,
  `B_m = B_pre − W_m^actual`.
* Beginning-of-period: withdraw first, then grow the remainder.
* **Depletion** is the first month whose scheduled withdrawal is capped
  (`W_m^actual < W_m`), reported as `Depleted in Year Y, Month M`;
  otherwise `Sustained`. Outputs include total withdrawn, final corpus,
  total return earned (`withdrawn + final − initial`), and monthly/yearly
  schedules.

### 3.3 XIRR & IRR (`XirrEngine`)

* **XIRR (Actual/365):** solve `Σ cf_i / (1 + r)^((d_i − d_0)/365) = 0`
  with a damped Newton–Raphson ladder (successive guesses, step clamped)
  and a bracketed bisection fallback over a sign-change scan on
  `[−0.9999, 100]`. Excel `=XIRR()` compatible. Validation: at least two
  flows, at least one negative and one positive amount, and
  `max(date) > min(date)`. Includes the two-column clipboard parser
  (tab/comma/semicolon/space separated; `YYYY-MM-DD`, `DD/MM/YYYY`,
  `DD-MM-YYYY`, `DD-MMM-YYYY`; `₹`/commas stripped) and a recurring-DCA
  flow generator.
* **Periodic IRR:** for equal-interval flows `cf_0..cf_n`, solve
  `Σ cf_t / (1 + r)^t = 0` by the same Newton + bisection hybrid.
  Returns the per-period rate as a fraction.

### 3.4 Loan / Mortgage Amortization (`LoanEngine`)

Fixed-rate reducing-balance loan. Monthly rate `r_m = R/(12·100)`:

* Payment: `EMI = P·r_m(1 + r_m)^N / ((1 + r_m)^N − 1)` (`P/N` when `R = 0`).
* Monthly simulation applies optional extra per-period payments, an
  annual extra payment (every 12th period), and a one-time extra payment
  in a chosen period, capped at the outstanding balance.
* Prepayment modes: `reduceTenure` (payment constant, term shrinks) and
  `reduceEmi` (payment recomputed over the remaining original term after
  each prepayment).
* Outputs: base/revised payment, actual total interest, interest saved
  versus the no-prepayment baseline, tenure reduction, and a full
  schedule (opening, payment, extra, principal, interest, closing).

---

## 4. Grouped Tools (`Tools ▾`)

### 4.1 5-Key TVM Solver (`TvmEngine`)

Classic financial-calculator equation with per-period rate
`r = (1 + (I/Y/100)/C/Y)^(C/Y · 1/P/Y) − 1` (equal `P/Y` and `C/Y` reduce
to `r = (I/Y/100)/P/Y`), `q = (1 + r)^N`, and `B = 1` in BEGIN mode, `0` in
END mode:

`FV + PV·q + PMT·(1 + r·B)·((q − 1)/r) = 0` (limit `FV + PV + PMT·N = 0`
at `r = 0`). Sign convention: inflows positive (PV received is `+`,
payments made are `−`). Enter any four of `N, I/Y, PV, PMT, FV` and the
fifth is solved closed-form, except `I/Y`, which is solved numerically
(bracket scan + bisection on the residual). Exactly one variable may be
left blank.

### 4.2 Compound Interest & Recurring Deposit (`CompoundSavingsEngine`)

Lump sum plus monthly recurring deposits (end or beginning of month) at a
nominal annual rate `R` compounded `m` times per year
(`Daily` 365, `Monthly` 12, `Quarterly` 4, `Semi-Annual` 2, `Annual` 1,
`Continuous`). Monthly growth uses the equivalent rate
`r_m = (1 + R/(100m))^(m/12) − 1` (continuous: `e^(R/100/12) − 1`).
Outputs future value, total contributed, interest earned, and APY/EAR
`((1 + R/(100m))^m − 1)·100` (continuous: `(e^(R/100) − 1)·100`).

### 4.3 NPV & Capital Budgeting (`NpvEngine`)

Initial outlay at `t=0` (entered positive) and end-of-year cash flows
`CF_1..CF_n` at discount rate `d`:

* `NPV = −Outlay + Σ CF_t/(1 + d)^t`
* `Profitability Index = (Σ discounted CF) / Outlay`
* Payback = first year cumulative undiscounted cash flow reaches the
  outlay, linearly interpolated inside the crossing year (`null` if
  never). Discounted Payback applies the same rule to discounted flows.

### 4.4 Retirement / FIRE Planner (`RetirementEngine`)

* Required nest egg at retirement: `Spending · (1 + i)^Y / SWR`
  (`i` = inflation, `Y` = years to retirement, `SWR` as a fraction);
  its present-day equivalent discounts at the expected return.
* Projected savings: `Current·(1 + R)^Y + Contribution·(((1 + R)^Y − 1)/R)`
  with annual end-of-year contributions.
* Gap = required nest egg − projected savings (negative means surplus).

### 4.5 Bond Yield & Pricing (`BondEngine`)

Face value `F`, annual coupon rate `c`, `m` coupons/year, `n = years·m`
periods (settlement on a coupon date, so accrued interest is 0):

* Coupon per period `C = F·c/(100m)`; price at yield `y` per period:
  `Price = C·((1 − (1 + y)^−n)/y) + F·(1 + y)^−n`.
* `YTM` inverts the price formula by bisection.
* Current yield `= (annual coupon / price)·100`.

### 4.6 Universal Marginal & Capital-Gains Tax (`GlobalTaxEngine`)

* **Marginal income tax:** user-supplied progressive brackets
  `(upTo, ratePct)` applied cumulatively to taxable income; outputs base
  tax, marginal (top) rate, effective rate, and a per-bracket breakdown.
  Brackets must ascend and end at infinity. No jurisdiction is hardcoded.
* **Capital gains:** `gain = proceeds − cost`; kind is `short-term` when
  `holdingYears ≤ shortTermThresholdYears` (default 1), else `long-term`.
  Taxable gain is `max(0, gain − exemption)` for long-term (exemption
  default 0) and `max(0, gain)` for short-term, taxed at the supplied
  flat rates.

---

## 5. Deterministic Test Vectors (G1–G10)

| ID | Inputs | Expected (tolerance) |
|----|--------|----------------------|
| G1 | DCA: 500/mo, 12% p.a., 10 yrs, beginning-of-period | Invested 60,000.00; FV 116,169.54 (±0.05). Step-up 10% variant invested 95,624.55 (±0.05) |
| G2 | Formatting §2 cases | `$1,234,567.89`, `$1.23M`, `¥1,234,568`, `₹1,25,43,210.50`, `₹12,543,210.50` (exact strings) |
| G3 | Drawdown: 250,000 corpus, 2,500/mo, 8%, end-of-period, 30 yrs | Depleted Month 166 (Year 14, Month 10); withdrawn 413,353.22 (±0.05) |
| G4 | XIRR: −10,000 on 2025-01-01…2025-12-01 monthly, +128,000 on 2026-01-01 | 12.4817% (±0.001) with NPV ≈ 0 |
| G5 | Periodic IRR: [−10000, 3000, 4000, 5000, 6000] | 24.8883% per period (±0.001) |
| G6 | TVM: PV 250,000, I/Y 6.5, P/Y=C/Y=12, N=360, FV=0 | PMT −1,580.17 (±0.01) |
| G7 | Compound: lump 10,000 + 200/mo (end), 7% monthly-compounded, 10 yrs | FV 54,713.58 (±0.05); APY 7.2290% (±0.0005) |
| G8 | NPV: outlay 100,000, CF [30k, 40k, 50k, 20k], 10% | NPV 11,556.59 (±0.05); PI 1.1156 (±0.0005); payback 2.6 yrs; discounted payback 3.1540 yrs (±0.001) |
| G9 | FIRE: spending 60,000/yr, SWR 4%, current 200,000, 12,000/yr, 7%, 25 yrs, 0% inflation | Nest egg 1,500,000.00; projected 1,844,474.98 (±0.05); surplus 344,474.98 |
| G10 | Bond: face 1,000, coupon 5% semi-annual, 10 yrs, YTM 4% → price 1,081.76 (±0.01), current yield 4.6221%. Tax: brackets [(10k,10%),(40k,20%),(100k,30%),(∞,40%)] on 85,000 → 20,500.00, marginal 30%, effective 24.1176% | As stated |

Loan (spec §3.4) reference: 300,000 at 6.5% over 360 monthly payments
gives payment 1,896.20 and total interest 382,633.47 (±0.05).
