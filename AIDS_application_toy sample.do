/*
Cereal Demand Estimation with the Almost Ideal Demand System
Stata coding sample adapted from an applied microeconometrics assignment

This file applies the Almost Ideal Demand System (AIDS) introduced by
Angus Deaton and John Muellbauer (1980) in "An Almost Ideal Demand System."
I estimate cereal demand using OLS, instrumental variables, and GMM,
compare Stone and exact AIDS price indices, and calculate quantity elasticities.
Run the do-file from the directory containing products.csv. 加一句dateset description.

Input data (one row per product in a city-quarter)
  market             City-quarter identifier, for example C01Q1.
  product            Cereal product identifier, for example F1B04.
  mushy              Texture indicator (1 = mushy, 0 = non-mushy).
  servings_sold      Number of servings sold.
  city_population    City population.
  price_per_serving  Price per serving in dollars.
  price_instrument   Supplied Hausman-type instrument built from prices
                     of the same product in other markets.
*/

clear all
import delimited "products.csv", clear


** 1. Create market identifiers and expenditure shares.

gen geo = substr(market,1,3)
gen qtr = substr(market,4,2)

quietly levelsof geo, local(cities)
quietly levelsof qtr, local(quarters)
quietly levelsof product, local(products)
local n_cities : word count `cities'
local n_quarters : word count `quarters'
local K : word count `products'
di "Cities = `n_cities', quarters = `n_quarters', products = `K'"

gen double x_ijt = price_per_serving * servings_sold
bysort market: egen double x_jt = total(x_ijt)
gen double w_ijt = x_ijt/x_jt
summ w_ijt

gen double lnp_ijt = ln(price_per_serving)
gen double lnz_ijt = ln(price_instrument) if price_instrument > 0 & price_instrument < .
gen double lnx_jt = ln(x_jt)

bysort market: egen double wsum = total(w_ijt)
bysort market: gen byte market_tag = (_n == 1)
quietly count if market_tag
di "City-quarters = " r(N)
quietly count if market_tag & abs(wsum-1) < 1e-8
di "City-quarters with budget shares summing to one = " r(N)



** 2. Construct the Stone price index and estimate the OLS baseline.

/*
The outcome is a product's share of total cereal expenditure in its
city-quarter. The model relates that share to log prices and ln(X/P).
The Stone index sets ln(P) equal to the budget-share-weighted mean of
log prices.

To keep the estimation workflow compact, the assignment sets all own-price
coefficients to gamma_own and all pairwise cross-price coefficients to
gamma_cross. Homogeneity requires each row of the price coefficient
matrix to sum to zero. Under this specification,

    gamma_own + (K - 1)*gamma_cross = 0.

Symmetry makes the column sums zero as well, as required by adding-up.
This leaves one free price coefficient and it is worth noting the following expected consequences. 
Its regressor, lnp_R, is the product's log price minus its rivals' mean log price. Each rival absorbs
the same fraction, 1/(K - 1), of the offset to the own-price share response.
This makes each cross-price coefficient small relative to the own-price coefficient by construction. It gives limited information about which individual rivals are the closest substitutes.
*/

gen double wlnp_ijt = w_ijt * lnp_ijt
bysort market: egen double lnp_s = total(wlnp_ijt)
summ lnp_s if market_tag
gen double lnx_real = lnx_jt - lnp_s

bysort market: egen double lnp_jt = total(lnp_ijt)
gen double mean_other_lnp_jt = (lnp_jt - lnp_ijt)/(`K'-1)
gen double lnp_R = lnp_ijt - mean_other_lnp_jt

