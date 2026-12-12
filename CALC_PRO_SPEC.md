# Clean-Room Technical & Mathematical Specification: Scientific Calculator Engine (`CALC_PRO_SPEC.md`)

**Target Project:** `scifin_calc` (Offline, Zero-Permission Flutter App for Android & macOS)  
**Scope:** Multi-mode scientific, basic, complex, base-N, matrix, equation, and graphing calculator engine, hardware-ergonomic keypad layouts, local persistence, and deterministic test vectors.  
**Design Constraints:** Pure Dart (`lib/core/math/` with zero Flutter UI imports), deterministic expression AST (never `eval`), high-precision IEEE-754 double + rational fraction simplification, and seamless cross-mode value injection (`→ SIP`, `→ SWP`, `→ XIRR`, `→ Graph`, `→ M1`).

---

## 1. Shell Architecture & Mode Switching

### 1.1 Top Status Bar & Navigation Drawer
* **Left Hamburger Drawer (`≡`):** Opens local slide-over menu containing:
  * `Settings` (Theme: Matte Dark / Crisp Daylight, Decimal Places `0–12` or `Float`, Thousands Separator, Haptic Feedback toggle, Default Angle Unit)
  * `History` (Timestamped expression + result tape; tap any row to re-insert expression or result)
  * `Saved Scenarios` (Import/Export JSON snapshots across modes)
  * `Help` (Quick syntax and mode reference)
  * `About` (Version & offline zero-permission attestation)
* **Center Status Strip:** Displays active engine state pills:
  * Angle Unit pill: `DEG` | `RAD` | `GRA` (tappable shortcut or cycled via `DRG` key)
  * Mode-specific sub-indicator: `REC` / `POL` (in `Complex` mode) or `DEC` / `BIN` / `OCT` / `HEX` (in `Base In` mode)
* **Right Mode Indicator (persistent `MODE` trigger):** Displays the active mode uppercase badge (`SCIENTIFIC`, `BASIC`, `COMPLEX`, `BASE IN`, `MATRIX`, `EQUATION`, `GRAPH`, `FINANCE` — e.g. `FINANCE ▾`) as a tappable pill with a dropdown chevron that opens the `Select mode` dialog from **every** mode. The top bar also carries a persistent compact `MODE` button, and — next to the `≡` drawer button — a compact `←` back icon button (tooltip `Back to Scientific`) whenever the active mode is not `Scientific`, sized to stay overflow-free at 360px portrait width (especially `Finance` and `Graph`, which show no keypad). Android system Back / edge-swipe is intercepted via `PopScope`: it first closes the drawer if open, next returns to `Scientific` from `Finance`/`Graph`/`Matrix`/`Equation`/`Complex`/`Base In`/`Basic`, and only exits the app when already on `Scientific` with no drawer or dialog open. The `≡` drawer leads with a `Switch Mode` entry, and desktop `Escape` returns to `Scientific` when no modal or drawer is open. Mode switching and the way back therefore never depend on the keypad being visible.

### 1.2 `MODE` Selector Modal (`Select mode`)
Tapping the blue `MODE` button — on the keypad, in the persistent top bar, or via the top-right mode pill (`▾`) — (or `Cmd+1..8` on macOS) opens a clean single-choice radio dialog with 8 modes, reachable identically from all screen widths and all modes including `Finance` and `Graph`:
1. `Scientific`
2. `Basic`
3. `Complex`
4. `Base In`
5. `Matrix`
6. `Equation`
7. `Graph`
8. `Finance` *(links to `FIN_GLOBAL_SPEC.md`)*

---

## 2. Ergonomic Keypad & `SHIFT` Architecture

