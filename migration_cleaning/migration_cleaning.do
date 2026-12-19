* Part 1: raw CLDS 2014 -> migration-event table

use "CLDS2014-individual-raw.dta", clear

drop if birthyear>2000

//raw variables needed: individual id, birth year, and for each of up to 9 migrations
//the year (I2_16_2_k__r) and the destination province / city / county (I2_16_3_*_k); ? matches the single digit k = 1..9
keep IID2014 birthyear I2_16_2_?__r I2_16_3_pro_? I2_16_3_city_? I2_16_3_county_? hukou_birth


gen curryear = .
gen currpro = .
gen currcity = .
gen currcounty = .

//number of migrations reported; individuals who never migrated are dropped
egen migra_freq = rownonmiss(I2_16_2_?__r)
drop if migra_freq == 0

//to expand: one row per migration; migra_num = the order in which the move is reported in the survey
expand migra_freq
bysort IID2014: gen migra_num = _n

//to assign migration years:
forvalues k = 1/9 {
    replace curryear = I2_16_2_`k'__r if migra_num == `k'
}



gen currage = curryear - birthyear

bysort IID2014 (curryear migra_num): gen nthmove = _n
bysort IID2014: gen Nmove = _N
drop migra_freq

//to assign locations:
forvalues k = 1/9 {
    replace currpro    = I2_16_3_pro_`k'    if migra_num == `k'
    replace currcity   = I2_16_3_city_`k'   if migra_num == `k'
    replace currcounty = I2_16_3_county_`k' if migra_num == `k'
}


drop I2_16_2_?__r I2_16_3_pro_? I2_16_3_city_? I2_16_3_county_? migra_num

//check: number of moves that share their year with another move of the same individual
bysort IID2014 curryear: gen byte same_year = _N > 1
count if same_year == 1
drop same_year

order IID2014 birthyear nthmove Nmove curryear currage currpro currcity currcity_s currcounty
sort IID2014 nthmove
save "migration_event.dta", replace






* Part 2. Grouping migrants into A / B / C
/*Group definitions:
• A: all other migrants (never moved to an SEZ city, or left before it became an SEZ).
• B: moved to an SEZ city before it became an SEZ and stayed until after it became one.
• C: moved to an SEZ city after it became an SEZ (all SEZ spells have curryear >= time).
*/

//generating "all_migrants":
use "migration_event.dta", clear  //event-level record from Part 1: one row per migration, so no annual-to-event conversion is needed
replace currcity_s="110000" if currcity_s=="110100"
replace currcity_s="120000" if currcity_s=="120100"
replace currcity_s="310000" if currcity_s=="310100"
replace currcity_s="500000" if currcity_s=="500100"  //for consistency with coding in "tool_unique_SEZ"
merge m:1 IID2014 using "clds20181614.dta"
keep if _merge==3
drop _merge
sort IID2014 nthmove  //can select variables of interest here to save computation
save "all_migrants.dta", replace  //migration-spell-level record of all migration experience of all individuals migrate for at least once



//generating "ever_SEZ_unique_id":
use "all_migrants.dta", clear
merge m:1 currcity_s using "tool_unique_SEZ.dta"
keep if _merge==3
drop _merge  
drop if currcity_s == "140400" | currcity_s == "150600" | currcity_s == "320000" | ///
       currcity_s == "350400" | currcity_s == "361000" | currcity_s == "370400" | ///
       currcity_s == "371200" | currcity_s == "410400" | currcity_s == "410800" | ///
       currcity_s == "421100" | currcity_s == "421200" | currcity_s == "421300" | ///
       currcity_s == "431000" | currcity_s == "441600" | currcity_s == "441800" | ///
       currcity_s == "510400" | currcity_s == "510500" | currcity_s == "520400" | ///
       currcity_s == "532800" | currcity_s == "610900" | currcity_s == "652900"   //those are SEZs established after 2014
keep IID2014
duplicates drop
merge 1:m IID2014 using "all_migrants"
keep if _merge==3
drop _merge
merge m:1 currcity_s using "tool_unique_SEZ.dta"
drop if _merge==2    //_merge==2 denotes a city that is in tool_unique_SEZ but that no migrant in the data moved to, so it would pass curryear >= time in the group C step and land in C.dta as a non-existent individual.
drop _merge
sort IID2014 nthmove
save "ever_SEZ_all_experience.dta", replace   //migration-spell-level record of all migration experience of individuals who ever migrate to SEZ