encode product, gen(product_id)
reg w_ijt lnp_R lnx_real i.product_id, vce(robust)
scalar gamma_own_stone_ols = _b[lnp_R]
scalar gamma_cross_stone_ols = -gamma_own_stone_ols/(`K'-1)
scalar beta_stone_ols = _b[lnx_real]



** 3. Construct the restricted IV and estimate demand by 2SLS.

/*
The Hausman instrument is motivated by the pricing model

    ln(p_jnt) = delta_j*ln(c_jt) + alpha_jn + v_jnt.

Here j is product, n is city, and t is quarter. c_jt is a product-specific
cost shared across cities in quarter t. alpha_jn captures a persistent
product-city price component such as delivery costs. v_jnt captures
time-varying local components such as promotions. Local prices can be
endogenous when promotions respond to, or directly influence, demand.

Relevance. The price of product j in another city m in the same quarter
has the same delta_j*ln(c_jt) component. A change in packaging cost from
Q1 to Q2 can therefore move the price in both cities. Matching the quarter
aligns the two prices with the same time-varying cost. The first-stage
test checks whether the relative IV predicts the relative local price
after controlling for real cereal expenditure and product fixed effects.

Exogeneity. The design assumes that local promotional shocks are
independent across cities, so Cov(v_jnt, v_jmt) = 0 for m different
from n. For the exclusion restriction, other-city price movements must
also be unrelated to the target city's unobserved demand, conditional
on the controls. Common cost changes must affect local demand through
local prices. A national advertising campaign or correlated local
demand shocks could invalidate the instrument.

The data provide a preconstructed price_instrument. The other-city and
same-quarter pricing argument describes the design. The data supplied
here leave the donor cities, averaging rule, and quarter matching
unverified. The code applies the same own-minus-rivals transformation
to the logged instrument as to local log prices.

Both IV stages use product fixed effects. This simplifies the brand-by-city
specification in the 1994 beer application. The baseline allows products
to have different demand intercepts and uses the same intercept for a
given product across cities. Whether product-by-city effects are important
depends on the research question, local preferences and costs, and how
much within-city price variation remains after absorbing them. 
*/

bysort market: egen double sum_lnp_iv = total(lnz_ijt)
bysort market: egen iv_count = count(lnz_ijt)

gen double mean_other_lnp_iv = (sum_lnp_iv - lnz_ijt)/(iv_count-1) if iv_count > 1
gen double lnp_iv_R = lnz_ijt - mean_other_lnp_iv

reg lnp_R lnp_iv_R lnx_real i.product_id, vce(robust)
test lnp_iv_R

ivregress 2sls w_ijt lnx_real i.product_id (lnp_R = lnp_iv_R), vce(robust)
scalar gamma_own_stone_iv = _b[lnp_R]
scalar gamma_cross_stone_iv = -gamma_own_stone_iv/(`K'-1)
scalar beta_stone_iv = _b[lnx_real]




** 4. Estimate the Stone specification by GMM.

* One excluded IV for one endogenous regressor gives exact identification.
* 2SLS and GMM use the same moments and give the same point estimates.
ivregress gmm w_ijt lnx_real i.product_id (lnp_R = lnp_iv_R), ///
    wmatrix(robust) vce(robust)


	
** 5. Iterate on the exact AIDS price index.

* The exact index depends on the price coefficients. Start at the Stone IV estimates, use mean budget shares as the index weights alpha_i, and normalize the constant in the index to zero.
scalar gamma_own = gamma_own_stone_iv
scalar beta = beta_stone_iv
bysort product_id: egen double alpha_i = mean(w_ijt)

bysort market: egen double S1 = total(lnp_ijt)
gen double lnp2 = lnp_ijt^2
bysort market: egen double S2 = total(lnp2)
gen double a_lnp = alpha_i * lnp_ijt
bysort market: egen double A1 = total(a_lnp)

local tol 0.0001
local maxit 20
local converged 0
forvalues it = 1/`maxit' {
    scalar gamma_cross = -gamma_own/(`K'-1)
    gen double lnp_exact = A1 + 0.5*(gamma_own*S2 + gamma_cross*(S1^2-S2))
    gen double lnx_real_exact = lnx_jt - lnp_exact

    quietly ivregress 2sls w_ijt lnx_real_exact i.product_id ///
        (lnp_R = lnp_iv_R), vce(robust)
    scalar gamma_own_new = _b[lnp_R]
    scalar beta_new = _b[lnx_real_exact]
    scalar max_change = max(abs(gamma_own_new-gamma_own), abs(beta_new-beta))
    scalar gamma_own = gamma_own_new
    scalar beta = beta_new
    drop lnp_exact lnx_real_exact

    if max_change < `tol' {
        local converged 1
        di "Converged after `it' iteration(s). Largest coefficient change = " max_change
        continue, break
    }
}
if !`converged' {
    di as error "The exact-index estimates did not converge in `maxit' iterations."
    exit 430
}