### 2.1 Shared Control & Navigation Cluster
* **`SHIFT` Key (Gold Accent):** Single-shot modifier toggle (with optional double-tap lock). When active, every key executes its secondary yellow legend printed directly above the key face, then automatically resets `SHIFT` to off.
* **`MODE` Key (Blue Accent):** Primary opens `Select mode` dialog; `SHIFT` (`SET`) opens `Settings`.
* **`DRG` Key:** Primary cycles `DEG` $\rightarrow$ `RAD` $\rightarrow$ `GRA`; `SHIFT` (`DRG>`) converts the currently displayed value/angle between units (e.g., `180°` $\rightarrow$ `π rad`).
* **4-Way D-Pad + Central `OK` Pill:** Moves cursor left/right inside the expression editor, scrolls history up/down, navigates matrix cells or equation coefficient boxes, and confirms selections (`OK`).
* **Edit & Execution Keys:**
  * `DEL` (Dark Red): Primary deletes character/token before cursor; `SHIFT` (`ok`) confirms active input.
  * `AC` (Dark Red): Primary clears current expression/input; `SHIFT` (`history`) opens History tape.
  * `=` (Double-height Action Key): Primary evaluates expression; `SHIFT` (`ans`) inserts last evaluated result `Ans`.
* **Memory Registers:**
  * `MR` (`SHIFT`: `RCL` — recall from `M1`–`M4` slot picker)
  * `MS` (`SHIFT`: `STO` — store current result into `M1`–`M4`)
  * `M+` (`SHIFT`: `M-` — add/subtract current result to active memory register)

### 2.2 Complete Mode-by-Mode Keymap Matrix

#### A. `SCIENTIFIC` Mode (Default)
* **Function Row 1 (6 columns):**
  * `HYP` (`SHIFT`: `FRAC` — toggles decimal $\leftrightarrow$ exact mixed/improper fraction display)
  * `SIN` (`SHIFT`: `sin⁻¹`; with `HYP`: `sinh` / `sinh⁻¹`)
  * `COS` (`SHIFT`: `cos⁻¹`; with `HYP`: `cosh` / `cosh⁻¹`)
  * `TAN` (`SHIFT`: `tan⁻¹`; with `HYP`: `tanh` / `tanh⁻¹`)
  * `LN` (`SHIFT`: `e^x`)
  * `LOG₁₀` (`SHIFT`: `logn` — arbitrary base $\log_a(b)$)
* **Function Row 2 (6 columns):**
  * `(` (`SHIFT`: `abs` — $\vert x \vert$)
  * `)` (`SHIFT`: `%` — percentage)
  * `X⁻¹` (`SHIFT`: `n!` — factorial / Gamma for non-integers)
  * `²√` (`SHIFT`: `³√`)
  * `X²` (`SHIFT`: `x³`)
  * `Y^X` (`SHIFT`: `^x√` — $x$-th root of $y$)
* **Numeric & Operator Grid (5 columns $\times$ 4 rows):**
  * Row 3: `7` | `8` | `9` | `DEL` (`ok`) | `AC` (`history`)
  * Row 4: `4` | `5` | `6` | `X` | `÷` (`arg`)
  * Row 5: `1` (`nPr`) | `2` (`nCr`) | `3` (`convert` — unit/constant converter) | `+` (`π`) | `=` (`ans`, spans rows 5–6)
  * Row 6: `0` (`const` — physical constants library) | `.` (`rnd` — random / round) | `±` (`x10^x` — scientific notation `E`) | `-` (`e`) | *(cont. `=`)*

#### B. `BASIC` Mode
Large, high-legibility 4-column layout for rapid everyday arithmetic:
* Row 1 (5 compact utility keys): `SHIFT` | `MODE` (`SET`) | `MR` (`RCL`) | `MS` (`STO`) | `M+` (`M-`)
* Row 2 (5 function keys): `(` (`abs`) | `)` (`%`) | `X⁻¹` (`n!`) | `Y^X` (`^x√`) | `²√` (`³√`)
* Row 3 (4 cols): `7` (`FRAC`) | `8` (`π`) | `9` (`x10^x`) | `AC` (`history`)
* Row 4 (4 cols): `4` | `5` | `6` | `DEL`
* Row 5 (4 cols): `1` | `2` | `3` | `±`
* Row 6 (4 cols): `0` | `X` | `+` | `=` (spans rows 6–7)
* Row 7 (4 cols): `.` | `÷` | `-` | *(cont. `=`)*

