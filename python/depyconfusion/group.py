"""Animal-level comparisons from long-form measurements."""
import numpy as np
import pandas as pd
from scipy import stats
from statsmodels.stats.anova import anova_lm, AnovaRM
from statsmodels.stats.oneway import anova_oneway
from statsmodels.stats.multitest import multipletests
from statsmodels.formula.api import ols,mixedlm
from itertools import combinations

METHODS=("Welch","Student","Paired t","One-sample t","Mann-Whitney","Signed rank","Signed rank vs zero",
         "ANOVA","Welch ANOVA","Kruskal-Wallis","Friedman","Repeated ANOVA","Two-factor ANOVA",
         "Two-factor repeated ANOVA","Mixed group by dose","Paired injection regression","Paired injection mixed")


def summarize(table,method,tail="two-sided",correction="holm",injection_model="categorical",dose_model="categorical",interaction=False):
    required={"animal","group","value"}
    if not required<=set(table):
        raise ValueError("CSV needs animal, group and value columns.")
    data=table.copy()
    data["value"]=pd.to_numeric(data.value,errors="raise")
    data=data.dropna(subset=list(required))
    if not np.isfinite(data.value).all() or data.empty:
        raise ValueError("Supply finite response measurements.")
    data["animal"]=data.animal.astype(str)
    data["group"]=data.group.astype(str)
    if method.startswith("Paired injection"):
        if not {"scan","role","dose","injection"}<=set(data):
            raise ValueError("Paired injections also need scan, role (Target/Control), dose and injection columns.")
        keys=["animal","scan","dose","injection"]
        if "include" in data:
            flags=data.include.astype(str).str.strip().str.lower()
            if not flags.isin(["1","0","true","false"]).all():
                raise ValueError("Include must be 0, 1, true or false.")
            excluded=flags.isin(["0","false"])
            if excluded.any() and ("technical_reason" not in data or data.loc[excluded,"technical_reason"].fillna("").str.strip().eq("").any()):
                raise ValueError("Record a technical_reason for each excluded injection.")
            data=data[~excluded]
        p=data.pivot_table(index=keys,columns="role",values="value",aggfunc="mean").reset_index()
        if not {"Target","Control"}<=set(p):
            raise ValueError("Each recording needs Target and Control roles.")
        omitted=int(p[["Target","Control"]].isna().any(axis=1).sum())
        p=p.dropna(subset=["Target","Control"]).copy()
        if p.duplicated(["animal","scan"]).any() or p.animal.nunique()<2:
            raise ValueError("Use unique animal/scan pairs from at least two animals.")
        p["difference"]=p["Target"]-p["Control"]
        terms=[]
        if injection_model!="none" and p.injection.nunique()>1:
            p["injection_c"]=pd.to_numeric(p.injection)-pd.to_numeric(p.injection).min()
            terms.append("C(injection_c)" if injection_model=="categorical" else "injection_c")
        if dose_model!="none":
            import re
            def molar(label):
                match=re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(pM|nM|uM|µM|μM|mM|M)\s*",str(label),re.I)
                if not match or float(match[1])<=0:
                    raise ValueError("Use positive dose values with units, for example 10 pM.")
                return float(match[1])*{"pm":1e-12,"nm":1e-9,"um":1e-6,"µm":1e-6,"μm":1e-6,"mm":1e-3,"m":1}[match[2].lower()]
            dose=p.dose.map(molar)
            if dose.nunique()>1:
                p["dose_c"]=np.log10(dose/dose.min())
                terms.append("C(dose_c)" if dose_model=="categorical" else "dose_c")
        if interaction and len(terms)!=2:
            raise ValueError("Order × dose interaction requires two varying predictors.")
        formula="difference ~ "+((" * " if interaction else " + ").join(terms) or "1")
        design=ols(formula,p).exog
        if np.linalg.matrix_rank(design)!=design.shape[1] or len(p)<=design.shape[1]+int(method.endswith("mixed")):
            raise ValueError("Insufficient independent observations or confounded dose and injection order.")
        if method.endswith("mixed"):
            if not p.animal.duplicated().any():
                raise ValueError("Use the regression model when each animal has a single matched injection.")
            model=mixedlm(formula,p,groups=p.animal).fit()
        else:
            if p.animal.duplicated().any():
                raise ValueError("Use the paired injection mixed model for repeated animals.")
            model=ols(formula,p).fit()
        return p,f"Complete matched injections: {len(p)}. Incomplete pairs omitted: {omitted}.\n{formula}\n\n"+model.summary().as_text()
    factorial=method in ("Two-factor ANOVA","Two-factor repeated ANOVA","Mixed group by dose")
    groups=["animal","group"]
    if factorial:
        if "dose" not in data:
            raise ValueError("Factor models need a dose column.")
        groups.append("dose")
    if "scan" in data:
        data=data.groupby(groups+["scan"],as_index=False).value.mean()
    dots=data.groupby(groups,as_index=False,sort=False).value.mean()
    if factorial:
        if method=="Mixed group by dose":
            if (dots.groupby("animal").group.nunique()>1).any():
                raise ValueError("Mixed design requires a single treatment group for each animal.")
            model=mixedlm("value ~ C(group)*C(dose)",dots,groups=dots.animal).fit()
            return dots,model.summary().as_text()
        if method=="Two-factor repeated ANOVA":
            return dots,str(AnovaRM(dots,"value","animal",within=["group","dose"]).fit())
        return dots,str(anova_lm(ols("value ~ C(group)*C(dose)",dots).fit(),typ=2))
    names=list(dots.group.unique())
    arrays=[dots.loc[dots.group==name,"value"].to_numpy() for name in names]
    wide=dots.pivot(index="animal",columns="group",values="value")
    if method in ("ANOVA","Welch ANOVA","Kruskal-Wallis","Friedman","Repeated ANOVA"):
        if len(names)<2:
            raise ValueError("Assign at least two groups.")
        if method=="Repeated ANOVA":
            matched=wide.dropna().index
            return dots,str(AnovaRM(dots[dots.animal.isin(matched)],"value","animal",within=["group"]).fit())
        if method=="Friedman":
            result=stats.friedmanchisquare(*(wide.dropna()[k] for k in names))
        elif method=="Kruskal-Wallis":
            result=stats.kruskal(*arrays)
        elif method=="Welch ANOVA":
            result=anova_oneway(arrays,use_var="unequal")
        else:
            result=stats.f_oneway(*arrays)
        return dots,f"{method}\nStatistic   {result.statistic:.7g}\np   {result.pvalue:.7g}"
    rows=[]
    one=method in ("One-sample t","Signed rank vs zero")
    pairs=[(i,None) for i in range(len(names))] if one else list(combinations(range(len(names)),2))
    for i,j in pairs:
        x=arrays[i]
        if one:
            result=stats.ttest_1samp(x,0,alternative=tail) if method=="One-sample t" else stats.wilcoxon(x,alternative=tail)
            title=names[i]+" vs zero"
            n=len(x)
        else:
            if method in ("Paired t","Signed rank"):
                pair=wide[[names[i],names[j]]].dropna()
                if len(pair)<2:
                    raise ValueError("Paired comparison needs two or more matching animal IDs.")
                x,y=pair.to_numpy().T
            else:
                y=arrays[j]
            n=f"{len(x)} / {len(y)}"
            if method=="Mann-Whitney":
                result=stats.mannwhitneyu(x,y,alternative=tail)
            elif method=="Signed rank":
                result=stats.wilcoxon(x,y,alternative=tail)
            elif method=="Paired t":
                result=stats.ttest_rel(x,y,alternative=tail)
            else:
                result=stats.ttest_ind(x,y,equal_var=(method=="Student"),alternative=tail)
            title=f"{names[i]} vs {names[j]}"
        rows.append(dict(comparison=title,n=n,statistic=result.statistic,p=result.pvalue))
    if not rows:
        raise ValueError("Assign at least two groups for between-group comparisons.")
    report=pd.DataFrame(rows)
    finite=np.isfinite(report.p)
    if finite.any() and correction!="none":
        adjusted=multipletests(report.p.fillna(1),method=correction)[1]
        report.loc[finite,"p_adjusted"]=adjusted[finite]
    return dots,f"{method}   |   {tail}   |   {correction}\n\n"+report.to_string(index=False)