//generating group B:
use "ever_SEZ_all_experience.dta"
gen flag = 0
bysort IID2014(nthmove): replace flag = 1 if curryear < time & curryear[_n+1] > time  //case 1: when the migrant has more migration after migrating to a SEZ, we should guarantee that the migrant leaves after the city becomes a SEZ
bysort IID2014(nthmove): gen islast = _n == _N     
bysort IID2014 (nthmove): replace flag = 1 if curryear < time & islast   //case 2: when migration to a SEZ is already the migrant's last migration, it already implies that the migrant still stays in the city after it becomes a SEZ
gen exposure=.
bysort IID2014(nthmove): replace exposure = curryear[_n+1]-curryear if flag==1   
keep if flag==1   //with exposure of obs under case 1 already being filled in, what's left is just case 2:
replace exposure = 2014-curryear if exposure==.
drop flag


gen timelag=curryear-time    //this is prepared for further sub-grouping of group B
sort IID2014 nthmove
save "B.dta", replace
use "B.dta", clear  //migration-spell-level record of experience fulfilling group B's definition of group B members
keep IID2014
duplicates drop
save "B_unique_id.dta", replace  //individual-level record for group B members (i.e. one entry/row for one individual)



//generating group C:
use "ever_SEZ_all_experience.dta", clear
merge m:1 IID2014 using "B_unique_id.dta"
keep if _merge==1  //to exclude group B first

gen C_condition = curryear >= time  //limited by the annual granularity, we treat obs as in group C if the year of migration and for SEZ establishment are the same

bysort IID2014(nthmove): egen C_dummy = max(C_condition)
keep if C_dummy == 1
sort IID2014 nthmove
save "C.dta", replace   //migration-spell-level record of all experience of group C members 



//generating group A:
use "B.dta", clear
append using "C.dta"
keep IID2014
duplicates drop
merge 1:m IID2014 using "all_migrants"
drop if _merge==3
drop _merge
sort IID2014 nthmove
save "A.dta", replace    //migration-spell-level record of all experience of group A members 



//examining group A:
use "A.dta", clear
merge m:1 currcity_s using "tool_unique_SEZ.dta"
drop if _merge==2
sort IID2014 nthmove
gen A = (curryear[_n+1] <= time & curryear[_n+1]<. ) | time==. | time>2014
bysort IID2014(nthmove): egen A_dummy = min(A)
count if A_dummy==0
/*current result: 0; if it is positive, run the following to debug:
keep IID2014 curryear time currage currcity_s nthmove Nmove A_dummy
list if A_dummy==0
*/




* Part 3: Balance tests and Regressions
//input: A.dta, B.dta, C.dta (Part 2) and all_migrants.dta
//flow: (1) one row per individual for each group -> (2) balance tests of background characteristics across A / B / C -> (3) regressions of occupational mobility on group membership and exposure
//D1 = B or C vs A; D2 = C vs A and B

//background variables, reused throughout:
local bgvars father_occupation mother_occupation wh_last_occupation hukou_birth gender I1_4_6 I1_5_6 I2_14_pro I2_1 I1_4_5 I1_5_5 I1_6



** (1) Individual-level datasets by group
//one record per individual (the first migration record); background characteristics do not vary within a person

//group A
use "A.dta", clear
keep IID2014
duplicates drop
merge 1:m IID2014 using "all_migrants.dta"
keep if _merge==3
keep IID2014 currage curryear birthyear `bgvars'
sort IID2014
bysort IID2014: gen first_obs = _n == 1
keep if first_obs == 1
gen group = "A"
save "dummied A.dta", replace

//group C (same steps as group A)
use "C.dta", clear
keep IID2014
duplicates drop
merge 1:m IID2014 using "all_migrants.dta"
keep if _merge==3
keep IID2014 currage curryear birthyear `bgvars'
sort IID2014
bysort IID2014: gen first_obs = _n == 1
keep if first_obs == 1
gen group = "C"
save "dummied C.dta", replace