#### C. `COMPLEX` Mode
Retains the `SCIENTIFIC` grid with `REC`/`POL` indicator in the top bar and specialized `SHIFT` mappings on Row 4:
* `5` (`SHIFT`: `rec/pol` — converts output between $a + bi$ and $r \angle \theta$)
* `6` (`SHIFT`: `∠` — polar angle separator)
* `X` (`SHIFT`: `i` — imaginary unit $\sqrt{-1}$)
* `÷` (`SHIFT`: `arg` — principal argument $\text{atan2}(b, a)$)

#### D. `BASE IN` (Programmer) Mode
* Top bar displays active radix (`DEC`, `BIN`, `OCT`, or `HEX`) plus simultaneous live conversions for all four bases in the display viewport.
* **Row 1 (6 cols):** `A` | `B` | `C` | `D` | `E` | `F` *(enabled only in `HEX`)*
* **Row 2 (6 cols):** `(` | `)` | `DEC` | `BIN` | `OCT` | `HEX` *(radix switchers)*
* **Bitwise `SHIFT` legends on numeric keys:**
  * `7` (`and`), `8` (`or`), `9` (`xor`)
  * `4` (`not`), `5` (`<<`), `6` (`>>`)
* **Key Masking:** Automatically disables invalid digit keys for the active base (`2–9` disabled in `BIN`; `8–9` disabled in `OCT`).

