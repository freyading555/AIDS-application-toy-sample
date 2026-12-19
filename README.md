[README (1).md](https://github.com/user-attachments/files/36579598/README.1.md)
# Coding samples

This repository collects Stata coding samples from research and coursework. Each project sits in its own folder with a do-file and, where possible, its data. The first column below links to the folder.

| Project | What it shows | Tools | Data |
|---|---|---|---|
| [Migration to Special Economic Zones (SEZs) in China](sez_migration/) · [notes](#project-1-migration-to-special-economic-zones-sezs-in-china) | Large-scale data management, grouping logic, manual checks of risky cases | Stata | survey data protected, not included |
| [Cereal demand with the Almost Ideal Demand System](aids_cereal_demand/) · [notes](#project-2-cereal-demand-with-the-almost-ideal-demand-system-aids) | Structural demand estimation, IV / GMM, iterative estimation, elasticities | Stata | included (`products.csv`) |

Suggested layout:

```
coding-samples/
├── README.md
├── sez_migration/
│   ├── lastname_coding_sample_sez_migration.do
│   └── tool_unique_SEZ.dta
└── aids_cereal_demand/
    ├── aids_cereal_demand.do
    └── products.csv
```

Comment conventions in the do-files: `*` marks a part, `**` a section, `//` a note on the line or block below it.

---

## Project 1: Migration to Special Economic Zones (SEZs) in China

This do-file is a cleaned extract from a research-assistant project. It builds a migration-event dataset from a household survey, classifies migrants into three groups according to when they moved to a city relative to the year the city became an SEZ, checks the classification, and then compares the groups.

The survey data are protected and are not included, so the file cannot be run as is; it is meant to be read. The small SEZ lookup table (`tool_unique_SEZ.dta`) is included. With the input files listed below, the code runs in order from top to bottom.

### What the code does

| Part | Task | Main output |
|---|---|---|
| 1 | Convert the wide-format survey (up to 9 reported moves per person) into one row per migration | `migration_event.dta` |
| 2 | Classify migrants into groups A / B / C and validate the classification | `A.dta`, `B.dta`, `C.dta` |
| 3 | Balance tests across groups, then regressions of occupational mobility | regression output only |

**Part 1: raw CLDS 2014 → migration-event table.**
Starts from the individual-level CLDS 2014 file, keeps only the variables needed later, and drops people who never migrated. `expand` creates one row per reported move, and `forvalues` loops fill in the year and destination (province / city / county) of the k-th move. It then creates `currage`, `nthmove` (chronological order; ties in the same year follow the survey order) and `Nmove` (total moves per person). All moves are kept, including several in the same year, and a check counts how many moves share a year with another move.

**Part 2: grouping migrants.**
Groups are defined by comparing the year of each move (`curryear`) with the SEZ establishment year of the destination city (`time`, from a lookup table):

- **B**: moved to a city before it became an SEZ and was still there after it became one.
- **C**: moved to an SEZ city in or after its establishment year. Because the data have annual precision, `curryear == time` is assigned to C.
- **A**: all other migrants (never moved to an SEZ city, or left before it became an SEZ).

B is built first, C from the remaining people, and A as everyone else. B also gets `exposure` (years until the next move, or until 2014) and `timelag` (`curryear - time`), which Part 3 uses to define stricter versions of B.

**Part 3: balance tests and regressions.**
Builds one row per individual for each group, then (1) tests whether background characteristics (parents' occupation, education, hukou at birth, etc.) differ across groups, using dummies D1 (B or C vs A) and D2 (C vs A and B), and (2) regresses occupational mobility (last occupation minus father's occupation, and its relative version) on group B vs A and on exposure. Both are repeated for stricter definitions of B (arrived at least 5 / 10 / 15 / 20 years before the SEZ was established) in a loop.

### Where the manual checks are

- **Boundary year** (`curryear == time`): the rule is stated in the group C step.
- **SEZs established after 2014**: 21 city codes are dropped right after the first SEZ merge. Without this, people who moved only to these cities were misclassified. The three individuals that revealed this were found by tracing the `A_dummy` outliers by hand.
- **Unmatched SEZ-table rows**: `drop if _merge==2` after the second SEZ merge. A city that is in the lookup table but has no migrant would otherwise enter as a record with missing `curryear`, pass `curryear >= time` (missing counts as +infinity), and end up in C.
- **Validation of group A** (`A_dummy`): every group A member must satisfy "left before the city became an SEZ, or moved to a city that never became one in the sample". The count of violations is 0.
- **Same-year moves**: kept rather than dropped, so that `nthmove` and `Nmove` are consecutive and the next-move comparison in group B is not affected.

### Input files

| File | Content |
|---|---|
| `CLDS2014-individual-raw.dta` | CLDS 2014 individual survey (raw); not included, data protection |
| `clds20181614.dta` | individual-level background variables, one row per person; not included, data protection |
| `tool_unique_SEZ.dta` | SEZ city code (`currcity_s`) and establishment year (`time`), one row per city; included |

### Key variables

`IID2014` individual id · `curryear` year of the move · `currage` age at the move · `nthmove` / `Nmove` order of the move / total number of moves · `currcity_s` destination city code (6-digit string; direct-controlled municipalities recoded, e.g. 110100 → 110000) · `time` year the destination city became an SEZ · `exposure`, `timelag` see Part 2.

---

## Project 2: Cereal demand with the Almost Ideal Demand System (AIDS)

Adapted from an applied microeconometrics assignment. The do-file estimates cereal demand with the Almost Ideal Demand System of Deaton and Muellbauer (1980) by OLS, instrumental variables and GMM, compares the Stone and exact AIDS price indices, and computes quantity elasticities. Run it from the folder that contains `products.csv`.

### Data

`products.csv` has one row per product in a city-quarter (2,256 rows).

| Variable | Content |
|---|---|
| `market` | city-quarter identifier, e.g. C01Q1 |
| `product` | cereal product identifier |
| `mushy` | texture indicator (1 = mushy) |
| `servings_sold`, `city_population` | quantity sold, city population |
| `price_per_serving` | price per serving in dollars |
| `price_instrument` | supplied Hausman-type instrument, built from prices of the same product in other markets |

### What the code does

1. **Shares.** Expenditure is price × servings; the outcome is a product's share of total cereal expenditure in its city-quarter. A check confirms that shares sum to one in every city-quarter.
2. **Stone index and OLS baseline.** The log price index is the share-weighted mean of log prices. To keep the model compact, all own-price coefficients are equal, as are all cross-price coefficients, and homogeneity requires `gamma_own + (K-1)*gamma_cross = 0`. This leaves one free price coefficient, whose regressor is the product's log price minus its rivals' mean log price. By construction, each cross-price coefficient is small relative to the own-price one, so the model says little about which rivals are the closest substitutes.
3. **Instrumental variables.** Prices are instrumented with the other-cities price of the same product, with the same own-minus-rivals transformation. Relevance rests on a cost component shared across cities in a quarter; exogeneity requires local promotional shocks to be independent across cities. A national advertising campaign or correlated local demand shocks would violate it. The data give only the pre-built instrument, so the donor cities, averaging rule and quarter matching cannot be verified. Both stages use product fixed effects, a simplification of a product-by-city specification.
4. **GMM.** One excluded instrument for one endogenous regressor means exact identification, so GMM and 2SLS give the same point estimates.
5. **Exact AIDS price index.** The exact index depends on the price coefficients, so it is computed iteratively, starting from the Stone IV estimates, until the largest coefficient change is below 0.0001. The Stone and exact coefficients are then compared.
6. **Elasticities.** Exact-index GMM estimates, followed by Marshallian own- and cross-price, expenditure and Hicksian elasticities, evaluated at mean budget shares.

### Results

Selected results are listed at the end of the do-file (reference values recomputed independently in Python). In short: the first-stage F statistic is about 1,653; the own-price coefficient moves from -0.072 (Stone OLS) to -0.085 (Stone 2SLS); Stone and exact price coefficients are almost identical, while the expenditure coefficient differs by about 6%; the Marshallian own-price elasticity is about -3.04 under 2SLS (-2.73 under OLS).