//group B
//same steps, then the B-specific variables (time, timelag, exposure) are merged back from B.dta
use "B.dta", clear
keep IID2014
duplicates drop
merge 1:m IID2014 using "all_migrants.dta"
keep if _merge==3
sort IID2014
bysort IID2014: gen first_obs = _n == 1
keep if first_obs == 1
keep IID2014 currage curryear birthyear `bgvars'
save "B_partial_info.dta", replace
use IID2014 currage curryear birthyear `bgvars' using "B_partial_info.dta", clear
merge 1:m IID2014 using "B.dta", keepusing(time timelag exposure)
gen group = "B"
save "dummied B.dta", replace



** (2) Balance tests
//rural-origin individuals only (hukou_birth==1); outcome: I1_4_6, with the other background variables as controls

//complete group B
use "dummied A.dta", clear
append using "dummied B.dta" "dummied C.dta"
keep if hukou_birth==1
gen D1 = group != "A"
gen D2 = group == "C"
reg I1_4_6 D1 D2 I1_4_5 I1_5_5 I1_5_6 I1_6 I2_1 birthyear gender father_occupation mother_occupation, robust

//stricter group B: arrived at least 5 / 10 / 15 / 20 years before the SEZ was established
//B.dta has one row per B spell; timelag = curryear - time is negative for every B spell
foreach yr in 5 10 15 20 {
    use "B.dta", clear
    keep if timelag <= -`yr'
    keep IID2014 birthyear `bgvars'
    duplicates drop
    bysort IID2014: gen first_obs = _n == 1
    keep if first_obs == 1
    gen group = "B"
    save "dummied B `yr'yr.dta", replace

    use "dummied A.dta", clear
    append using "dummied B `yr'yr.dta" "dummied C.dta"
    keep if hukou_birth==1
    gen D1 = group != "A"
    gen D2 = group == "C"
    reg I1_4_6 D1 D2 I1_4_5 I1_5_5 I1_5_6 I1_6 I2_1 birthyear gender father_occupation mother_occupation, robust
}



** (3) Regressions: occupational mobility, group B vs group A
//treatment = 1 for group B, 0 for group A; exposure = years until the next move (or until 2014)
///absolute mobility: occ_gap = last occupation - father's occupation; relative mobility: last occupation on father's occupation
//rural-origin individuals only

//complete group B
use "dummied A.dta", clear
append using "dummied B.dta"
replace exposure = 45 if IID2014 == 4207010006510001   //the only B individual with two entries; handled directly (it does not affect the regressions, its three key variables are missing)
bysort IID2014: gen count = _n
drop if count == 2

replace hukou_birth = 0 if hukou_birth==2 | hukou_birth==3
replace hukou_birth = . if hukou_birth==99
gen occ_gap = wh_last_occupation - father_occupation
keep if hukou_birth==1

gen treatment = .
replace treatment = 1 if group=="B"
replace treatment = 0 if group=="A"

///absolute mobility
//group difference (dummy independent variable):
reg occ_gap treatment father_occupation mother_occupation hukou_birth gender I1_4_6 I1_5_6 I2_1 I1_4_5 I1_5_5 birthyear i.I2_14_pro, vce(robust)
//more detailed exposure variable:
reg occ_gap exposure

///relative mobility
reg wh_last_occupation c.father_occupation##c.treatment
reg wh_last_occupation c.father_occupation##c.exposure   //the original file ran this model with the ISEI variables (occprt_isei, occ_isei)

//stricter group B: 5 / 10 / 15 / 20 years (same steps as the complete version, sample restricted by timelag)
//group A has missing timelag, so it is kept
foreach yr in 5 10 15 20 {
    use "dummied A.dta", clear
    append using "dummied B.dta"
    keep if timelag <= -`yr' | timelag == .
    replace exposure = 45 if IID2014 == 4207010006510001
    bysort IID2014: gen count = _n
    drop if count == 2

    replace hukou_birth = 0 if hukou_birth==2 | hukou_birth==3
    replace hukou_birth = . if hukou_birth==99
    gen occ_gap = wh_last_occupation - father_occupation
    keep if hukou_birth==1

    gen treatment = group == "B"
    reg occ_gap treatment
    reg occ_gap exposure
    reg wh_last_occupation c.father_occupation##c.treatment
    reg wh_last_occupation c.father_occupation##c.exposure
}

//urban-origin versions (I1_13==0; outcome occprt_isei - occ_isei) in the original file repeat the same steps and are not included.