scalar gamma_own_exact = gamma_own
scalar gamma_cross_exact = -gamma_own_exact/(`K'-1)
scalar beta_exact = beta
gen double lnp_exact = A1 + 0.5*(gamma_own_exact*S2 + gamma_cross_exact*(S1^2-S2))
gen double lnx_real_exact = lnx_jt - lnp_exact

di "Stone and exact AIDS 2SLS coefficient comparison"
foreach coef in gamma_own gamma_cross beta {
    di "`coef'   Stone = " `coef'_stone_iv "   Exact = " `coef'_exact
    di "  Absolute difference = " abs(`coef'_stone_iv - `coef'_exact)
    if `coef'_stone_iv != 0 {
        di "  Percent difference = " 100*(`coef'_stone_iv-`coef'_exact)/`coef'_stone_iv
    }
}



* 6. Estimate exact-index GMM and calculate quantity elasticities.

ivregress gmm w_ijt lnx_real_exact i.product_id (lnp_R = lnp_iv_R), ///
    wmatrix(robust) vce(robust)
di "Exact GMM own-price coefficient = " _b[lnp_R]
di "Exact GMM cross-price coefficient = " (-_b[lnp_R]/(`K'-1))
di "Exact GMM expenditure coefficient = " _b[lnx_real_exact]

* q_i = w_i*X/p_i. Evaluate the elasticities at mean budget shares using
* the Part 5 coefficients. The assignment approximates the log index
* derivative by the fixed budget share, including for exact-index fits.
summ w_ijt, meanonly
scalar w_bar = r(mean)
scalar w_bar_other = (1-w_bar)/(`K'-1)

scalar e_own = -1 + gamma_own_exact/w_bar - beta_exact
scalar e_cross = (gamma_cross_exact-beta_exact*w_bar_other)/w_bar
scalar eta = 1 + beta_exact/w_bar
scalar e_hicksian = e_own + eta*w_bar

di "Marshallian own-price elasticity = " e_own
di "Average Marshallian cross-price elasticity = " e_cross
di "Expenditure elasticity = " eta
di "Hicksian own-price elasticity = " e_hicksian

/*
Selected results for products.csv
Reference values were independently recomputed in Python from the
specifications above. Figures are rounded.

IV sample and first stage
  2,255 of 2,256 product-city-quarter rows enter the IV regressions.
  Excluded IV coefficient = 0.523804 and robust excluded-instrument F = 1,652.95.
  The exact-index estimates converge in one iteration.

Coefficient comparison
  The own-price share coefficient changes from -0.071878 in Stone OLS
  to -0.085167 in Stone 2SLS. The corresponding GMM estimate agrees.

  Stone vs. exact AIDS (both 2SLS)
  Percent difference is 100 * (Stone - Exact) / Stone.

  Coefficient         Stone         Exact      Abs. difference    Pct. difference
  Own price        -0.08516682   -0.08516684      1.915e-08           -0.000022%
  Cross price       0.00370291    0.00370291      8.326e-10           -0.000022%
  Expenditure      -0.00002932   -0.00002753      1.792e-06            6.111475%

Selected quantity elasticities
  Marshallian own-price     -2.725083 (Stone OLS)
                            -3.043974 (Stone 2SLS)
                            -3.043977 (exact AIDS 2SLS)
  Marshallian cross-price    0.088897 (exact AIDS 2SLS)
  Expenditure                0.999296 (Stone 2SLS)
                              0.999339 (exact AIDS 2SLS)
  Hicksian own-price        -3.002337 (exact AIDS 2SLS)
*/