#### E. `MATRIX` Mode
Retains the `SCIENTIFIC` grid and binds matrix operations to upper-digit `SHIFT` keys:
* `7` (`dim` — select matrix `MatA`–`MatD` and set rows $\times$ cols from $1\times1$ up to $9\times9$ (**Rule of 9**: single-tap `1`–`9` dimension chips, sparse `0` defaults, `Identity (I)` / `Zero (0)` / `Clear` presets, frozen `1..9` row/column headers with horizontal scrolling on narrow viewports)
* `8` (`data` — open grid cell editor for active matrix)
* `9` (`mat` — insert matrix token `MatA`–`MatD` into expression)
* `4` (`trn` — transpose $A^T$)
* `5` (`inv` — matrix inverse $A^{-1}$)
* `6` (`det` — determinant $\det(A)$)

#### F. `EQUATION` Mode
* Upper viewport displays solver type selector:
  1. **Simultaneous Linear Equations:** $[a_1x_1 + a_2x_2 + \dots + a_nx_n = C]$ ($n \in \{2, \dots, 9\}$, labels `x1`..`x9`)
  2. **Polynomial Equation:** $[a_0 + a_1x + a_2x^2 + \dots + a_nx^n = 0]$ (degree $n \in \{2, \dots, 9\}$; sparse defaults pre-fill `0`, so `x^9 - 1 = 0` needs only `a9 = 1`, `a0 = -1`)
* Selecting a type opens a clean coefficient matrix/box grid navigated via the D-pad.
* `3` (`SHIFT`: `solve`) or pressing `=` computes and displays all roots/solutions cleanly.

#### G. `GRAPH` Mode
* **Setup Viewport:**
  * Color-coded function fields: `f(X) =` (Red), `g(X) =` (Blue), `h(X) =` (Green)
  * `DRAW` button
  * Viewport framing controls: `Align center of screen with (x, y)` (`x = 0`, `y = 0`) and `Grid Spacing` (`1`)
* **Interactive Plot Canvas (`DRAW` view):**
  * Smooth 60fps `CustomPainter` rendering adaptive curve sampling (midpoint-deviation subdivision keeps steep curves like `f(x) = x^9` smooth and breaks polylines across vertical asymptotes such as `tan(x)` and `1/(x-2)` instead of drawing false verticals), major/minor coordinate gridlines, axis ticks, touch/trackpad pan & pinch-zoom, trace crosshair with live `(x, y)` readout, and automatic markers for **x-intercepts (roots)** and **intersections** (`f(x) = g(x)`).

---

## 3. Mathematical Engine Specifications (`lib/core/math/`)

### 3.1 Expression Tokenizer & Shunting-Yard AST (`ExpressionEngine`)
* **Token Types:** Number literals (decimal, scientific `1.5E-4`, rational), constants (`π`, `e`), variables (`x`, `Ans`, `M1`–`M4`), prefix functions (`sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, `ln`, `log10`, `logn`, `sqrt`, `cbrt`, `abs`), postfix operators (`!`, `%`, `⁻¹`, `²`, `³`), binary operators (`+`, `-`, `*`, `/`, `^`, `nroot`, `nPr`, `nCr`, `∠`), and parentheses.
* **Implicit Multiplication Insertion:** Automatically inserts `*` between:
  * Number followed by constant, variable, function, or `(` (e.g., `2π` $\rightarrow$ `2*π`, `3(4+5)` $\rightarrow$ `3*(4+5)`, `2sin(30)` $\rightarrow$ `2*sin(30)`)
  * `)` followed by `(`, number, variable, or function (e.g., `(2+3)(4+5)` $\rightarrow$ `(2+3)*(4+5)`)
* **Operator Precedence (Highest to Lowest):**
  1. Parentheses `(...)` & Function calls
  2. Postfix unary (`!`, `%`, `²`, `³`, `⁻¹`)
  3. Exponentiation (`^`, right-associative) & `nroot`
  4. Prefix unary negation (`-x`)
  5. Combinatorics (`nPr`, `nCr`)
  6. Multiplication (`*`), Division (`/`), Implicit Multiplication (left-associative)
  7. Addition (`+`), Subtraction (`-`) (left-associative)

### 3.2 Angle Unit Conversions (`AngleUnit`)
* Let $\theta_{\text{rad}}$ be radians:
  * `DEG`: $\theta_{\text{rad}} = \theta \cdot \frac{\pi}{180}$; inverse trig returns $\theta_{\text{rad}} \cdot \frac{180}{\pi}$.
  * `RAD`: $\theta_{\text{rad}} = \theta$.
  * `GRA` (Gradians): $\theta_{\text{rad}} = \theta \cdot \frac{\pi}{200}$; inverse trig returns $\theta_{\text{rad}} \cdot \frac{200}{\pi}$.
* **Domain Guards:** Return descriptive domain errors (e.g., `Domain Error: asin(|x| > 1)`, `Math Error: Division by zero`, `Undefined: tan(90°)`).

### 3.3 Complex Numbers (`ComplexEngine`)
* Representation: `Complex(double re, double im)`.
* Polar conversions:
  * $r = \sqrt{\text{re}^2 + \text{im}^2}$, $\theta = \text{convertFromRad}(\text{atan2}(\text{im}, \text{re}))$
  * From polar $(r, \theta)$: $\text{re} = r \cos(\theta_{\text{rad}})$, $\text{im} = r \sin(\theta_{\text{rad}})$.
* Support full arithmetic (`+`, `-`, `*`, `/`, `^`), `sqrt`, `exp`, `ln`, `sin`, `cos`, `abs` ($r$), `arg` ($\theta$), and conjugate.

### 3.4 Base-N Arithmetic (`BaseEngine`)
* Signed 64-bit two's complement integer representation (`int` in Dart VM).
* Bitwise operations: `AND` (`&`), `OR` (`|`), `XOR` (`^`), `NOT` (`~`), logical/arithmetic shifts `<<` and `>>`.

### 3.5 Matrix Algebra (`MatrixEngine`)
* Dimensions $R \times C$ where $1 \le R, C \le 9$ (**Rule of 9**), across registers `MatA`–`MatD`.
* Operations:
  * `add(A, B)` / `sub(A, B)` (requires identical dimensions)
  * `mul(A, B)` (requires $C_A == R_B$)
  * `transpose(A)`
  * `det(A)` (requires $R == C$; LU decomposition / Laplace expansion)
  * `inv(A)` (requires $R == C$ and $\vert\det(A)\vert > 10^{-12}$; Gauss-Jordan elimination with partial pivoting, otherwise throw `Singular / Ill-conditioned Matrix Error` when any $\vert\text{pivot}\vert < 10^{-12}$). Supports add/sub, scalar/matrix multiplication, transpose, trace, determinant and RREF up to $9\times9$.

### 3.6 Equation Solvers (`EquationEngine`)
* **Simultaneous Linear Systems ($A\mathbf{x} = \mathbf{b}$, $n \in \{2, \dots, 9\}$ with single-digit labels `x1`..`x9`):**
  * Solve using Gaussian elimination with partial pivoting.
  * Classify rank: unique solution $\mathbf{x}$, `No Solution (Inconsistent)`, or `Infinite Solutions (Dependent)`.
* **Polynomial Solver ($a_nx^n + \dots + a_1x + a_0 = 0$, $n \in \{2, \dots, 9\}$):**
  * Degree 2 (Quadratic): Closed-form quadratic formula returning real or complex conjugate pair $\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$.
  * Degrees 3–9: Durand-Kerner simultaneous root-finding polished with analytic-derivative Newton steps, returning all $n$ real and complex roots sorted by real part, with residual verification $\max_r \lvert P(r) \rvert < 10^{-9}$ (e.g. $x^9 - 1 = 0$ yields $x = 1$ plus four complex-conjugate pairs).

---

## 4. Cross-Mode Value Injection & Responsive Desktop Layout

### 4.1 Cross-Mode "Send To" Chips
Whenever `Scientific` or `Equation` mode produces a scalar real output $v$:
* Display compact action pills beneath the result line: `→ SIP` | `→ SWP` | `→ XIRR` | `→ Graph` | `→ M1`.
* Tapping a chip switches to that mode and populates the primary active field (e.g., `→ SIP` sets Monthly Investment = $v$; `→ Graph` appends $v$ into `f(X)`).

### 4.2 Adaptive Layout (Android vs. macOS)
* **Android Portrait:** Full-height single-column layout matching the 7-mode hardware ergonomics above, with swipe-down history drawer.
* **macOS Split-Pane Workbench:**
  * Left pane (`420px` fixed width): Active keypad or structured inputs (`Equation`, `Graph` setup, `Finance` inputs).
  * Right pane (flexible): Live multi-line expression/result display + interactive `Graph` canvas / `Matrix` grid / `Finance` charts & schedules / persistent `History` tape.
  * Physical keyboard shortcuts: `0–9`, `+ - * / ^ ( ) .`, `Enter` (`=`), `Backspace` (`DEL`), `Escape` (`AC`), `Cmd+C` (copy raw result), `Cmd+V` (paste expression or XIRR rows), `Cmd+1..8` (switch modes).

---

## 5. Deterministic Unit Test Vectors (`test/math_engine_test.dart`)

`muse-ember-1.1` must include and pass all reference test cases below:

| ID | Engine | Input / Operation | Expected Output (Tolerance) |
| :--- | :--- | :--- | :--- |
| **M1** | **Precedence & Implicit** | `2 + 3 * 4^2 - 2(3 + 1)` | `42` (exact) |
| **M2** | **Trig (`DEG` / `RAD` / `GRA`)** | `sin(30)` in `DEG`; `sin(π/6)` in `RAD`; `sin(100/3)` in `GRA` | `0.5` ($\pm 10^{-12}$) in all three modes |
| **M3** | **Combinatorics** | `10 nPr 3` and `10 nCr 3` | `720` and `120` (exact) |
| **M4** | **Fraction Toggle** | `0.375` $\rightarrow$ `FRAC` | `3/8` |
| **M5** | **Complex Arithmetic** | `(3 + 4i) * (1 - 2i)` and polar of `3 + 4i` in `DEG` | `11 - 2i`; `5 ∠ 53.13010235°` ($\pm 10^{-6}$) |
| **M6** | **Base-N & Bitwise** | `HEX: FF` $\rightarrow$ `BIN`, `OCT`, `DEC`; `DEC: 12 AND 10` | `11111111`, `377`, `255`; `8` |
| **M7** | **3x3 Matrix Inverse** | `A = [[1,2,3],[0,1,4],[5,6,0]]` | `det(A) = 1`; `A⁻¹ = [[-24,18,5],[20,-15,-4],[-5,4,1]]` |
| **M8** | **Linear System (3x3)** | `2x + y - z = 8`, `-3x - y + 2z = -11`, `-2x + y + 2z = -3` | `x = 2, y = 3, z = -1` ($\pm 10^{-9}$) |
| **M9** | **Quadratic Complex Roots** | `x² + 2x + 5 = 0` | `x₁ = -1 + 2i`, `x₂ = -1 - 2i` |
| **M10** | **Graph Intersection** | `f(x) = 6 - x`, `g(x) = 36 / x` (from screenshot `168308.png`) | Tangent intersection at `(6, 0)` |